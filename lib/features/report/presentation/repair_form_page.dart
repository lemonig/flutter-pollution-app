import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/providers/auth_state.dart';
import '../data/repair_repository.dart';
import 'checkin_widgets.dart';

/// 附录E 检修记录（App 主动填报，不依赖工单）。
///
/// 只需填 6 项：设备名称（选）、设备型号（自动带出）、开始时间、故障现象及原因、
/// 处理过程及结果、结束时间；运维人员取当前登录账号，只读。
/// 口径见 form/13-附录E检修记录-需求规划.md §2、§7.2。
///
/// 站点与位置不由本页决定：「填报」入口先选站点、到站打卡（与「待办 → 确认接单」一个样），
/// 通过才进本页；站点随之锁定，打卡位置随提交上送留档。
class RepairFormPage extends ConsumerStatefulWidget {
  const RepairFormPage({super.key, required this.station, required this.checkin});

  /// 到站打卡时选定的站点，进来后不再换站
  final RepairStation station;

  /// 进本页前的到站打卡位置，提交时随记录上送留档
  final AmapFix checkin;

  @override
  ConsumerState<RepairFormPage> createState() => _RepairFormPageState();
}

class _RepairFormPageState extends ConsumerState<RepairFormPage> {
  final TextEditingController _faultCtrl = TextEditingController();
  final TextEditingController _processCtrl = TextEditingController();

  List<RepairDevice> _devices = const <RepairDevice>[];
  RepairDevice? _device;

  DateTime _faultTime = DateTime.now();
  DateTime? _resumeTime;

  bool _loadingDevices = true;
  bool _submitting = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadDevices();
  }

  @override
  void dispose() {
    _faultCtrl.dispose();
    _processCtrl.dispose();
    super.dispose();
  }

  String get _operatorName {
    final AuthState state = ref.read(authProvider);
    final String name = state.user?.name ?? '';
    return name.isEmpty ? '未知' : name;
  }

  Future<void> _loadDevices() async {
    setState(() {
      _loadingDevices = true;
      _devices = const <RepairDevice>[];
      _device = null;
    });
    try {
      final List<RepairDevice> list =
          await ref.read(repairRepositoryProvider).options(widget.station.id);
      if (!mounted) return;
      setState(() {
        _devices = list;
        _loadingDevices = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingDevices = false;
        _loadError = e.toString();
      });
    }
  }

  bool get _canSubmit {
    if (_submitting || _device == null || _resumeTime == null) {
      return false;
    }
    if (_faultCtrl.text.trim().length < 5) return false;
    if (_processCtrl.text.trim().isEmpty) return false;
    return !_resumeTime!.isBefore(_faultTime);
  }

  Future<void> _pickDateTime({required bool isFault}) async {
    final DateTime base = isFault ? _faultTime : (_resumeTime ?? _faultTime);
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: base,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: isFault ? '选择开始时间' : '选择结束时间',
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
      if (isFault) {
        _faultTime = picked;
      } else {
        _resumeTime = picked;
      }
    });
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final Map<String, dynamic> result = await ref.read(repairRepositoryProvider).submit(
            stationId: widget.station.id,
            instrumentId: _device!.instrumentId,
            faultTime: _faultTime,
            faultCause: _faultCtrl.text.trim(),
            processResult: _processCtrl.text.trim(),
            resumeTime: _resumeTime!,
            // 进本页前的到站打卡位置：服务端按接单同一套规则校验后随记录落库（location_source = gps）
            location: widget.checkin.toLocationPayload(),
          );
      if (!mounted) return;
      final Object? minutes = result['durationMinutes'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已提交${minutes == null ? '' : '，停机 $minutes 分钟'}')),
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
      appBar: AppBar(title: const Text('附录E 检修记录')),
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
    if (_loadingDevices) {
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
              OutlinedButton(onPressed: _loadDevices, child: const Text('重试')),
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

        // ------------------------------------------------ 设备名称 + 型号
        DropdownButtonFormField<RepairDevice>(
          initialValue: _device,
          decoration: InputDecoration(
            labelText: '设备名称',
            border: const OutlineInputBorder(),
            isDense: true,
            hintText: _loadingDevices ? '加载中…' : '请选择',
          ),
          items: _devices
              .map((RepairDevice d) => DropdownMenuItem<RepairDevice>(
                    value: d,
                    child: Text(d.shortName),
                  ))
              .toList(),
          onChanged: _submitting
              ? null
              : (RepairDevice? d) => setState(() => _device = d),
          validator: (RepairDevice? v) => v == null ? '请选择设备' : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: _device?.model ?? '',
          key: ValueKey<String>('model-${_device?.instrumentId ?? 0}'),
          enabled: false,
          decoration: const InputDecoration(
            labelText: '设备型号',
            border: OutlineInputBorder(),
            isDense: true,
            helperText: '取自设备台账，随设备自动带出',
          ),
        ),

        // ------------------------------------------------ 故障情况
        _sectionTitle('故障情况'),
        _timeTile(
          label: '开始时间',
          time: _faultTime,
          onTap: _submitting ? null : () => _pickDateTime(isFault: true),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _faultCtrl,
          enabled: !_submitting,
          maxLines: 3,
          maxLength: 1000,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '故障现象及原因',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
            hintText: '如：进样泵不吸液，柱塞密封圈老化',
          ),
        ),

        // ------------------------------------------------ 处理情况
        _sectionTitle('处理情况'),
        TextField(
          controller: _processCtrl,
          enabled: !_submitting,
          maxLines: 3,
          maxLength: 1000,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: '处理过程及结果',
            alignLabelWithHint: true,
            border: OutlineInputBorder(),
            hintText: '如：更换柱塞密封圈，清洗进样管路，连续 3 次核查合格',
          ),
        ),
        const SizedBox(height: 10),
        _timeTile(
          label: '结束时间',
          time: _resumeTime,
          onTap: _submitting ? null : () => _pickDateTime(isFault: false),
        ),

        // ------------------------------------------------ 运维人员
        _sectionTitle('运维人员'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(4),
            color: theme.disabledColor.withValues(alpha: 0.04),
          ),
          child: Row(
            children: <Widget>[
              Expanded(child: Text(_operatorName, style: const TextStyle(fontSize: 14))),
              Text('APP 账号', style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
            ],
          ),
        ),

        const SizedBox(height: 14),
        CheckinLocationLine(checkin: widget.checkin),
        if (_devices.isEmpty && !_loadingDevices)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '该站点未配置可检修的分析仪，请联系管理员',
              style: TextStyle(fontSize: 12.5, color: Colors.orange.shade900),
            ),
          ),
      ],
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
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

  static String _fmtTime(DateTime t) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${t.year}-${p(t.month)}-${p(t.day)} ${p(t.hour)}:${p(t.minute)}';
  }
}
