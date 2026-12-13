import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/geo_utils.dart';
import '../../../core/location/location_service.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/storage/app_storage.dart';
import '../data/station_build_repository.dart';
import '../domain/todo_order.dart';

/// 建站工单页。
///
/// 业务全流程只有三步，平台只做第一步（下发一条信息）：
///   1. Web 新建站点 → 平台下发本工单；
///   2. 运维把本页展示的五项信息录入现场仪器；
///   3. 运维点「完成建站」→ 服务端校验定位在站点范围内才允许提交。
///
/// 本页没有表单要填，唯一的服务端逻辑是第 3 步的定位校验。
///
/// **不给任何绕过校验的入口**：超范围就提交不了，工单留在「处理中」，
/// 运维要么走到范围内再提交，要么自己打电话找管理员——这是明确的业务决定。
class StationBuildPage extends ConsumerStatefulWidget {
  const StationBuildPage({super.key, required this.order});

  final TodoOrder order;

  @override
  ConsumerState<StationBuildPage> createState() => _StationBuildPageState();
}

enum _Phase {
  /// 加载配置快照中
  loading,

  /// 已定位且在范围内，可以提交
  ready,

  /// 已定位但超出范围
  outOfRange,

  /// 站点没配经纬度，谁都提交不了
  noStationCoord,

  /// 定位失败 / 接口失败
  error,
}

class _StationBuildPageState extends ConsumerState<StationBuildPage> {
  StationBuildInfo _info = StationBuildInfo.empty;
  AmapFix? _fix;
  _Phase _phase = _Phase.loading;
  LocationFailure? _failure;
  String _message = '';
  bool _submitting = false;
  int? _distance;
  int? _radius;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    await _loadInfo();

    final SettingsStore settings = ref.read(settingsStoreProvider);
    if (!settings.locationConsentAccepted) {
      final bool ok = await _showConsentDialog() ?? false;
      if (!ok) {
        if (!mounted) return;
        setState(() {
          _phase = _Phase.error;
          _failure = LocationFailure.permissionDenied;
          _message = '未同意定位说明，暂时无法完成建站。如需提交请重新进入并同意。';
        });
        return;
      }
      settings.locationConsentAccepted = true;
    }
    await _locate(useCache: true);
  }

  Future<bool?> _showConsentDialog() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('完成建站需要获取位置'),
        content: const Text(
          '为了确认你确实在站点范围内，完成建站时会获取一次你的位置（经纬度与地址），'
          '并随该工单保存留档。位置只在提交时获取，不会持续定位或用于其它用途。',
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('不同意')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('同意并继续')),
        ],
      ),
    );
  }

  Future<void> _loadInfo() async {
    try {
      final StationBuildInfo info =
          await ref.read(stationBuildRepositoryProvider).info(widget.order.id);
      if (!mounted) return;
      setState(() => _info = info);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = '建站信息获取失败：${e.message}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = '建站信息获取失败：$e';
      });
    }
  }

  /// 只定位，不预判范围——是否在范围内由服务端在提交时判定，这里只负责把位置取到。
  Future<void> _locate({required bool useCache}) async {
    setState(() {
      if (_phase != _Phase.error) _phase = _Phase.loading;
      _message = '';
      _failure = null;
    });
    try {
      final AmapFix fix = await LocationService.locate(useCache: useCache);
      if (!mounted) return;
      setState(() {
        _fix = fix;
        _phase = _Phase.ready;
      });
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _failure = e.reason;
        _message = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.error;
        _message = '定位失败：$e';
      });
    }
  }

  Future<void> _complete() async {
    final AmapFix? fix = _fix;
    if (fix == null || _submitting) return;

    setState(() => _submitting = true);
    try {
      await ref.read(stationBuildRepositoryProvider).complete(
            orderId: widget.order.id,
            longitude: fix.longitude,
            latitude: fix.latitude,
            accuracy: fix.accuracy,
            address: fix.displayAddress,
          );
      LocationService.clearCache();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on StationBuildRejected catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _message = e.message;
        _distance = e.distance;
        _radius = e.radius;
        switch (e.reject) {
          case StationBuildReject.outOfRange:
            _phase = _Phase.outOfRange;
          case StationBuildReject.stationCoordMissing:
            _phase = _Phase.noStationCoord;
          case StationBuildReject.locationRequired:
          case StationBuildReject.accuracyLow:
          case StationBuildReject.other:
            _phase = _Phase.error;
        }
      });
      // 精度不足时换一次实时定位，别让运维拿着上一次的粗定位反复试
      if (e.reject == StationBuildReject.accuracyLow) {
        await _locate(useCache: false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _message = '提交失败：$e';
      });
    }
  }

  void _copy(String label, String value) {
    if (value.isEmpty) return;
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label 已复制'), duration: const Duration(seconds: 1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool canSubmit = _phase == _Phase.ready && _fix != null && !_submitting;

    return Scaffold(
      appBar: AppBar(title: const Text('建站信息')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
        children: <Widget>[
          _buildNotice(theme),
          const SizedBox(height: 10),
          _buildInfoCard(theme),
          const SizedBox(height: 10),
          _buildLocationCard(theme),
          const SizedBox(height: 10),
          _buildSteps(theme),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: SizedBox(
            height: 46,
            child: FilledButton(
              onPressed: canSubmit ? _complete : null,
              child: Text(
                _submitting
                    ? '提交中…'
                    : (_phase == _Phase.loading ? '正在定位…' : '完成建站'),
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoCard(ThemeData theme) {
    return _card(
      theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('请将以下信息录入现场仪器',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('以下为平台下发时的配置，之后修改站点信息不会影响本页。',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
          const Divider(height: 18),
          _infoRow(theme, '站点名称', _info.stationName, copyable: true),
          _infoRow(theme, '站点编码', _info.stationCode, copyable: true),
          _infoRow(theme, '上传 IP', _info.uploadIp, copyable: true),
          _infoRow(theme, '上传端口', _info.uploadPort == 0 ? '' : '${_info.uploadPort}',
              copyable: true),
          _infoRow(theme, '密码', _info.password, copyable: true, sensitive: true),
        ],
      ),
    );
  }

  Widget _infoRow(
    ThemeData theme,
    String label,
    String value, {
    bool copyable = false,
    bool sensitive = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 78,
            child: Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
          ),
          Expanded(
            child: SelectableText(
              value.isEmpty ? '—' : value,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                fontFamily: sensitive ? 'monospace' : null,
              ),
            ),
          ),
          if (copyable && value.isNotEmpty)
            IconButton(
              tooltip: '复制',
              icon: const Icon(Icons.copy, size: 17),
              onPressed: () => _copy(label, value),
            ),
        ],
      ),
    );
  }

  Widget _buildLocationCard(ThemeData theme) {
    final AmapFix? fix = _fix;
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
                  fix == null ? '正在定位…' : fix.displayAddress,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                if (fix != null && fix.accuracy > 0) ...<Widget>[
                  const SizedBox(height: 4),
                  Text('定位精度 ±${fix.accuracy.round()} 米',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
                ],
              ],
            ),
          ),
          TextButton(
            onPressed: _phase == _Phase.loading ? null : () => _locate(useCache: false),
            child: const Text('重新定位', style: TextStyle(fontSize: 12.5)),
          ),
        ],
      ),
    );
  }

  Widget _buildSteps(ThemeData theme) {
    return _card(
      theme,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('操作步骤', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          _step(theme, '1', '把上面的站点编码、上传 IP、端口、密码录入现场仪器'),
          _step(theme, '2', '确认仪器能正常上传数据'),
          _step(theme, '3', '在站点范围内点击「完成建站」'),
        ],
      ),
    );
  }

  Widget _step(ThemeData theme, String no, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Text(no, style: TextStyle(fontSize: 11, color: theme.colorScheme.primary)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodySmall?.copyWith(height: 1.4))),
        ],
      ),
    );
  }

  Widget _buildNotice(ThemeData theme) {
    switch (_phase) {
      case _Phase.ready:
        return const SizedBox.shrink();

      case _Phase.outOfRange:
        return _noticeBox(
          theme,
          color: const Color(0xFFC62828),
          icon: Icons.wrong_location_outlined,
          title: '不在站点范围内，无法提交',
          body: <String>[
            if (_distance != null)
              '当前${GeoUtils.distanceText(_distance)}，需在 ${_radius ?? 100} 米范围内提交。',
            if (_message.isNotEmpty) _message,
            '如有疑问请咨询管理员。',
          ].join('\n'),
        );

      case _Phase.noStationCoord:
        return _noticeBox(
          theme,
          color: const Color(0xFFC62828),
          icon: Icons.map_outlined,
          title: '该站点未配置经纬度',
          body: '站点坐标缺失，无法校验位置，请联系管理员补全坐标后再提交。',
        );

      case _Phase.loading:
        return const SizedBox.shrink();

      case _Phase.error:
        final bool canOpenSettings = _failure == LocationFailure.permissionDeniedForever ||
            _failure == LocationFailure.permissionDenied;
        return _noticeBox(
          theme,
          color: const Color(0xFFC62828),
          icon: Icons.location_disabled,
          title: _fix == null ? '定位失败' : '提交失败',
          body: _message.isEmpty ? '请检查定位权限与手机定位开关后重试。' : _message,
          action: TextButton(
            onPressed: canOpenSettings ? LocationService.openAppSettings : () => _locate(useCache: false),
            child: Text(canOpenSettings ? '去设置' : '重试', style: const TextStyle(fontSize: 12.5)),
          ),
        );
    }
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
          ?action,
        ],
      ),
    );
  }

  Widget _card(ThemeData theme, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
      ),
      child: child,
    );
  }
}
