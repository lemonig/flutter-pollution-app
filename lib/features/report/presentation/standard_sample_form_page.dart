import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/providers/auth_state.dart';
import '../data/repair_repository.dart' show RepairStation, RepairDevice;
import '../data/standard_sample_repository.dart';
import 'checkin_widgets.dart';

/// 附录G 标准样品更换（App 主动填报，不依赖工单）。
///
/// 表单 8 项：站点、设备名称（下拉，带出规格型号）、规格型号、标准样品名称、
/// 标准样品浓度、配制时间、更换时间（必填，现场手填）、溶液体积 ml。
/// **更换人员不采集**——固定取登录账号（服务端以 token 为准）。
///
/// 与「待办」里的工单区分：这里的记录 `order_id` 为空、`source = 'APP'`，
/// 工单办结产生的是 `order_id = 工单 id`、`source = 'ORDER'`。
///
/// 站点与位置不由本页决定：「填报」入口先选站点、到站打卡（与「待办 → 确认接单」一个样），
/// 通过才进本页；站点随之锁定，打卡位置随提交上送留档。
class StandardSampleFormPage extends ConsumerStatefulWidget {
  const StandardSampleFormPage({super.key, required this.station, required this.checkin});

  /// 到站打卡时选定的站点，进来后不再换站
  final RepairStation station;

  /// 进本页前的到站打卡位置，提交时随记录上送留档
  final AmapFix checkin;

  @override
  ConsumerState<StandardSampleFormPage> createState() => _StandardSampleFormPageState();
}

class _StandardSampleFormPageState extends ConsumerState<StandardSampleFormPage> {
  final TextEditingController _specCtrl = TextEditingController();
  final TextEditingController _itemCtrl = TextEditingController();
  final TextEditingController _concCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController();

  List<RepairDevice> _instruments = const <RepairDevice>[];
  RepairDevice? _instrument;
  DateTime? _prepTime;
  DateTime? _changeTime;

  bool _loadingInstruments = true;
  bool _submitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadInstruments();
  }

  @override
  void dispose() {
    _specCtrl.dispose();
    _itemCtrl.dispose();
    _concCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  String get _operatorName {
    final AuthState state = ref.read(authProvider);
    final String name = state.user?.name ?? '';
    return name.isEmpty ? '未知' : name;
  }

  Future<void> _loadInstruments() async {
    setState(() {
      _loadingInstruments = true;
      _instruments = const <RepairDevice>[];
      _instrument = null;
      _specCtrl.clear();
    });
    try {
      final List<RepairDevice> list =
          await ref.read(standardSampleRepositoryProvider).instruments(widget.station.id);
      if (!mounted) return;
      setState(() {
        _instruments = list;
        _loadingInstruments = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingInstruments = false;
        _loadError = e.toString();
      });
    }
  }

  void _pickInstrument(RepairDevice? device) {
    setState(() {
      _instrument = device;
      // 规格型号随设备带出，仍允许手改（台账型号与现场铭牌偶有不一致）
      _specCtrl.text = device?.model ?? '';
    });
  }

  Future<void> _pickDateTime({required bool isPrep}) async {
    final DateTime base = isPrep ? (_prepTime ?? _changeTime ?? DateTime.now()) : (_changeTime ?? DateTime.now());
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: isPrep ? '选择配制日期' : '选择更换日期',
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
      helpText: '选择时间',
    );
    if (time == null || !mounted) return;
    final DateTime picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (isPrep) {
        _prepTime = picked;
      } else {
        _changeTime = picked;
      }
    });
  }

  bool get _canSubmit {
    if (_submitting || _instrument == null || _changeTime == null) {
      return false;
    }
    return _itemCtrl.text.trim().isNotEmpty;
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final String concText = _concCtrl.text.trim();
    final String qtyText = _qtyCtrl.text.trim();
    try {
      final Map<String, dynamic> result =
          await ref.read(standardSampleRepositoryProvider).submit(
                stationId: widget.station.id,
                instrumentName: _instrument?.name,
                specModel: _specCtrl.text.trim(),
                itemName: _itemCtrl.text.trim(),
                conc: concText.isEmpty ? null : num.tryParse(concText),
                prepTime: _prepTime == null ? null : _fmtTime(_prepTime!),
                changeTime: _fmtTime(_changeTime!),
                qty: qtyText.isEmpty ? null : num.tryParse(qtyText),
                // 进本页前的到站打卡位置：服务端按接单同一套规则校验后随记录落库
                location: widget.checkin,
              );
      if (!mounted) return;
      final Object? changeTime = result['changeTime'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录：${_itemCtrl.text.trim()}（${changeTime ?? _fmtTime(_changeTime!)}）')),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red.shade600),
      );
    }
  }

  static String _fmtTime(DateTime t) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${p(t.month)}-${p(t.day)} ${p(t.hour)}:${p(t.minute)}:${p(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('附录G 标准样品更换')),
      body: _buildBody(theme),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: FilledButton(
            onPressed: _canSubmit ? _submit : null,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            child: Text(_submitting ? '提交中…' : '提交'),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loadingInstruments) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null && _instruments.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text('加载失败：$_loadError', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _loadInstruments, child: const Text('重试')),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: <Widget>[
        // ------------------------------------------------ 站点（到站打卡已定，不可改）
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: LockedStationTile(station: widget.station),
        ),

        // ------------------------------------------------ 设备名称
        DropdownButtonFormField<RepairDevice>(
          initialValue: _instrument,
          decoration: InputDecoration(
            labelText: '设备名称 *',
            border: const OutlineInputBorder(),
            isDense: true,
            hintText: _loadingInstruments ? '加载中…' : '请选择',
          ),
          items: _instruments
              .map((RepairDevice d) => DropdownMenuItem<RepairDevice>(
                    value: d,
                    child: Text(d.name),
                  ))
              .toList(),
          onChanged: _submitting ? null : _pickInstrument,
        ),
        if (_instruments.isEmpty && !_loadingInstruments)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '该站点未配置可选设备，请联系管理员',
              style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900),
            ),
          ),
        const SizedBox(height: 12),

        // ------------------------------------------------ 规格型号
        TextField(
          controller: _specCtrl,
          enabled: !_submitting,
          maxLength: 64,
          decoration: const InputDecoration(
            labelText: '规格型号',
            border: OutlineInputBorder(),
            isDense: true,
            hintText: '选设备后自动带出，可修改',
          ),
        ),

        // ------------------------------------------------ 标准样品名称
        TextField(
          controller: _itemCtrl,
          enabled: !_submitting,
          maxLength: 128,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '标准样品名称 *',
            border: OutlineInputBorder(),
            isDense: true,
            hintText: '如：氨氮标准样品（GBW（E）083171）',
          ),
        ),

        // ------------------------------------------------ 浓度 + 溶液体积
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _concCtrl,
                enabled: !_submitting,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  labelText: '标准样品浓度',
                  border: OutlineInputBorder(),
                  isDense: true,
                  helperText: '单位 mg/L',
                  hintText: '如 1.000',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _qtyCtrl,
                enabled: !_submitting,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  labelText: '溶液体积（ml）',
                  border: OutlineInputBorder(),
                  isDense: true,
                  hintText: '如 500',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // ------------------------------------------------ 配制时间 / 更换时间
        _timeTile(
          label: '配制时间',
          time: _prepTime,
          onTap: _submitting ? null : () => _pickDateTime(isPrep: true),
        ),
        const SizedBox(height: 10),
        _timeTile(
          label: '更换时间 *',
          time: _changeTime,
          onTap: _submitting ? null : () => _pickDateTime(isPrep: false),
        ),

        // ------------------------------------------------ 提交信息（只读）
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
                  child: Text('更换人员：$_operatorName', style: const TextStyle(fontSize: 13.5))),
              Text('APP 账号', style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CheckinLocationLine(checkin: widget.checkin),
      ],
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
      );

  Widget _timeTile({
    required String label,
    required DateTime? time,
    required VoidCallback? onTap,
  }) {
    final ThemeData theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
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
                time == null ? '$label：请选择' : '$label：${_fmtTime(time)}',
                style: TextStyle(
                  fontSize: 14,
                  color: time == null ? theme.hintColor : null,
                ),
              ),
            ),
            Icon(Icons.schedule, size: 18, color: theme.hintColor),
          ],
        ),
      ),
    );
  }
}
