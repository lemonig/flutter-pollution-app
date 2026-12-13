import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/providers/auth_state.dart';
import '../data/consumable_repository.dart';
import '../data/repair_repository.dart' show RepairStation, RepairDevice;
import 'checkin_widgets.dart';

/// 附录F 试剂更换（App 主动填报，不依赖工单）。
///
/// 表单只有 6 项：仪器名称、规格型号、试剂名称、更换数量、单位、更换原因。
/// **更换时间不采集**——固定取表单提交时间，页面上只做提示。
///
/// 与「待办」里的工单区分：这里的记录 `order_id` 为空、`source = 'APP'`，
/// 工单办结产生的是 `order_id = 工单 id`、`source = 'ORDER'`。
///
/// 站点与位置不由本页决定：「填报」入口先选站点、到站打卡（与「待办 → 确认接单」一个样），
/// 通过才进本页；站点随之锁定，打卡位置随提交上送留档。
class ConsumableFormPage extends ConsumerStatefulWidget {
  const ConsumableFormPage({super.key, required this.station, required this.checkin});

  /// 到站打卡时选定的站点，进来后不再换站
  final RepairStation station;

  /// 进本页前的到站打卡位置，提交时随记录上送留档
  final AmapFix checkin;

  @override
  ConsumerState<ConsumableFormPage> createState() => _ConsumableFormPageState();
}

class _ConsumableFormPageState extends ConsumerState<ConsumableFormPage> {
  final TextEditingController _specCtrl = TextEditingController();
  final TextEditingController _itemCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController();
  final TextEditingController _unitCtrl = TextEditingController();
  final TextEditingController _reasonCtrl = TextEditingController();

  List<RepairDevice> _instruments = const <RepairDevice>[];
  RepairDevice? _instrument;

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
    _qtyCtrl.dispose();
    _unitCtrl.dispose();
    _reasonCtrl.dispose();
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
          await ref.read(consumableRepositoryProvider).instruments(widget.station.id);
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
      // 规格型号随仪器带出，仍允许手改（同一仪器可能换不同规格的试剂）
      _specCtrl.text = device?.model ?? '';
    });
  }

  bool get _canSubmit {
    if (_submitting) return false;
    return _itemCtrl.text.trim().isNotEmpty;
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final String qtyText = _qtyCtrl.text.trim();
    try {
      final Map<String, dynamic> result = await ref.read(consumableRepositoryProvider).submit(
            stationId: widget.station.id,
            instrumentName: _instrument?.name,
            specModel: _specCtrl.text.trim(),
            itemName: _itemCtrl.text.trim(),
            qty: qtyText.isEmpty ? null : num.tryParse(qtyText),
            unit: _unitCtrl.text.trim(),
            reason: _reasonCtrl.text.trim(),
            // 进本页前的到站打卡位置：服务端按接单同一套规则校验后随记录落库
            location: widget.checkin,
          );
      if (!mounted) return;
      final Object? changeTime = result['changeTime'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录：${_itemCtrl.text.trim()}${changeTime == null ? '' : '（$changeTime）'}')),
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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('附录F 试剂更换')),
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

        // ------------------------------------------------ 仪器名称
        DropdownButtonFormField<RepairDevice>(
          initialValue: _instrument,
          decoration: InputDecoration(
            labelText: '仪器名称',
            border: const OutlineInputBorder(),
            isDense: true,
            hintText: _loadingInstruments ? '加载中…' : '请选择（可留空手填）',
          ),
          items: _instruments
              .map((RepairDevice d) => DropdownMenuItem<RepairDevice>(
                    value: d,
                    child: Text(d.name),
                  ))
              .toList(),
          onChanged: _submitting ? null : _pickInstrument,
        ),
        const SizedBox(height: 12),

        // ------------------------------------------------ 规格型号
        TextField(
          controller: _specCtrl,
          enabled: !_submitting,
          decoration: const InputDecoration(
            labelText: '规格型号',
            border: OutlineInputBorder(),
            isDense: true,
            hintText: '选仪器后自动带出，可修改',
          ),
        ),
        const SizedBox(height: 12),

        // ------------------------------------------------ 试剂名称
        TextField(
          controller: _itemCtrl,
          enabled: !_submitting,
          maxLength: 128,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '试剂名称 *',
            border: OutlineInputBorder(),
            isDense: true,
            hintText: '如：氨氮试剂',
          ),
        ),

        // ------------------------------------------------ 数量 + 单位
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _qtyCtrl,
                enabled: !_submitting,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: const InputDecoration(
                  labelText: '更换数量',
                  border: OutlineInputBorder(),
                  isDense: true,
                  hintText: '1',
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 110,
              child: TextField(
                controller: _unitCtrl,
                enabled: !_submitting,
                decoration: const InputDecoration(
                  labelText: '单位',
                  border: OutlineInputBorder(),
                  isDense: true,
                  hintText: '瓶',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // ------------------------------------------------ 更换原因
        TextField(
          controller: _reasonCtrl,
          enabled: !_submitting,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: '更换原因',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
            hintText: '如：试剂过期 / 余量不足',
          ),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(child: Text('更换时间：提交时自动记录', style: TextStyle(fontSize: 13.5))),
                  const SizedBox(width: 8),
                  Text('取提交时间', style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(child: Text('填报人：$_operatorName', style: const TextStyle(fontSize: 13.5))),
                  Text('APP 账号', style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
                ],
              ),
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
}
