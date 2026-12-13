import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_providers.dart';
import '../../report/data/repair_repository.dart';
import '../data/order_repository.dart';
import '../domain/alarm_check_data.dart';
import '../domain/candidate_check.dart';
import '../domain/episode_timeline.dart';
import '../domain/todo_order.dart';

/// 工单处理页（附录D 不合格闭环 / 报警工单处置 / 检修记录工单）。
///
/// 标样核查工单的页面顺序：
///   0. 报警数据 —— 触发派单的复测核查 + 首轮不合格后的 3020 校准
///      （只读；仅附录D 标样核查工单展示，其它工单一律不加载不渲染）
///   1. 现场情况及运维工作内容（必填）
///   2. 人工校准后标样核查结果 —— 认领维护后那次合格的核查记录（必填）
///   3. 附加表单（可选）—— 仪器故障 / 试剂失效 / 标准样品失效，选一种填对应附表；不涉及可留空
///
/// 报警引擎自动开出的普通报警工单（检修/试剂/水质/诊断等，source_key=ALARM:*）没有核查记录
/// 可认领，只保留「现场情况」和「附加表单」，填完现场情况即可办结。
/// 附录D 标样核查工单的判别用 `isStdCheckOrder`（source_key 前缀 STD_CHECK: 或 rule_code=2062），
/// 不能再用 task_source_code——2026-12-02 起标样核查单也写 zn_alarm_data（Web 抽屉关联用）。
///
/// 检修记录工单（`isRepairOrder`）的表单就是附录E 检修记录，与「填报 → 附录E 检修记录」同一口径
/// （form/13 §2）：设备名称/型号只读带出、开始时间、故障现象及原因、处理过程及结果、结束时间、
/// 运维人员取登录账号。没有单独的「现场情况」框，处理过程及结果同时写进工单的 handle_process。
/// 其它工单在附加表单里选「仪器故障」时，填的也是这同一套附录E 字段。
///
/// 关键约束：核查记录必须合格且未被别的工单认领，否则办结按钮不可点（后端还会再校验一次）。
class OrderFinishPage extends ConsumerStatefulWidget {
  const OrderFinishPage({super.key, required this.order});

  final TodoOrder order;

  @override
  ConsumerState<OrderFinishPage> createState() => _OrderFinishPageState();
}

class _OrderFinishPageState extends ConsumerState<OrderFinishPage> {
  static const Map<String, String> _categoryLabels = <String, String>{
    'INSTRUMENT': '仪器故障',
    'REAGENT': '试剂失效',
    'STANDARD_SAMPLE': '标准样品失效',
  };

  static const Map<String, String> _categoryForms = <String, String>{
    'INSTRUMENT': '附录E 检修记录',
    'REAGENT': '附录F 试剂更换记录',
    'STANDARD_SAMPLE': '附录G 标准样品更换记录',
  };

  /// 附录E 检修记录：与「填报 → 附录E 检修记录」（RepairFormPage）同一口径，见 form/13 §2。
  /// 设备名称/型号只读带出、运维人员取登录账号，真正采集的只有下面 4 项；
  /// 故障描述只有「故障现象及原因」一个框，不再收维修人/校验人/校验结论那组老字段。
  static const List<_FieldDef> _instrumentFields = <_FieldDef>[
    _FieldDef('fault_time', '开始时间', _FieldKind.dateTime, required: true),
    _FieldDef('fault_cause', '故障现象及原因', _FieldKind.multiline,
        required: true, minLength: 5, hint: '如：进样泵不吸液，柱塞密封圈老化'),
    _FieldDef('process_result', '处理过程及结果', _FieldKind.multiline,
        required: true, hint: '如：更换柱塞密封圈，清洗进样管路，连续 3 次核查合格'),
    _FieldDef('resume_time', '结束时间', _FieldKind.dateTime, required: true),
  ];

  /// 附录F 试剂更换：只有 6 项，更换时间不采集（服务端取提交时间）
  static const List<_FieldDef> _reagentFields = <_FieldDef>[
    _FieldDef('instrument_name', '仪器名称', _FieldKind.text, required: true,
        hint: '默认取工单的设备名称，可改'),
    _FieldDef('spec_model', '规格型号', _FieldKind.text, hint: '如 GR-3411 / 500mL/瓶'),
    _FieldDef('item_name', '试剂名称', _FieldKind.text, required: true, hint: '如：氨氮试剂'),
    _FieldDef('qty', '更换数量', _FieldKind.number, hint: '1'),
    _FieldDef('unit', '单位', _FieldKind.text, hint: '瓶 / 袋 / 盒'),
    _FieldDef('reason', '更换原因', _FieldKind.multiline, hint: '如：试剂过期 / 余量不足'),
  ];

  static const List<_FieldDef> _sampleFields = <_FieldDef>[
    _FieldDef('item_name', '标准样品名称', _FieldKind.text, required: true),
    _FieldDef('conc', '浓度', _FieldKind.number),
    _FieldDef('unit', '浓度单位', _FieldKind.text, hint: 'mg/L'),
    _FieldDef('prep_time', '配制时间', _FieldKind.dateTime),
    _FieldDef('change_time', '更换时间', _FieldKind.dateTime, required: true),
    _FieldDef('qty', '数量', _FieldKind.number),
    _FieldDef('prep_user', '配制人员', _FieldKind.text),
    _FieldDef('operator_name', '更换人员', _FieldKind.text),
    _FieldDef('expire_date', '有效期至', _FieldKind.dateTime),
    _FieldDef('certificate_no', '证书编号', _FieldKind.text),
    _FieldDef('checker_name', '核查人', _FieldKind.text),
  ];

  String? _category;
  final Map<String, TextEditingController> _textCtrls = <String, TextEditingController>{};
  final Map<String, DateTime> _dates = <String, DateTime>{};
  final TextEditingController _processCtrl = TextEditingController();

  List<CandidateCheck> _candidates = const <CandidateCheck>[];
  bool _loadingChecks = false;
  bool _checksLoaded = false;
  int? _selectedCheckId;
  bool _submitting = false;

  EpisodeTimeline? _timeline;
  bool _loadingTimeline = true;

  /// 附录D 报警数据：触发派单的复测核查 + 首轮不合格后的 3020 校准
  AlarmCheckData? _alarmData;
  bool _loadingAlarmData = false;

  /// 附录E 的设备：按工单设备到站点分析仪台账里对上的那一台（名称/型号只读带出）。
  /// 对不上（如数采仪不在台账）或还没加载完时为 null。
  RepairDevice? _repairDevice;
  bool _loadingDevice = false;

  @override
  void initState() {
    super.initState();
    // 普通报警工单没有关联的核查/校准事件，不必请求时间线
    if (!widget.order.isAlarmOrder) {
      _loadTimeline();
    } else {
      _loadingTimeline = false;
    }
    // 附录D 标样核查工单：加载本次报警数据（其它工单不请求不展示）
    if (widget.order.isAlarmOrder && widget.order.ruleCode == '2062') {
      _loadAlarmData();
    }
    _presetCategory();
    if (widget.order.isRepairOrder) {
      _ensureRepairDevice();
      // 开始时间默认取工单的发生时间：故障在派单前就已发生，这样停机时长才有意义；可改
      final DateTime? occurred = DateTime.tryParse(widget.order.taskTime ?? '');
      if (occurred != null) _dates['fault_time'] = occurred;
    }
  }

  /// 按工单类型带出附表（2026-12-01）：
  /// 试剂更换工单 → 默认「试剂失效」（只是预选，可改可取消）；
  /// 检修记录工单 → 锁定「仪器故障」即附录E 检修记录，不可改选（见类注释）。
  void _presetCategory() {
    final String type = widget.order.taskType;
    if (type == '试剂更换工单') {
      setState(() => _category = 'REAGENT');
      _fillInstrumentName();
    } else if (type == '检修记录工单') {
      setState(() => _category = 'INSTRUMENT');
    }
  }

  @override
  void dispose() {
    _processCtrl.dispose();
    for (final TextEditingController c in _textCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<_FieldDef> get _fields {
    switch (_category) {
      case 'INSTRUMENT':
        return _instrumentFields;
      case 'REAGENT':
        return _reagentFields;
      case 'STANDARD_SAMPLE':
        return _sampleFields;
      default:
        return const <_FieldDef>[];
    }
  }

  CandidateCheck? get _selected {
    for (final CandidateCheck c in _candidates) {
      if (c.id == _selectedCheckId) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TodoOrder o = widget.order;
    // 附录E 的运维人员 = 当前登录账号，只读
    final String operatorName =
        _category == 'INSTRUMENT' ? (ref.watch(authProvider).user?.name ?? '') : '';

    return Scaffold(
      // 检修记录工单的表单就是附录E，标题与「填报 → 附录E 检修记录」保持一致
      appBar: AppBar(title: Text(o.isRepairOrder ? '附录E 检修记录' : '处理工单')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 120),
        children: <Widget>[
          // ------------------------------------------------ 工单摘要（可折叠：展开看核查与校准）
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(o.stationName ?? '未知站点',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 6),
                      Text('${o.taskType} · ${o.deviceName ?? '-'} · ${o.taskNumber}',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
                      const SizedBox(height: 8),
                      Text(o.taskContent ?? o.dispatchReason ?? '—', style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
                if (!o.isAlarmOrder)
                  Container(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.28),
                    child: Theme(
                      data: theme.copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        backgroundColor: Colors.transparent,
                        collapsedBackgroundColor: Colors.transparent,
                        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        title: Row(
                          children: <Widget>[
                            Icon(Icons.timeline, size: 15, color: theme.colorScheme.primary),
                            const SizedBox(width: 5),
                            const Text('标液核查与校准数据',
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(left: 20, top: 2),
                          child: Text(_timelineSummary,
                              style: TextStyle(fontSize: 11, color: theme.hintColor)),
                        ),
                        children: <Widget>[_buildTimeline(theme)],
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // ------------------------------------------------ 报警数据（仅附录D 标样核查工单）
          if (o.isAlarmOrder && o.ruleCode == '2062') _buildAlarmData(theme),

          // ------------------------------------------------ 1. 现场情况及运维工作内容
          // （检修记录工单没有这一框：附录E 的「处理过程及结果」就是它，提交时写进工单 handle_process）
          if (!o.isRepairOrder) ...<Widget>[
            _sectionTitle('1. 现场情况及运维工作内容', required: true),
            TextField(
              controller: _processCtrl,
              maxLines: 5,
              minLines: 3,
              enabled: !_submitting,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: '写清现场现象、做了什么处理（如：进样管结晶堵塞，拆下超声清洗并更换泵管）',
                border: OutlineInputBorder(),
              ),
            ),
          ],

          // ------------------------------------------------ 2. 人工校准后标样核查结果（仅附录D 标样核查工单）
          if (o.isStdCheckOrder) ...<Widget>[
            _sectionTitle('2. 人工校准后标样核查结果', required: true),
            Text(
              '现场处理（人工校准）完成后，在仪器上点「标液核查」，结果合格并上传后在此认领那一条。'
              '不合格的记录不可认领（不合格就继续处理，不许办结）。',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: (_submitting || _loadingChecks) ? null : _loadCandidates,
              icon: _loadingChecks
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh, size: 18),
              label: Text(_loadingChecks ? '查询中…' : (_checksLoaded ? '刷新核查记录' : '查询核查记录')),
            ),
            const SizedBox(height: 8),
            if (_checksLoaded && _candidates.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('尚未收到核查数据。请确认仪器已完成核查并上传；稍后再刷新一次。',
                    style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900)),
              ),
            ..._candidates.map(_buildCandidateTile),
            if (_selected == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('办结前请先认领一条合格的核查记录',
                    style: TextStyle(fontSize: 12, color: theme.hintColor)),
              ),
          ],

          // ------------------------------------------------ 附表：检修记录工单锁定附录E，其余工单可选
          if (o.isRepairOrder)
            _sectionTitle(_categoryForms['INSTRUMENT']!, required: true)
          else
            ..._categoryChooser(theme),
          if (_category != null) ...<Widget>[
            const SizedBox(height: 4),
            if (!o.isRepairOrder)
              Text(_categoryForms[_category]!,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: theme.colorScheme.primary)),
            if (_category == 'REAGENT')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('更换时间不填，提交办结时自动记为更换时间。',
                    style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
              ),
            if (_category == 'INSTRUMENT')
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('与「填报 → 附录E 检修记录」同一口径：设备与运维人员自动带出，只需填故障与处理情况。',
                    style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
              ),
            const SizedBox(height: 8),
            if (_category == 'INSTRUMENT') ..._repairDeviceRows(),
            ..._fields.map(_buildField),
            if (_category == 'INSTRUMENT') _operatorRow(theme, operatorName),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: FilledButton(
            onPressed: _canSubmit ? _submit : null,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            child: Text(_submitting ? '提交中…' : '提交并办结'),
          ),
        ),
      ),
    );
  }

  /// 附加表单选择区（非检修记录工单）：标题 + 说明 + 三个可选项，选一种填对应附表
  List<Widget> _categoryChooser(ThemeData theme) {
    final TodoOrder o = widget.order;
    return <Widget>[
      _sectionTitle(o.isStdCheckOrder ? '3. 附加表单' : '2. 附加表单', optional: true),
      Text(
        '本次处理如涉及检修、换试剂或换标样，选一项并填写对应记录；不涉及可以留空。'
        '再点一次已选中的项可取消。',
        style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
      ),
      const SizedBox(height: 8),
      ..._categoryLabels.entries.map((MapEntry<String, String> e) {
        final bool on = _category == e.key;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _submitting ? null : () => _toggleCategory(e.key),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: on ? theme.colorScheme.primary : theme.dividerColor,
                  width: on ? 1.6 : 1,
                ),
                color: on ? theme.colorScheme.primary.withValues(alpha: 0.06) : null,
              ),
              child: Row(
                children: <Widget>[
                  Icon(on ? Icons.check_box : Icons.check_box_outline_blank,
                      size: 19, color: on ? theme.colorScheme.primary : theme.hintColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(e.value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                        const SizedBox(height: 2),
                        Text('填写 ${_categoryForms[e.key]}',
                            style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    ];
  }

  /// 附录E 只读带出的两项：设备名称（工单设备对上台账后显示台账全名）、设备型号。
  /// TextFormField 的 initialValue 只在首次构建生效，所以 key 里带上设备 id，加载完成后重建。
  List<Widget> _repairDeviceRows() {
    final RepairDevice? d = _repairDevice;
    final String device = widget.order.deviceName ?? '';
    final String stage = d?.instrumentId.toString() ?? (_loadingDevice ? 'loading' : 'none');
    final bool inLedger = d != null;
    // 只读框自带一行 helper 文字，上下各留 12，别和区块说明、下面的时间框标签贴在一起
    return <Widget>[
      const SizedBox(height: 6),
      TextFormField(
        key: ValueKey<String>('repair-name-$stage'),
        initialValue: d?.name ?? device,
        enabled: false,
        decoration: InputDecoration(
          labelText: '设备名称',
          border: const OutlineInputBorder(),
          isDense: true,
          helperText: _loadingDevice && !inLedger ? '正在查询设备台账…' : '取自工单设备，不可改',
        ),
      ),
      const SizedBox(height: 12),
      TextFormField(
        key: ValueKey<String>('repair-model-$stage'),
        initialValue: d?.model ?? '',
        enabled: false,
        decoration: InputDecoration(
          labelText: '设备型号',
          border: const OutlineInputBorder(),
          isDense: true,
          helperText: inLedger
              ? '取自设备台账，随设备自动带出'
              : (_loadingDevice ? '' : '该设备未登记在分析仪台账，型号留空'),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  /// 附录E 的运维人员：当前登录账号，只读（与「填报 → 附录E」一致）
  Widget _operatorRow(ThemeData theme, String operatorName) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(4),
        color: theme.disabledColor.withValues(alpha: 0.04),
      ),
      child: Row(
        children: <Widget>[
          Text('运维人员', style: TextStyle(fontSize: 13, color: theme.hintColor)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(operatorName.isEmpty ? '未知' : operatorName, style: const TextStyle(fontSize: 14)),
          ),
          Text('APP 账号', style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
        ],
      ),
    );
  }

  /// 附录E 的设备台账：按工单设备名到本站分析仪里对一台（短名 / 全名任一相等）。
  /// 只在选到「仪器故障」时才查；查不到或接口失败就只显示工单设备名，不阻断填表。
  Future<void> _ensureRepairDevice() async {
    if (_repairDevice != null || _loadingDevice) return;
    final int? stationId = widget.order.stationId;
    final String? device = widget.order.deviceName;
    if (stationId == null || device == null || device.isEmpty) return;

    setState(() => _loadingDevice = true);
    try {
      final List<RepairDevice> list = await ref.read(repairRepositoryProvider).options(stationId);
      if (!mounted) return;
      for (final RepairDevice d in list) {
        if (d.shortName == device || d.name == device) {
          setState(() {
            _repairDevice = d;
            _loadingDevice = false;
          });
          return;
        }
      }
    } catch (_) {
      // 台账查不到不影响提交：服务端按同样的规则落设备三列，取不到只留工单设备名
    }
    if (mounted) setState(() => _loadingDevice = false);
  }

  String get _timelineSummary {
    if (_loadingTimeline) return '加载中…';
    final EpisodeTimeline? t = _timeline;
    if (t == null || t.isEmpty) return '暂无数据';
    return '核查 ${t.checks.length} 条 · 校准 ${t.calibrations.length} 次';
  }

  Future<void> _loadTimeline() async {
    try {
      final EpisodeTimeline t =
          await ref.read(orderRepositoryProvider).episodeTimeline(widget.order.id);
      if (!mounted) return;
      setState(() {
        _timeline = t;
        _loadingTimeline = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingTimeline = false);
    }
  }

  Widget _buildTimeline(ThemeData theme) {
    if (_loadingTimeline) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Center(
          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    final EpisodeTimeline? t = _timeline;
    if (t == null || t.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Text('该工单暂无关联的核查/校准数据',
            style: TextStyle(fontSize: 12.5, color: theme.hintColor)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (t.checks.isNotEmpty) ...<Widget>[
          _timelineLabel('产生工单的标液核查', t.factorName ?? ''),
          ...t.checks.map((CheckPoint c) => _checkBlock(c, theme)),
        ],
        if (t.calibrations.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          _timelineLabel('校准过程值', '3020 校准'),
          ...t.calibrations.map((CalibrationPoint c) => _calBlock(c, theme)),
        ],
      ],
    );
  }

  Widget _timelineLabel(String title, String hint) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Row(
        children: <Widget>[
          Container(width: 3, height: 12, color: Colors.blueGrey.withValues(alpha: 0.6)),
          const SizedBox(width: 6),
          Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          if (hint.isNotEmpty) ...<Widget>[
            const SizedBox(width: 6),
            Text(hint, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
          ],
        ],
      ),
    );
  }

  Widget _checkBlock(CheckPoint c, ThemeData theme) {
    final Color color = c.isPass ? Colors.green.shade700 : Colors.red.shade700;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(c.time ?? '-',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (c.roundNo != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text('第${c.roundNo}轮',
                      style: TextStyle(fontSize: 11, color: theme.hintColor)),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(c.verdictLabel,
                    style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: <Widget>[
              Text('标样 ${_num(c.stdConc)}', style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              Text('测值 ${_num(c.measuredValue)}', style: const TextStyle(fontSize: 12)),
              const Spacer(),
              Text('相对误差 ${c.relErrorText}',
                  style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _calBlock(CalibrationPoint c, ThemeData theme) {
    Widget line(String label, String? conc, String? signal) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, top: 2),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 84,
              child: Text(label, style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
            ),
            Expanded(
              child: Text('浓度 ${conc ?? '—'} · 过程值 ${signal ?? '—'}',
                  style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(c.time ?? '-', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
          line('标液1（低点）', c.zeroConc, c.zeroSignal),
          line('标液2（高点）', c.spanConc, c.spanSignal),
          if (c.slope != null || c.correlation != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 3),
              child: Text(
                '斜率 ${c.slope ?? '—'} · R ${c.correlation ?? '—'}',
                style: TextStyle(fontSize: 11, color: theme.hintColor),
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ 报警数据（附录D）

  Future<void> _loadAlarmData() async {
    setState(() => _loadingAlarmData = true);
    try {
      final AlarmCheckData d =
          await ref.read(orderRepositoryProvider).alarmData(widget.order.id);
      if (!mounted) return;
      setState(() {
        _alarmData = d;
        _loadingAlarmData = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingAlarmData = false);
    }
  }

  /// 附录D 报警数据块：本次报警的标液核查轮次 + 首轮不合格后的 3020 校准（只读）
  Widget _buildAlarmData(ThemeData theme) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: _buildAlarmDataBody(theme),
    );
  }

  Widget _buildAlarmDataBody(ThemeData theme) {
    if (_loadingAlarmData) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    final AlarmCheckData? d = _alarmData;
    if (d == null || d.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text('暂无关联的核查报警数据',
            style: TextStyle(fontSize: 12.5, color: theme.hintColor)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _timelineLabel('标液核查', d.factorName ?? ''),
        ...d.checks.map((AlarmCheckRow c) => _alarmCheckBlock(c, theme)),
        const SizedBox(height: 6),
        _timelineLabel('校准数据', '首次不合格后 3020 校准'),
        if (d.calibration == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('暂无校准数据', style: TextStyle(fontSize: 12, color: theme.hintColor)),
          )
        else
          _alarmCalBlock(d.calibration!, theme),
      ],
    );
  }

  Widget _alarmCheckBlock(AlarmCheckRow c, ThemeData theme) {
    final Color color = c.isPass ? Colors.green.shade700 : Colors.red.shade700;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(_toMinute(c.checkTime),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              if (c.roundNo != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Text('第${c.roundNo}轮',
                      style: TextStyle(fontSize: 11, color: theme.hintColor)),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(c.verdictLabel,
                    style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: <Widget>[
              Text('标样 ${_num(c.stdConc)}', style: const TextStyle(fontSize: 12)),
              const SizedBox(width: 10),
              Text('测值 ${_num(c.measuredValue)}', style: const TextStyle(fontSize: 12)),
              const Spacer(),
              Text('相对误差 ${c.errorText}',
                  style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }

  /// 校准数据：低点=标液1、高点=标液2（同一条 3020 记录，校准时间一致）
  Widget _alarmCalBlock(AlarmCalibration c, ThemeData theme) {
    Widget line(String label, String value) {
      return Padding(
        padding: const EdgeInsets.only(left: 4, top: 3),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 84,
              child: Text(label, style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
            ),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 12))),
          ],
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          line('标液1（低点）', '校准时间 ${_toMinute(c.calTime)} · 吸光度 ${_num(c.lowAbsorbance)} · 浓度 ${_num(c.lowConc)}'),
          line('标液2（高点）', '校准时间 ${_toMinute(c.calTime)} · 吸光度 ${_num(c.highAbsorbance)} · 浓度 ${_num(c.highConc)}'),
        ],
      ),
    );
  }

  /// 时间显示到分钟（后端给的是 yyyy-MM-dd HH:mm:ss）
  static String _toMinute(String? t) {
    if (t == null || t.isEmpty) return '-';
    return t.length >= 16 ? t.substring(0, 16) : t;
  }

  bool get _canSubmit {
    if (_submitting) return false;
    // 只有附录D 标样核查工单必须认领合格核查记录；其它报警工单填完现场情况就能办结
    if (widget.order.isStdCheckOrder && _selected == null) return false;
    // 检修记录工单：附录E 的两个必填文本（故障现象及原因 ≥5 字、处理过程及结果）填好即可点；
    // 时间没选的话点了会提示具体缺哪一项
    if (widget.order.isRepairOrder) {
      return _instrumentFields
          .where((_FieldDef d) => d.kind != _FieldKind.dateTime)
          .every(_textValid);
    }
    if (_processCtrl.text.trim().isEmpty) return false;
    return true;
  }

  /// 当前展示的就是检修记录工单的附录E 表单：底部按钮随它的文本框刷新
  bool get _repairFormActive => widget.order.isRepairOrder && _category == 'INSTRUMENT';

  /// 文本类字段已填且满足最短字数
  bool _textValid(_FieldDef def) {
    final String v = (_textCtrls[def.key]?.text ?? '').trim();
    return v.isNotEmpty && v.length >= def.minLength;
  }

  Widget _sectionTitle(String text, {bool required = false, bool optional = false}) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(
        children: <Widget>[
          Text(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
          if (required)
            const Padding(
              padding: EdgeInsets.only(left: 3),
              child: Text('*', style: TextStyle(color: Colors.redAccent, fontSize: 14)),
            ),
          if (optional)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text('选填', style: TextStyle(fontSize: 10.5, color: Colors.black54)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildField(_FieldDef def) {
    if (def.kind == _FieldKind.dateTime) {
      final DateTime? v = _dates[def.key];
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          onTap: _submitting ? null : () => _pickDateTime(def),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: def.required ? '${def.label} *' : def.label,
              border: const OutlineInputBorder(),
              suffixIcon: const Icon(Icons.event, size: 18),
            ),
            child: Text(
              v == null ? '点击选择' : _fmt(v),
              style: TextStyle(
                fontSize: 14,
                color: v == null ? Theme.of(context).hintColor : null,
              ),
            ),
          ),
        ),
      );
    }

    final TextEditingController c = _textCtrls.putIfAbsent(def.key, TextEditingController.new);
    final String text = c.text.trim();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        enabled: !_submitting,
        maxLines: def.kind == _FieldKind.multiline ? 3 : 1,
        minLines: 1,
        keyboardType: def.kind == _FieldKind.number
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        inputFormatters: def.kind == _FieldKind.number
            ? <TextInputFormatter>[FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
            : null,
        // 有字数下限的（输入框下方提示），或检修记录工单的附录E（底部按钮随文本刷新），边输入边重建
        onChanged: (def.minLength > 0 || _repairFormActive) ? (_) => setState(() {}) : null,
        decoration: InputDecoration(
          labelText: def.required ? '${def.label} *' : def.label,
          hintText: def.hint,
          border: const OutlineInputBorder(),
          errorMaxLines: 1,
          errorText: text.isNotEmpty && text.length < def.minLength ? '至少 ${def.minLength} 个字' : null,
        ),
      ),
    );
  }

  Widget _buildCandidateTile(CandidateCheck c) {
    final ThemeData theme = Theme.of(context);
    final bool on = c.id == _selectedCheckId;
    final Color fg = c.selectable ? theme.colorScheme.onSurface : theme.hintColor;
    final bool canTap = c.selectable && !_submitting;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: canTap ? () => setState(() => _selectedCheckId = on ? null : c.id) : null,
        child: Container(
          padding: const EdgeInsets.fromLTRB(2, 8, 12, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: on
                  ? theme.colorScheme.primary
                  : (c.selectable ? theme.dividerColor : theme.dividerColor.withValues(alpha: 0.5)),
              width: on ? 1.6 : 1,
            ),
            color: c.selectable
                ? (on ? theme.colorScheme.primary.withValues(alpha: 0.06) : null)
                : theme.disabledColor.withValues(alpha: 0.04),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              // 单选控件固定在最左、垂直居中
              SizedBox(
                width: 42,
                child: Checkbox(
                  value: on,
                  activeColor: theme.colorScheme.primary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  onChanged: canTap
                      ? (bool? v) => setState(() => _selectedCheckId = (v == true) ? c.id : null)
                      : null,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(c.checkTime ?? '-',
                              style: TextStyle(
                                  fontSize: 13, color: fg, fontWeight: FontWeight.w600)),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: (c.isPass ? Colors.green : Colors.red).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            c.verdictLabel,
                            style: TextStyle(
                              fontSize: 11,
                              color: c.isPass ? Colors.green.shade800 : Colors.red.shade700,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '标样 ${_num(c.stdConc)} · 测值 ${_num(c.measuredValue)} · 相对误差 ${c.errorText}',
                      style: TextStyle(fontSize: 12, color: fg),
                    ),
                    if (c.calDoneTime != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('已自动校准 ${c.calDoneTime}',
                            style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
                      ),
                    if (c.claimed)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text('已被工单 ${c.claimedOrderNo ?? c.claimedOrderId} 认领',
                            style: TextStyle(fontSize: 11.5, color: Colors.orange.shade800)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ 交互

  void _toggleCategory(String key) {
    // 检修记录工单的表单就是附录E，不可改选或取消
    if (widget.order.isRepairOrder) return;
    setState(() {
      // 再点一次取消（附加表单是选填）
      _category = _category == key ? null : key;
    });
    if (_category == 'REAGENT') {
      // 试剂表单的「仪器名称」默认取工单的设备名称，运维不必手打
      _fillInstrumentName();
    }
    if (_category == 'INSTRUMENT') {
      _ensureRepairDevice();
    }
  }

  /// 试剂表单的仪器名称默认取工单设备名（已填过就不覆盖）
  void _fillInstrumentName() {
    final TextEditingController c =
        _textCtrls.putIfAbsent('instrument_name', TextEditingController.new);
    if (c.text.trim().isEmpty) {
      c.text = widget.order.deviceName ?? '';
    }
  }

  Future<void> _pickDateTime(_FieldDef def) async {
    final DateTime now = DateTime.now();
    DateTime initial = _dates[def.key] ?? now;
    DateTime firstDate = DateTime(now.year - 2);
    DateTime lastDate = DateTime(now.year + 3);
    // 附录E 的两个时间与「填报 → 附录E」同一规则：开始不晚于今天，结束不早于开始
    if (_category == 'INSTRUMENT') {
      final DateTime today = DateTime(now.year, now.month, now.day);
      if (def.key == 'fault_time') {
        lastDate = today;
      } else if (def.key == 'resume_time') {
        final DateTime? start = _dates['fault_time'];
        if (start != null) {
          final DateTime startDay = DateTime(start.year, start.month, start.day);
          if (startDay.isAfter(firstDate)) firstDate = startDay;
        }
        lastDate = now.add(const Duration(days: 1));
      }
    }
    // showDatePicker 要求 firstDate ≤ initialDate ≤ lastDate
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(lastDate)) initial = lastDate;
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: def.label,
    );
    if (date == null || !mounted) return;

    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: def.label,
    );
    final DateTime merged = DateTime(
      date.year,
      date.month,
      date.day,
      time?.hour ?? initial.hour,
      time?.minute ?? initial.minute,
    );
    setState(() => _dates[def.key] = merged);
  }

  Future<void> _loadCandidates() async {
    setState(() => _loadingChecks = true);
    try {
      final List<CandidateCheck> list =
          await ref.read(orderRepositoryProvider).candidateChecks(widget.order.id);
      if (!mounted) return;
      setState(() {
        _candidates = list;
        _checksLoaded = true;
        _loadingChecks = false;
        if (_selectedCheckId != null &&
            !list.any((CandidateCheck c) => c.id == _selectedCheckId && c.selectable)) {
          _selectedCheckId = null;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingChecks = false;
        _checksLoaded = true;
      });
      _toast('查询失败：$e');
    }
  }

  Future<void> _submit() async {
    final bool needCheck = widget.order.isStdCheckOrder;
    final CandidateCheck? check = _selected;
    if (needCheck && check == null) return;

    // 检修记录工单没有「现场情况」框，附录E 的「处理过程及结果」会写进工单
    if (!widget.order.isRepairOrder && _processCtrl.text.trim().isEmpty) {
      _toast('请填写现场情况及运维工作内容');
      return;
    }

    // 只有选了附加表单类型才校验其必填项
    final String? category = _category;
    if (category != null) {
      for (final _FieldDef def in _fields) {
        if (!def.required) continue;
        if (def.kind == _FieldKind.dateTime) {
          if (_dates[def.key] == null) {
            _toast('请选择「${def.label}」');
            return;
          }
        } else {
          final String v = (_textCtrls[def.key]?.text ?? '').trim();
          if (v.isEmpty) {
            _toast('请填写「${def.label}」');
            return;
          }
          if (v.length < def.minLength) {
            _toast('「${def.label}」至少 ${def.minLength} 个字');
            return;
          }
        }
      }
      // 附录E：结束时间不能早于开始时间（与「填报 → 附录E」同一规则）
      if (category == 'INSTRUMENT' && _dates['resume_time']!.isBefore(_dates['fault_time']!)) {
        _toast('结束时间不能早于开始时间');
        return;
      }
    }

    Map<String, Object?>? form;
    if (category != null) {
      form = <String, Object?>{};
      for (final _FieldDef def in _fields) {
        if (def.kind == _FieldKind.dateTime) {
          final DateTime? v = _dates[def.key];
          if (v != null) form[def.key] = _fmt(v);
        } else {
          final String v = (_textCtrls[def.key]?.text ?? '').trim();
          if (v.isNotEmpty) form[def.key] = def.kind == _FieldKind.number ? num.tryParse(v) ?? v : v;
        }
      }
    }

    setState(() => _submitting = true);
    try {
      final Map<String, dynamic> data = await ref.read(orderRepositoryProvider).finish(
            widget.order.id,
            checkId: needCheck ? check!.id : null,
            faultCategory: category,
            // 检修记录工单：工单的「现场情况及运维工作内容」就是附录E 的处理过程及结果
            handleProcess: widget.order.isRepairOrder
                ? (_textCtrls['process_result']?.text ?? '').trim()
                : _processCtrl.text.trim(),
            form: form,
          );
      ref.invalidate(todoOrdersProvider);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      final Object? table = data['form_table'];
      _toast(table == null ? '已办结' : '已办结：$table #${data['form_id'] ?? ''}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _toast('办结失败：$e');
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  static String _fmt(DateTime v) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${v.year}-${two(v.month)}-${two(v.day)} ${two(v.hour)}:${two(v.minute)}:00';
  }

  static String _num(double? v) {
    if (v == null) return '—';
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
  }
}

// ---------------------------------------------------------------------- 字段定义

enum _FieldKind { text, multiline, number, dateTime }

class _FieldDef {
  const _FieldDef(this.key, this.label, this.kind,
      {this.required = false, this.hint, this.minLength = 0});

  final String key;
  final String label;
  final _FieldKind kind;
  final bool required;
  final String? hint;

  /// 文本类字段的最少字数，0 表示不限
  final int minLength;
}
