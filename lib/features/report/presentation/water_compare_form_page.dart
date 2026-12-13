import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:open_filex/open_filex.dart';

import '../../auth/providers/auth_providers.dart';
import '../../auth/providers/auth_state.dart';
import '../../../core/location/location_service.dart';
import '../../../core/theme/app_colors.dart';
import '../data/repair_repository.dart' show RepairStation;
import '../data/water_compare_repository.dart';
import '../domain/compare_rule.dart';
import 'checkin_widgets.dart';
import 'second_time_picker.dart';

/// 附录H 实际水样比对试验结果记录表。
///
/// 一张记录 = 站点 + 比对日期，含该站点全部水质分析仪（每台固定 4 组：
/// 质控样 / 水样1 / 水样2 / 水样3）。设备用 2×2 网格切换，下方只显示
/// 所选设备的 4 张组卡片。仪器值不可手填：选「管路 + 做样时间」后由
/// 服务端按 datatime 精确读取（标样 cn=2062 / 水样 cn=2013）。
///
/// 状态机：草稿（全可编辑、可删除）→ 提交（只允许补填空缺标准值）→
/// 已完成（只读）。检测报告 PDF 挂记录级（一张一份），任何状态都可上传/更换/删除
/// （报告通常在比对提交后几天才出来，不跟随状态机）。
///
/// 新建与位置（2026-12-10 起）：从「填报」进入要先选站点、到站打卡（与「待办 → 确认接单」
/// 一个样），通过才进本页，站点锁定、打卡位置随首次保存落库；之后续编草稿 / 补填标准值
/// 从「我的填报」进，不再定位。
class WaterCompareFormPage extends ConsumerStatefulWidget {
  const WaterCompareFormPage({
    super.key,
    this.recordId,
    this.station,
    this.checkin,
  });

  /// 非空 = 编辑已有记录（草稿 / 补填 / 只读）；空 = 新建（从「填报」进入，必带 [station] 与 [checkin]）。
  final int? recordId;

  /// 新建时到站打卡选定的站点，进来后不再换站
  final RepairStation? station;

  /// 新建时进本页前的到站打卡位置，首次保存随记录上送留档
  final AmapFix? checkin;

  @override
  ConsumerState<WaterCompareFormPage> createState() => _WaterCompareFormPageState();
}

/// 组序号 → 名称（每台设备固定 4 组）。
const List<String> _kSeqLabels = <String>['质控样', '水样1', '水样2', '水样3'];

/// 一组比对数据的本地编辑状态。
class _ItemState {
  _ItemState({required this.line});

  String line; // 'STD' / 'WATER'

  /// 做样时间（新建/草稿编辑时选择；加载已有记录时从服务端回填）。
  DateTime? sampleTime;

  /// 服务端已存的做样时间文本（提交后锁定用 / 保存回传）。
  String? serverSampleTime;

  /// 实时读数（选完时间立即调用 measure 的结果）。
  MeasureResult? measure;

  /// 服务端已存的仪器值 / 标准值快照。
  num? serverInstValue;
  num? serverStdValue;

  /// 标准值是否锁定（已提交且已填 / 已完成）。
  bool stdLocked = false;

  final TextEditingController stdCtrl = TextEditingController();

  bool get chosen => sampleTime != null || serverSampleTime != null;

  /// 当前生效的仪器值：优先实时读数，否则服务端快照。
  num? get instValue => measure?.found == true ? measure!.value : serverInstValue;
}

class _WaterCompareFormPageState extends ConsumerState<WaterCompareFormPage> {
  CompareRecord? _record; // 编辑已有记录时的服务端记录
  List<RepairStation> _stations = const <RepairStation>[];
  RepairStation? _station;
  DateTime? _compareDate;
  final TextEditingController _remarkCtrl = TextEditingController();

  List<CompareDevice> _devices = const <CompareDevice>[];
  int? _selectedFactorId;

  /// key：'$factorId-$seqNo'（1..4）。
  final Map<String, _ItemState> _items = <String, _ItemState>{};

  /// 上一次选过的时分秒（做样时间选择器的初始值）。
  PickedTime? _lastTime;

  /// 第三方检测报告（记录级，一张一份）。
  CompareAttach? _attach;

  /// 附件操作进行中（选文件 / 上传 / 下载 / 删除共用，防连点）。
  bool _attachBusy = false;

  bool _loading = true;
  bool _submitting = false;
  bool _deleting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    if (widget.recordId == null) {
      _loadNew();
    } else {
      _loadDetail();
    }
  }

  @override
  void dispose() {
    _remarkCtrl.dispose();
    for (final _ItemState st in _items.values) {
      st.stdCtrl.dispose();
    }
    super.dispose();
  }

  String get _operatorName {
    final AuthState state = ref.read(authProvider);
    final String name = state.user?.name ?? '';
    return name.isEmpty ? '未知' : name;
  }

  /// 新建 / 草稿：全部可编辑。提交后：只补填空缺标准值。已完成：只读。
  bool get _editableAll =>
      _record == null || _record!.isDraft;

  bool get _readOnly => _record != null && _record!.isCompleted;

  int get _totalGroups => _devices.length * 4;

  int get _chosenCount =>
      _items.values.where((_ItemState s) => s.chosen).length;

  int get _filledCount {
    int n = 0;
    for (final _ItemState s in _items.values) {
      if (s.chosen &&
          (num.tryParse(s.stdCtrl.text.trim()) != null || s.serverStdValue != null)) {
        n++;
      }
    }
    return n;
  }

  _ItemState _itemOf(int factorId, int seqNo) =>
      _items.putIfAbsent('$factorId-$seqNo', () => _ItemState(line: seqNo == 1 ? 'STD' : 'WATER'));

  // ------------------------------------------------------------------ 加载

  /// 新建：站点已由到站打卡定下，只拉设备
  Future<void> _loadNew() async {
    setState(() => _station = widget.station);
    await _loadDevices(widget.station!.id);
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _loadDevices(int stationId) async {
    try {
      final List<CompareDevice> devices =
          await ref.read(waterCompareRepositoryProvider).devices(stationId);
      if (!mounted) return;
      setState(() {
        _devices = devices;
        if (_selectedFactorId == null && devices.isNotEmpty) {
          _selectedFactorId = devices.first.factorId;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadError = e.toString());
    }
  }

  Future<void> _loadDetail() async {
    try {
      final WaterCompareRepository repo = ref.read(waterCompareRepositoryProvider);
      final CompareRecordDetail detail = await repo.detail(widget.recordId!);
      final CompareRecord record = detail.record;
      final List<CompareDevice> devices = await repo.devices(record.stationId);
      // 草稿可继续编辑（含换站点），需要站点列表并回选当前站点
      final List<RepairStation> stations =
          record.isDraft ? await repo.stations() : const <RepairStation>[];
      if (!mounted) return;
      setState(() {
        _record = record;
        _compareDate = DateTime.tryParse(record.compareDate);
        _remarkCtrl.text = record.remark ?? '';
        _attach = detail.attach;
        _devices = devices;
        if (devices.isNotEmpty) {
          _selectedFactorId = devices.first.factorId;
        }
        _stations = stations;
        final List<RepairStation> matched =
            stations.where((RepairStation s) => s.id == record.stationId).toList();
        _station = matched.isEmpty ? null : matched.first;
        _loading = false;
      });
      // 组状态回填
      for (final CompareItem it in detail.items) {
        final _ItemState st = _itemOf(it.factorId, it.seqNo)
          ..line = it.line
          ..serverSampleTime = it.sampleTime
          ..sampleTime = _parseDateTime(it.sampleTime)
          ..serverInstValue = it.instrumentValue
          ..serverStdValue = it.stdValue
          ..measure = it.instrumentValue == null
              ? null
              : MeasureResult(
                  found: true,
                  datatime: it.sampleTime ?? '',
                  line: it.line,
                  value: it.instrumentValue,
                  source: it.line == 'STD' ? '2062' : '2013',
                )
          ..stdLocked = record.isCompleted || (record.isSubmitted && it.stdValue != null);
        st.stdCtrl.text = it.stdValue?.toString() ?? '';
      }
      // 有已填组的设备优先展示
      for (final CompareItem it in detail.items) {
        if (it.chosen) {
          setState(() => _selectedFactorId = it.factorId);
          break;
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  static DateTime? _parseDateTime(String? s) {
    if (s == null || s.isEmpty) {
      return null;
    }
    return DateTime.tryParse(s.replaceFirst(' ', 'T'));
  }

  // ------------------------------------------------------------------ 交互

  Future<void> _pickCompareDate() async {
    if (!_editableAll || _submitting) {
      return;
    }
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _compareDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: '选择比对日期',
    );
    if (date == null || !mounted) {
      return;
    }
    setState(() => _compareDate = date);
  }

  Future<void> _pickSampleTime(CompareDevice dev, int seqNo) async {
    if (!_editableAll || _submitting) {
      return;
    }
    final _ItemState st = _itemOf(dev.factorId, seqNo);

    final DateTime base = st.sampleTime ?? _compareDate ?? DateTime.now();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: base.isAfter(DateTime.now()) ? DateTime.now() : base,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      helpText: '选择做样日期',
    );
    if (date == null || !mounted) {
      return;
    }
    final PickedTime? time =
        await showSecondTimePicker(context, initial: _lastTime ?? const PickedTime(0, 0, 0));
    if (time == null || !mounted) {
      return;
    }
    _lastTime = time;
    final DateTime dt =
        DateTime(date.year, date.month, date.day, time.hour, time.minute, time.second);
    if (dt.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: const Text('做样时间不能晚于当前时间'), backgroundColor: Colors.red.shade600),
      );
      return;
    }

    // 切换管路已清空；这里重选时间后立即读数
    final MeasureResult result;
    try {
      result = await ref.read(waterCompareRepositoryProvider).measure(
            stationId: _record?.stationId ?? _station!.id,
            factorId: dev.factorId,
            line: st.line,
            datatime: _fmtDateTime(dt),
          );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
      return;
    }
    if (!mounted) {
      return;
    }
    if (!result.found) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              '${dev.factorName} ${_kSeqLabels[seqNo - 1]} ${_fmtDateTime(dt)} 没有${st.line == 'STD' ? '标样' : '水样'}测量记录，请核对时间'),
          backgroundColor: Colors.red.shade600,
        ),
      );
      return;
    }
    setState(() {
      st.sampleTime = dt;
      st.measure = result;
      // 质控样走标样管路：用标样浓度预填标准值（可改）
      if (st.line == 'STD' && result.standard != null && st.stdCtrl.text.trim().isEmpty) {
        st.stdCtrl.text = _fmtNum(result.standard!);
      }
    });
  }

  void _switchLine(CompareDevice dev, int seqNo, String line) {
    if (!_editableAll || _submitting) {
      return;
    }
    final _ItemState st = _itemOf(dev.factorId, seqNo);
    if (st.line == line) {
      return;
    }
    setState(() {
      st.line = line;
      st.sampleTime = null; // 管路切换清空做样时间与仪器值
      st.measure = null;
      st.serverSampleTime = null;
      st.serverInstValue = null;
    });
  }

  bool get _canSubmitRecord {
    if (_submitting || !_editableAll || _station == null && _record == null) {
      return false;
    }
    if (_compareDate == null) {
      return false;
    }
    return _chosenCount > 0;
  }

  // ------------------------------------------------------------------ 保存

  List<Map<String, dynamic>> _buildItems() {
    final List<Map<String, dynamic>> out = <Map<String, dynamic>>[];
    for (final CompareDevice dev in _devices) {
      for (int seq = 1; seq <= 4; seq++) {
        final _ItemState st = _itemOf(dev.factorId, seq);
        final String? sampleTime = _editableAll
            ? (st.sampleTime == null ? null : _fmtDateTime(st.sampleTime!))
            : st.serverSampleTime;
        if (sampleTime == null) {
          continue;
        }
        num? stdValue;
        if (_editableAll) {
          final String v = st.stdCtrl.text.trim();
          stdValue = v.isEmpty ? null : num.tryParse(v);
        } else if (st.stdLocked) {
          stdValue = st.serverStdValue; // 原样回传（服务端视为无操作）
        } else {
          final String v = st.stdCtrl.text.trim();
          stdValue = v.isEmpty ? null : num.tryParse(v);
        }
        out.add(<String, dynamic>{
          'factorId': dev.factorId,
          'seqNo': seq,
          'line': st.line,
          'sampleTime': sampleTime,
          'stdValue': ?stdValue,
        });
      }
    }
    return out;
  }

  Future<void> _save({required bool submit}) async {
    final int stationId = _record?.stationId ?? _station?.id ?? 0;
    if (stationId == 0 || _compareDate == null) {
      return;
    }
    setState(() => _submitting = true);
    try {
      final Map<String, dynamic> result =
          await ref.read(waterCompareRepositoryProvider).save(
                id: _record?.id,
                stationId: stationId,
                compareDate: _fmtDate(_compareDate!),
                remark: _editableAll ? _remarkCtrl.text.trim() : null,
                submit: submit,
                items: _buildItems(),
                // 到站打卡位置只在新建时带：首次保存落库，之后续编 / 补填不再定位
                location: widget.recordId == null ? widget.checkin?.toLocationPayload() : null,
              );
      if (!mounted) {
        return;
      }
      final String status = (result['status'] ?? '').toString();
      final String msg = switch (status) {
        'DRAFT' => '已保存草稿',
        'COMPLETED' => '已完成：误差与测定结果已计算',
        _ => '已提交，待补填标准值',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
    }
  }

  Future<void> _deleteDraft() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除草稿'),
        content: const Text('删除后不可恢复，确定删除这张比对草稿吗？'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true || !mounted) {
      return;
    }
    setState(() => _deleting = true);
    try {
      await ref.read(waterCompareRepositoryProvider).delete(_record!.id);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('草稿已删除')));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
    }
  }

  // ------------------------------------------------------------------ 检测报告附件

  /// 选 PDF → 上传（已有一份时整体替换，服务端处理）。
  Future<void> _pickAndUploadAttach() async {
    if (_record == null || _attachBusy) {
      return;
    }
    final FilePickerResult? picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const <String>['pdf'],
      dialogTitle: '选择检测报告 PDF',
    );
    final String? path = (picked == null || picked.files.isEmpty)
        ? null
        : picked.files.single.path;
    if (path == null || path.isEmpty) {
      return;
    }
    setState(() => _attachBusy = true);
    try {
      final CompareAttach attach = await ref
          .read(waterCompareRepositoryProvider)
          .uploadAttach(_record!.id, path);
      if (!mounted) return;
      setState(() {
        _attach = attach;
        _attachBusy = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('检测报告已上传')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _attachBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
    }
  }

  /// 下载到临时目录后调系统应用打开。
  Future<void> _openAttach() async {
    if (_attach == null || _attachBusy) {
      return;
    }
    setState(() => _attachBusy = true);
    try {
      final String path = await ref
          .read(waterCompareRepositoryProvider)
          .downloadAttach(_record!.id, _attach!.fileName);
      final OpenResult result = await OpenFilex.open(path);
      if (!mounted) return;
      setState(() => _attachBusy = false);
      if (result.type != ResultType.done) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('手机上没有可以打开 PDF 的应用，请安装一个 PDF 阅读器'),
            backgroundColor: Colors.orange.shade700,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _attachBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
    }
  }

  Future<void> _deleteAttach() async {
    if (_attach == null || _attachBusy) {
      return;
    }
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('删除检测报告'),
        content: const Text('删除后可重新上传，确定删除这份检测报告吗？'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true || !mounted) {
      return;
    }
    setState(() => _attachBusy = true);
    try {
      await ref.read(waterCompareRepositoryProvider).deleteAttach(_record!.id);
      if (!mounted) return;
      setState(() {
        _attach = null;
        _attachBusy = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('检测报告已删除')));
    } catch (e) {
      if (!mounted) return;
      setState(() => _attachBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
    }
  }

  // ------------------------------------------------------------------ 格式

  static String _p(int v) => v.toString().padLeft(2, '0');

  static String _fmtDate(DateTime d) => '${d.year}-${_p(d.month)}-${_p(d.day)}';

  static String _fmtDateTime(DateTime d) =>
      '${_fmtDate(d)} ${_p(d.hour)}:${_p(d.minute)}:${_p(d.second)}';

  /// 数值显示去掉多余的小数零（1.483000 → 1.483）。
  static String _fmtNum(num v) {
    final String s = v.toString();
    if (s.contains('.') && !s.contains('e') && !s.contains('E')) {
      final String t = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
      return t.isEmpty ? s : t;
    }
    return s;
  }

  // ------------------------------------------------------------------ 界面

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('实际水样比对'),
        actions: <Widget>[
          if (_record != null && _record!.isDraft && !_submitting)
            IconButton(
              tooltip: '删除草稿',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: _deleting ? null : _deleteDraft,
            ),
        ],
      ),
      body: _buildBody(theme),
      bottomNavigationBar: _readOnly || _loading || _loadError != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: _editableAll
                    ? Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _submitting ? null : () => _save(submit: false),
                              style: OutlinedButton.styleFrom(
                                  minimumSize: const Size.fromHeight(46)),
                              child: const Text('保存草稿'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _canSubmitRecord ? () => _save(submit: true) : null,
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(46)),
                              child: Text(_submitting ? '提交中…' : '提交'),
                            ),
                          ),
                        ],
                      )
                    : FilledButton(
                        onPressed: _submitting ? null : () => _save(submit: false),
                        style:
                            FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
                        child: Text(_submitting ? '保存中…' : '保存标准值'),
                      ),
              ),
            ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _devices.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text('加载失败：$_loadError', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => widget.recordId == null ? _loadNew() : _loadDetail(),
                  child: const Text('重试'),
                ),
              ],
            ),
        ),
      );
    }

    final List<CompareDevice> matched =
        _devices.where((CompareDevice d) => d.factorId == _selectedFactorId).toList();
    final CompareDevice? selected = matched.isEmpty ? null : matched.first;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: <Widget>[
        // ---------------------------------------------- 状态提示（已有记录）
        if (_record != null) _statusBanner(theme),

        // ---------------------------------------------- 站点
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _record == null
              // 新建：站点在到站打卡时已定，不可改
              ? LockedStationTile(station: widget.station!)
              : _editableAll
                  ? _stationDropdown(theme)
                  : Row(
                      children: <Widget>[
                        Icon(Icons.place_outlined, size: 16, color: theme.hintColor),
                        const SizedBox(width: 6),
                        Text(_record?.stationName ?? '',
                            style: const TextStyle(fontSize: 14)),
                      ],
                    ),
        ),

        // ---------------------------------------------- 比对日期
        if (_editableAll)
          _dateTile(theme)
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('比对日期：${_record?.compareDate ?? ''}',
                style: const TextStyle(fontSize: 14)),
          ),

        // ---------------------------------------------- 检测报告（记录级附件）
        _attachSection(theme),

        // ---------------------------------------------- 设备网格
        _sectionTitle('设备'),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '已选 $_chosenCount/$_totalGroups 组 · 已补填 $_filledCount/${_chosenCount == 0 ? 0 : _chosenCount}',
            style: TextStyle(fontSize: 12, color: theme.hintColor),
          ),
        ),
        _deviceGrid(theme),
        if (selected != null) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 2),
            child: Text(
              '${selected.factorName} · ${selected.name}${selected.model.isEmpty ? '' : ' ${selected.model}'}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          ...List<int>.generate(4, (int i) => i + 1)
              .map((int seq) => _groupCard(theme, selected, seq)),
        ],

        // ---------------------------------------------- 备注
        if (_editableAll) ...<Widget>[
          _sectionTitle('备注（选填）'),
          TextField(
            controller: _remarkCtrl,
            enabled: !_submitting,
            maxLength: 255,
            maxLines: 2,
            decoration: const InputDecoration(
              counterText: '',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],

        // ---------------------------------------------- 提交信息
        _sectionTitle('提交信息'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(4),
            color: theme.disabledColor.withValues(alpha: 0.04),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _record == null
                      ? '提交人：$_operatorName'
                      : '提交人：${_record!.submitterName ?? '-'}'
                          '${(_record!.submitTime ?? '').isEmpty ? '' : ' · ${_record!.submitTime}'}',
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
        // 新建时带上到站打卡的位置（续编 / 补填不再定位，不显示）
        if (_record == null) ...<Widget>[
          const SizedBox(height: 10),
          CheckinLocationLine(checkin: widget.checkin!),
        ],
      ],
    );
  }

  Widget _statusBanner(ThemeData theme) {
    final (String text, Color bg, Color fg) = switch (_record!.status) {
      'DRAFT' => ('草稿', AppColors.successSoft, AppColors.success),
      'SUBMITTED' => ('待补填 · 仅可补填标准值', AppColors.warningSoft, AppColors.warning),
      _ => ('已完成', theme.disabledColor.withValues(alpha: 0.12), theme.hintColor),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(fontSize: 12.5, color: fg)),
      ),
    );
  }

  /// 检测报告（记录级附件，一次比对一份）。
  ///
  /// 新建记录尚未保存时只提示；已有记录不限状态，都可上传 / 查看 / 更换 / 删除
  /// （第三方报告通常在比对提交后几天才出来；删除仅限提交人或管理员，服务端校验）。
  Widget _attachSection(ThemeData theme) {
    final Widget leading = Icon(
      _attach == null ? Icons.picture_as_pdf_outlined : Icons.picture_as_pdf,
      size: 17,
      color: _attach == null ? theme.hintColor : theme.colorScheme.primary,
    );
    final Widget content;
    if (_record == null) {
      content = Row(
        children: <Widget>[
          leading,
          const SizedBox(width: 8),
          Expanded(
            child: Text('检测报告（一次比对一份）· 保存后可上传',
                style: TextStyle(fontSize: 13.5, color: theme.hintColor)),
          ),
        ],
      );
    } else if (_attach == null) {
      content = Row(
        children: <Widget>[
          leading,
          const SizedBox(width: 8),
          const Expanded(child: Text('检测报告 · 未上传', style: TextStyle(fontSize: 13.5))),
          TextButton.icon(
            onPressed: _attachBusy ? null : _pickAndUploadAttach,
            icon: _attachBusy
                ? const SizedBox(width: 14, height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.upload_file_outlined, size: 16),
            label: const Text('上传'),
          ),
        ],
      );
    } else {
      final CompareAttach a = _attach!;
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              leading,
              const SizedBox(width: 8),
              Expanded(
                child: Text(a.fileName,
                    style: const TextStyle(fontSize: 13.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              TextButton.icon(
                onPressed: _attachBusy ? null : _openAttach,
                icon: _attachBusy
                    ? const SizedBox(width: 14, height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.visibility_outlined, size: 16),
                label: const Text('查看'),
              ),
            ],
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '${a.sizeText}'
                  '${a.uploaderName == null || a.uploaderName!.isEmpty ? '' : ' · ${a.uploaderName}'}'
                  '${(a.uploadTime ?? '').isEmpty ? '' : ' · ${a.uploadTime}'}',
                  style: TextStyle(fontSize: 12, color: theme.hintColor),
                ),
              ),
              TextButton.icon(
                onPressed: _attachBusy ? null : _pickAndUploadAttach,
                icon: const Icon(Icons.swap_horiz, size: 16),
                label: const Text('更换'),
              ),
              TextButton.icon(
                onPressed: _attachBusy ? null : _deleteAttach,
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('删除'),
              ),
            ],
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(4),
        ),
        child: content,
      ),
    );
  }

  Widget _stationDropdown(ThemeData theme) {
    if (_stations.length > 1) {
      return DropdownButtonFormField<RepairStation>(
        initialValue: _station,
        decoration: const InputDecoration(
          labelText: '站点',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        items: _stations
            .map((RepairStation s) => DropdownMenuItem<RepairStation>(
                  value: s,
                  child: Text(s.name),
                ))
            .toList(),
        onChanged: _submitting
            ? null
            : (RepairStation? s) {
                setState(() {
                  _station = s;
                  _devices = const <CompareDevice>[];
                  _selectedFactorId = null;
                });
                if (s != null) {
                  _loadDevices(s.id);
                }
              },
      );
    }
    if (_station != null) {
      return Row(
        children: <Widget>[
          Icon(Icons.place_outlined, size: 16, color: theme.hintColor),
          const SizedBox(width: 6),
          Text(_station!.name, style: const TextStyle(fontSize: 14)),
        ],
      );
    }
    if (_record != null) {
      return Row(
        children: <Widget>[
          Icon(Icons.place_outlined, size: 16, color: theme.hintColor),
          const SizedBox(width: 6),
          Text(_record!.stationName, style: const TextStyle(fontSize: 14)),
        ],
      );
    }
    return Text('没有可选站点', style: TextStyle(fontSize: 13, color: theme.hintColor));
  }

  Widget _dateTile(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: _pickCompareDate,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  _compareDate == null
                      ? '比对日期 *：请选择'
                      : '比对日期 *：${_fmtDate(_compareDate!)}',
                  style: TextStyle(
                      fontSize: 14,
                      color: _compareDate == null ? theme.hintColor : null),
                ),
              ),
              Icon(Icons.calendar_month_outlined, size: 18, color: theme.hintColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _deviceGrid(ThemeData theme) {
    if (_devices.isEmpty) {
      return Text('该站点没有可参与比对的分析仪', style: TextStyle(fontSize: 13, color: theme.hintColor));
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 3.6,
      ),
      itemCount: _devices.length,
      itemBuilder: (BuildContext ctx, int i) {
        final CompareDevice d = _devices[i];
        final bool selected = d.factorId == _selectedFactorId;
        final int chosen =
            List<int>.generate(4, (int x) => x + 1).where((int seq) => _itemOf(d.factorId, seq).chosen).length;
        final int filled = List<int>.generate(4, (int x) => x + 1)
            .where((int seq) {
              final _ItemState s = _itemOf(d.factorId, seq);
              return s.chosen &&
                  (num.tryParse(s.stdCtrl.text.trim()) != null || s.serverStdValue != null);
            }).length;
        return InkWell(
          onTap: () => setState(() => _selectedFactorId = d.factorId),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: selected ? theme.colorScheme.primary.withValues(alpha: 0.08) : null,
              border: Border.all(
                color: selected ? theme.colorScheme.primary : theme.dividerColor,
                width: selected ? 1.4 : 1,
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(d.factorName,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? theme.colorScheme.primary : null,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
                Text(
                  filled < chosen ? '$chosen/4 待补${chosen - filled}' : '$chosen/4',
                  style: TextStyle(
                      fontSize: 12,
                      color: chosen > 0 ? theme.colorScheme.primary : theme.hintColor)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _groupCard(ThemeData theme, CompareDevice dev, int seqNo) {
    final _ItemState st = _itemOf(dev.factorId, seqNo);
    final String seqLabel = _kSeqLabels[seqNo - 1];
    final num? instValue = st.instValue;
    final String? sampleTimeText = _editableAll
        ? (st.sampleTime == null ? null : _fmtDateTime(st.sampleTime!))
        : st.serverSampleTime;

    // 结果：仪器值 + 标准值都有时本地即时计算（与服务端同规则）
    final num? stdValue =
        num.tryParse(st.stdCtrl.text.trim()) ?? st.serverStdValue;
    final CompareResult? calc = (instValue != null && stdValue != null)
        ? evaluateCompare(dev.factorName, instValue, stdValue)
        : null;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // ---- 标题 + 管路切换
            Row(
              children: <Widget>[
                Text(seqLabel,
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                const Spacer(),
                if (_editableAll)
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 11),
                    ),
                    segments: const <ButtonSegment<String>>[
                      ButtonSegment<String>(value: 'STD', label: Text('标样管')),
                      ButtonSegment<String>(value: 'WATER', label: Text('水样管')),
                    ],
                    selected: <String>{st.line},
                    onSelectionChanged: (Set<String> s) => _switchLine(dev, seqNo, s.first),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            // ---- 做样时间
            InkWell(
              onTap: _editableAll ? () => _pickSampleTime(dev, seqNo) : null,
              borderRadius: BorderRadius.circular(4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                decoration: BoxDecoration(
                  border: Border.all(color: theme.dividerColor),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                child: Text(
                  sampleTimeText == null
                      ? '做样时间 *：请选择'
                      : '做样时间 *：$sampleTimeText',
                        style: TextStyle(
                            fontSize: 13,
                            color: sampleTimeText == null ? theme.hintColor : null),
                      ),
                    ),
                    if (_editableAll)
                      Icon(Icons.schedule, size: 17, color: theme.hintColor),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),

            // ---- 仪器值（只读，自动读取）
            Row(
              children: <Widget>[
                Text('仪器值',
                    style: TextStyle(fontSize: 12.5, color: theme.hintColor)),
                const SizedBox(width: 10),
                Expanded(
                  child: instValue == null
                      ? Text('自动读取',
                          style: TextStyle(fontSize: 12.5, color: theme.hintColor))
                      : Text('${_fmtNum(instValue)} mg/L',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                ),
                if (instValue != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      'cn=${st.line == 'STD' ? '2062' : '2013'}',
                      style: TextStyle(
                          fontSize: 10.5, color: theme.colorScheme.primary),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            // ---- 标准值
            TextField(
              controller: st.stdCtrl,
              enabled: !_readOnly && !_submitting && !st.stdLocked,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '标准值',
                suffixText: 'mg/L',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),

            // ---- 结果（只显示当前档位用的那一种误差）
            if (calc != null) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      calc.isAbs == true
                          ? '绝对误差 ${_fmtNum(calc.absError!)}（允许 ±${calc.tolLabel}）'
                          : '相对误差 ${_fmtNum(calc.relError!)}%（允许 ±${calc.tolLabel}%）',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: (calc.isPass ?? false)
                          ? AppColors.successSoft
                          : AppColors.dangerSoft,
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(
                      (calc.isPass ?? false) ? '合格' : '不合格',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: (calc.isPass ?? false) ? AppColors.success : AppColors.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(text, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
      );
}
