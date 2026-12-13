import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:amap_map/amap_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:x_amap_base/x_amap_base.dart'
    show AMapApiKey, AMapPrivacyStatement, LatLng, LatLngBounds;

import '../../../core/config/app_config.dart';
import '../../../core/location/geo_utils.dart';
import '../../../core/location/location_service.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/app_storage.dart';
import '../../todo/data/geo_repository.dart';
import '../../todo/domain/todo_order.dart';

/// 接单确认页 = 打卡页。
///
/// 业务约定：接单必须在站房围栏内（默认 100 米），位置一次性写入工单、之后不再变化。
/// 所以这一页只做三件事——把「我在哪」说清楚、把「够不够近」判明白、把「按下去」这件事做到不可抵赖。
///
/// 同一个页面也给「填报」入口用（[AcceptOrderPage.report]）：2026-12-10 起主动填报与接单一个样，
/// 先定站点、到站打卡、再进表单。两种用途的页面与围栏规则完全相同，只有措辞和
/// 「按下去之后做什么」不同——接单调接单接口；填报把打卡位置交回调用方，
/// 随后的表单提交时随记录留档（服务端按接单同一套规则再判一次）。
enum _Phase {
  /// 定位中
  locating,

  /// 已定位且在范围内
  ready,

  /// 已定位但超出围栏
  outOfRange,

  /// 站点没有配置经纬度，谁都接不了
  noStationCoord,

  /// 定位失败 / 接口失败
  error,
}

class AcceptOrderPage extends ConsumerStatefulWidget {
  const AcceptOrderPage({
    super.key,
    required this.order,
    this.exemptFence = false,
  })  : stationId = null,
        stationName = null,
        formTitle = null,
        onConfirm = null;

  /// 「填报」入口的到站打卡：没有工单，只认站点。
  ///
  /// 确认通过后页面出栈，结果是打卡位置（[AmapFix]）。[onConfirm] 给「按下按钮时还要过
  /// 服务端那一关」的流程用（附录B 主动发起巡检要建单）：它抛 [AcceptRejected]，或抛
  /// `code = LOCATION_* / STATION_COORD_MISSING` 的 [ApiException] 时，本页按接单被拒的同一套方式切状态。
  const AcceptOrderPage.report({
    super.key,
    required this.stationId,
    required this.stationName,
    required this.formTitle,
    this.onConfirm,
  })  : order = null,
        exemptFence = false;

  /// 要接的工单；到站打卡模式（没有工单）为 null
  final TodoOrder? order;

  /// 到站打卡的站点 id / 站点名 / 要填的表（如「附录E 检修记录」），只有 [AcceptOrderPage.report] 用
  final int? stationId;
  final String? stationName;
  final String? formTitle;

  /// 到站打卡按下「开始填报」时先执行的动作，只有 [AcceptOrderPage.report] 用；可为空（直接通过）
  final Future<void> Function(AmapFix fix)? onConfirm;

  /// 仅供 widget 测试：置 true 则跳过地图标记位图的生成。
  ///
  /// 位图要转成 PNG，是真实异步；widget 测试的假异步环境里跑不完，
  /// 页面会一直停在「定位中」。线上不要动它。
  @visibleForTesting
  static bool debugSkipMarkerIcons = false;

  /// 接单不校验围栏（只记录位置）。
  ///
  /// 建站工单用：运维可能先在站外看一眼上传参数，真正到现场录入仪器后才点「完成建站」，
  /// 那一次才需要证明人在站点范围内。服务端对这类单的 accept 同样只记录不拦截。
  final bool exemptFence;

  @override
  ConsumerState<AcceptOrderPage> createState() => _AcceptOrderPageState();
}

class _AcceptOrderPageState extends ConsumerState<AcceptOrderPage> {
  AmapFix? _fix;
  GeoCheck? _geo;
  AMapController? _controller;

  _Phase _phase = _Phase.locating;
  LocationFailure? _failure;
  String _message = '';
  bool _submitting = false;
  bool _amapReady = false;

  /// 「填报」入口的到站打卡（没有工单）
  bool get _isReport => widget.order == null;

  /// 这一页要办的事：接单 / 填报。只影响文案
  String get _verb => _isReport ? '填报' : '接单';

  /// 服务端围栏校验的拒绝码，接单与主动填报同一个口径（BizException 的 data.error）
  static const Set<String> _fenceErrors = <String>{
    'LOCATION_REQUIRED',
    'STATION_COORD_MISSING',
    'LOCATION_ACCURACY_LOW',
    'LOCATION_OUT_OF_RANGE',
  };

  /// 自绘图标：插件的 defaultMarkerWithHue 会走 fromAssetImage 分支，
  /// 在该版本里 flutterLoader 为 null 直接 NPE，导致整个地图白屏。
  /// 用 fromBytes 传位图可以绕开资源查找。
  BitmapDescriptor? _meIcon;
  BitmapDescriptor? _stationIcon;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_amapReady) {
      _amapReady = true;
      // 高德要求：Key 与隐私声明必须在创建地图前设置，否则地图白屏
      AMapInitializer.init(context, apiKey: AMapApiKey(androidKey: AppConfig.amapKey));
      AMapInitializer.updatePrivacyAgree(
        const AMapPrivacyStatement(hasContains: true, hasShow: true, hasAgree: true),
      );
    }
  }

  /// 首次进入先说明一次「为什么要位置」，之后不再打扰
  Future<void> _bootstrap() async {
    await _prepareIcons();

    final SettingsStore settings = ref.read(settingsStoreProvider);
    final bool consented = _isReport
        ? settings.reportLocationConsentAccepted
        : settings.locationConsentAccepted;
    if (!consented) {
      final bool ok = await _showConsentDialog() ?? false;
      if (!ok) {
        if (!mounted) return;
        setState(() {
          _phase = _Phase.error;
          _failure = LocationFailure.permissionDenied;
          _message = '未同意定位说明，暂时无法$_verb。如需$_verb请重新进入并同意。';
        });
        return;
      }
      if (_isReport) {
        settings.reportLocationConsentAccepted = true;
      } else {
        settings.locationConsentAccepted = true;
      }
    }
    await _refresh(useCache: true);
  }

  Future<bool?> _showConsentDialog() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('$_verb需要获取位置'),
        content: Text(
          _isReport
              ? '为了确认你确实在站房范围内，填报前会获取一次你的位置（经纬度与地址），'
                  '并随这条填报记录保存留档。位置只在进入填报时获取，不会持续定位或用于其它用途。'
              : '为了确认你确实在站房范围内，接单时会获取一次你的位置（经纬度与地址），'
                  '并随该工单保存留档。位置只在接单时获取，不会持续定位或用于其它用途。',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('不同意')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('同意并继续')),
        ],
      ),
    );
  }

  /// 生成两个圆形标记位图：蓝点=我，红点=站点
  Future<void> _prepareIcons() async {
    if (_meIcon != null && _stationIcon != null) return;
    if (AcceptOrderPage.debugSkipMarkerIcons) return;
    final double dpr = MediaQuery.of(context).devicePixelRatio;
    _meIcon = await _dot(const Color(0xFF1E88E5), 22 * dpr);
    _stationIcon = await _dot(const Color(0xFFE53935), 26 * dpr);
    if (mounted) setState(() {});
  }

  Future<BitmapDescriptor> _dot(Color color, double sizePx) async {
    final double size = sizePx.clamp(28, 120);
    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final Canvas canvas = Canvas(recorder);
    final Offset center = Offset(size / 2, size / 2);
    final double r = size / 2 - 2;

    canvas.drawCircle(center, r, Paint()..color = color);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.09,
    );
    canvas.drawCircle(center, r * 0.32, Paint()..color = Colors.white);

    final ui.Image image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
    final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return BitmapDescriptor.fromBytes(data!.buffer.asUint8List());
  }

  Future<void> _refresh({required bool useCache}) async {
    setState(() {
      _phase = _Phase.locating;
      _message = '';
      _failure = null;
    });

    final int? stationId = widget.order?.stationId ?? widget.stationId;
    if (stationId == null) {
      setState(() {
        _phase = _Phase.error;
        _message = _isReport ? '站点信息缺失，无法校验位置' : '工单缺少站点信息，无法校验位置';
      });
      return;
    }

    try {
      final AmapFix fix = await LocationService.locate(useCache: useCache, purpose: _verb);
      if (!mounted) return;
      // 先把位置落地：这样即使后面取站点围栏失败，用户仍能看到"我在哪"，
      // 而不是一边显示"正在定位…"一边报错。
      setState(() => _fix = fix);

      final GeoCheck geo = await ref.read(geoRepositoryProvider).check(
            stationId: stationId,
            longitude: fix.longitude,
            latitude: fix.latitude,
            accuracy: fix.accuracy,
          );
      if (!mounted) return;
      setState(() {
        _geo = geo;
        _phase = _resolvePhase(geo);
      });
      _fitCamera();
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _failure = e.reason;
        _message = e.message;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = '已定位到当前位置，但取站点围栏失败：${e.message}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = '定位失败：$e';
      });
    }
  }

  _Phase _resolvePhase(GeoCheck geo) {
    // 豁免围栏的工单（建站工单）：只要定位到了就能接，范围校验在「完成建站」时做
    if (widget.exemptFence) return _Phase.ready;
    if (!geo.station.coordConfigured) return _Phase.noStationCoord;
    return geo.inRange == true ? _Phase.ready : _Phase.outOfRange;
  }

  /// 把「我」和「站」一起放进视野：近的时候看得清门口，远的时候也看得到站在哪
  void _fitCamera() {
    final AmapFix? fix = _fix;
    final GeoCheck? geo = _geo;
    final AMapController? c = _controller;
    if (fix == null || geo == null || c == null) return;
    if (!geo.station.coordConfigured) return;

    final LatLng me = LatLng(fix.latitude, fix.longitude);
    final LatLng st = LatLng(geo.station.latitude!, geo.station.longitude!);
    try {
      c.moveCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(
              me.latitude < st.latitude ? me.latitude : st.latitude,
              me.longitude < st.longitude ? me.longitude : st.longitude,
            ),
            northeast: LatLng(
              me.latitude > st.latitude ? me.latitude : st.latitude,
              me.longitude > st.longitude ? me.longitude : st.longitude,
            ),
          ),
          90, // 四周留白，避免 marker 贴边
        ),
        animated: true,
      );
    } catch (_) {
      // 视野调整失败不影响主流程
    }
  }

  void _backToMe() {
    final AmapFix? fix = _fix;
    if (fix == null || _controller == null) return;
    _controller!.moveCamera(
      CameraUpdate.newLatLngZoom(LatLng(fix.latitude, fix.longitude), 17),
      animated: true,
    );
  }

  Future<void> _accept() async {
    final AmapFix? fix = _fix;
    final GeoCheck? geo = _geo;
    if (fix == null || geo == null || _phase != _Phase.ready) return;

    setState(() => _submitting = true);
    try {
      await ref.read(geoRepositoryProvider).accept(
            orderId: widget.order!.id,
            longitude: fix.longitude,
            latitude: fix.latitude,
            accuracy: fix.accuracy,
            address: fix.displayAddress,
          );
      LocationService.clearCache();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AcceptRejected catch (e) {
      if (!mounted) return;
      _applyRejection(e.error, e.message);
      await _refreshAfterRejection(e.error);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('接单失败：$e');
    }
  }

  /// 「填报」入口的确认：定位与围栏这一页已经判过，这里把打卡位置交回调用方。
  /// 带 onConfirm 的流程（附录B 主动发起巡检）先过服务端，被拒时按接单同一套方式处理。
  Future<void> _confirmReport() async {
    final AmapFix? fix = _fix;
    if (fix == null || !_canConfirm) return;

    setState(() => _submitting = true);
    try {
      await widget.onConfirm?.call(fix);
    } on AcceptRejected catch (e) {
      if (!mounted) return;
      _applyRejection(e.error, e.message);
      await _refreshAfterRejection(e.error);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (_fenceErrors.contains(e.code)) {
        _applyRejection(e.code, e.message);
        await _refreshAfterRejection(e.code);
      } else {
        // 非围栏原因（如站点没绑巡检模板）：留在本页提示，运维返回处理后再来
        setState(() => _submitting = false);
        _toast(e.message);
      }
      return;
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('$_verb失败：$e');
      return;
    }
    LocationService.clearCache();
    if (!mounted) return;
    Navigator.of(context).pop(fix);
  }

  /// 服务端判下来不让过：切到对应状态并提示（接单与到站打卡共用）
  void _applyRejection(String? error, String message) {
    setState(() {
      _submitting = false;
      _message = message;
      if (error == 'LOCATION_OUT_OF_RANGE') {
        _phase = _Phase.outOfRange;
      } else if (error == 'STATION_COORD_MISSING') {
        _phase = _Phase.noStationCoord;
      }
    });
    _toast(message);
  }

  /// 服务端判定与本地不一致时，以服务端为准重新定位、重拉一次距离（接单与到站打卡共用）。
  /// 不刷新的话，提示条会一边说「不在范围之内」、一边还留着本地说的那句「距站房 12 米」。
  Future<void> _refreshAfterRejection(String? error) async {
    if (error != 'LOCATION_OUT_OF_RANGE' && error != 'LOCATION_ACCURACY_LOW') return;
    await _refresh(useCache: false);
  }

  /// 精度是否达到服务端上限（0 = SDK 没给精度，服务端同样不拦）
  bool get _accuracyOk => (_fix?.accuracy ?? 0) <= (_geo?.accuracyLimit ?? 100);

  /// 能否按下「确认」
  bool get _canConfirm {
    if (_phase != _Phase.ready || _submitting) return false;
    // 填报的打卡位置要到提交时才由服务端再判一次，那时填报内容都填完了、没法补救：
    // 精度不够就在这一页拦住。接单是当场调接口、服务端当场拒，所以不必在这里拦。
    return !_isReport || _accuracyOk;
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool canConfirm = _canConfirm;

    return Scaffold(
      appBar: AppBar(title: Text(_isReport ? '确认填报' : '确认接单')),
      body: Column(
        children: <Widget>[
          SizedBox(height: 300, child: _buildMap(theme)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
              children: <Widget>[
                _buildLocationCard(theme),
                const SizedBox(height: 10),
                _buildOrderCard(theme),
                const SizedBox(height: 10),
                _buildNotice(theme),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: canConfirm ? (_isReport ? _confirmReport : _accept) : null,
              child: Text(
                _submitting
                    ? (_isReport ? '进入中…' : '接单中…')
                    : (_phase == _Phase.locating
                        ? '正在定位…'
                        : (_isReport ? '开始填报' : '确认接单')),
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMap(ThemeData theme) {
    final AmapFix? fix = _fix;
    final GeoCheck? geo = _geo;

    if (fix == null || geo == null || !geo.station.coordConfigured) {
      final bool locating = _phase == _Phase.locating;
      return Container(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (locating) const SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ) else
              Icon(Icons.location_off_outlined, size: 34, color: theme.hintColor),
            const SizedBox(height: 10),
            Text(
              locating ? '正在获取当前位置…' : '暂无位置可显示',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor),
            ),
          ],
        ),
      );
    }

    final LatLng me = LatLng(fix.latitude, fix.longitude);
    final LatLng station = LatLng(geo.station.latitude!, geo.station.longitude!);
    final bool inRange = geo.inRange == true;
    final Color fence = inRange ? const Color(0xFF2E7D32) : const Color(0xFFC62828);

    final List<LatLng> fencePoints = GeoUtils.circlePoints(
      geo.station.longitude!,
      geo.station.latitude!,
      geo.radius.toDouble(),
    ).map(((double, double) p) => LatLng(p.$2, p.$1)).toList(growable: false);

    return Stack(
      children: <Widget>[
        AMapWidget(
          initialCameraPosition: CameraPosition(target: me, zoom: 17),
          onMapCreated: (AMapController c) {
            _controller = c;
            _fitCamera();
          },
          markers: <Marker>{
            Marker(
              position: me,
              icon: _meIcon ?? BitmapDescriptor.defaultMarker,
              infoWindowEnable: false,
              zIndex: 3,
            ),
            Marker(
              position: station,
              icon: _stationIcon ?? BitmapDescriptor.defaultMarker,
              infoWindowEnable: false,
              zIndex: 2,
            ),
          },
          polylines: <Polyline>{
            Polyline(
              points: <LatLng>[me, station],
              width: 5,
              color: fence.withValues(alpha: 0.85),
              dashLineType: DashLineType.square,
            ),
          },
          polygons: <Polygon>{
            Polygon(
              points: fencePoints,
              strokeWidth: 2,
              strokeColor: fence.withValues(alpha: 0.9),
              fillColor: fence.withValues(alpha: 0.12),
            ),
          },
          scaleEnabled: false,
          compassEnabled: false,
          trafficEnabled: false,
          buildingsEnabled: false,
          touchPoiEnabled: false,
        ),
        // 围栏半径标签
        Positioned(
          left: 10,
          bottom: 10,
          child: _mapChip(
            icon: Icons.radio_button_unchecked,
            text: '围栏 ${geo.radius} 米',
            color: fence,
          ),
        ),
        Positioned(
          right: 10,
          bottom: 10,
          child: Material(
            color: theme.colorScheme.surface,
            shape: const CircleBorder(),
            elevation: 3,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _backToMe,
              child: const Padding(
                padding: EdgeInsets.all(9),
                child: Icon(Icons.my_location, size: 20),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _mapChip({required IconData icon, required String text, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildLocationCard(ThemeData theme) {
    final AmapFix? fix = _fix;
    final GeoCheck? geo = _geo;

    final String address;
    final String detail;
    if (fix == null) {
      address = '正在定位…';
      detail = '';
    } else {
      address = fix.displayAddress;
      final String dist = geo?.distanceText ?? GeoUtils.distanceText(geo?.distance);
      detail = <String>[
        if (dist.isNotEmpty) dist,
        fix.accuracy > 0 ? '定位精度 ±${fix.accuracy.round()} 米' : '定位精度未知',
      ].join(' · ');
    }

    return _card(
      theme,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.place_outlined, size: 19, color: Color(0xFF1E88E5)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('当前位置', style: theme.textTheme.labelMedium?.copyWith(color: theme.hintColor)),
                const SizedBox(height: 3),
                Text(
                  address,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (detail.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(detail, style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: _phase == _Phase.locating ? null : () => _refresh(useCache: false),
            child: const Text('重新定位', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderCard(ThemeData theme) {
    if (_isReport) {
      return _card(
        theme,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.stationName ?? '',
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Text('主动填报', style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
              ],
            ),
            const SizedBox(height: 6),
            Text(widget.formTitle ?? '',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
            const SizedBox(height: 6),
            Text(
              '到站打卡后进入填报，当前位置随这条记录保存留档。',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    final TodoOrder o = widget.order!;
    return _card(
      theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  o.taskNumber,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Text(o.taskType, style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${o.stationName ?? '—'}${o.deviceName == null ? '' : ' · ${o.deviceName}'}',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
          ),
          if ((o.taskContent ?? o.dispatchReason) != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              o.taskContent ?? o.dispatchReason!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNotice(ThemeData theme) {
    // 豁免围栏的工单：不显示「不在范围」那类拦截提示，避免运维以为接不了单
    if (widget.exemptFence) {
      final GeoCheck? geo = _geo;
      if (geo == null || geo.inRange == true) return const SizedBox.shrink();
      return _noticeBox(
        theme,
        color: const Color(0xFFF9A825),
        icon: Icons.info_outline,
        title: '当前不在站点范围内',
        body: '本工单接单不校验范围。范围校验在「完成建站」提交时进行，'
            '届时需在 ${geo.radius} 米范围内。',
      );
    }
    switch (_phase) {
      case _Phase.ready:
        final double accuracy = _fix?.accuracy ?? 0;
        final int limit = _geo?.accuracyLimit ?? 100;
        if (accuracy <= limit) {
          return const SizedBox.shrink();
        }
        return _noticeBox(
          theme,
          color: const Color(0xFFF9A825),
          icon: Icons.wifi_tethering,
          title: '定位精度较低（±${accuracy.round()} 米）',
          body: _isReport
              ? '请到开阔处重新定位，精度在 ±$limit 米以内才能开始填报。'
              : '建议走到开阔处重新定位，以免判定误差。仍然可以接单，最终以服务端判定为准。',
        );

      case _Phase.outOfRange:
        final int? d = _geo?.distance;
        return _noticeBox(
          theme,
          color: const Color(0xFFC62828),
          icon: Icons.wrong_location_outlined,
          title: '不在站点范围之内，请前往站点$_verb',
          body: <String>[
            if (d != null) '当前${GeoUtils.distanceText(d)}，需进入 ${_geo?.radius ?? 100} 米范围内。',
            if (_message.isNotEmpty) _message,
          ].join('\n'),
          action: TextButton(
            onPressed: _openNavigation,
            child: const Text('导航过去', style: TextStyle(fontSize: 12.5)),
          ),
        );

      case _Phase.noStationCoord:
        return _noticeBox(
          theme,
          color: const Color(0xFFC62828),
          icon: Icons.map_outlined,
          title: '该站点未配置经纬度',
          body: '站点坐标缺失，无法校验位置，请联系管理员在站点信息中补全坐标后再$_verb。',
        );

      case _Phase.locating:
        return const SizedBox.shrink();

      case _Phase.error:
        final bool canOpenSettings = _failure == LocationFailure.permissionDeniedForever ||
            _failure == LocationFailure.permissionDenied;
        return _noticeBox(
          theme,
          color: const Color(0xFFC62828),
          icon: Icons.location_disabled,
          title: _fix == null ? '定位失败' : '站点信息获取失败',
          body: _message.isEmpty ? '请检查定位权限与手机定位开关后重试。' : _message,
          action: TextButton(
            onPressed: canOpenSettings ? LocationService.openAppSettings : () => _refresh(useCache: false),
            child: Text(canOpenSettings ? '去设置' : '重试', style: const TextStyle(fontSize: 12.5)),
          ),
        );
    }
  }

  Future<void> _openNavigation() async {
    final GeoCheck? geo = _geo;
    if (geo == null || !geo.station.coordConfigured) return;
    final String url = 'https://uri.amap.com/marker?position='
        '${geo.station.longitude},${geo.station.latitude}'
        '&name=${Uri.encodeComponent(geo.station.name)}&callnative=1';
    await LocationService.openUrl(url);
  }

  Widget _noticeBox(
    ThemeData theme, {
    required Color color,
    required IconData icon,
    required String title,
    required String body,
    Widget? action,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (body.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(body, style: theme.textTheme.bodySmall?.copyWith(height: 1.4)),
                ],
              ],
            ),
          ),
          if (action != null) action,
        ],
      ),
    );
  }

  Widget _card(ThemeData theme, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
      ),
      child: child,
    );
  }
}
