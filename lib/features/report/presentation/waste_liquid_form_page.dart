import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/providers/auth_state.dart';
import '../data/repair_repository.dart' show RepairStation;
import '../data/waste_liquid_repository.dart';
import 'checkin_widgets.dart';

/// 废液收集、存储、转移清单（App 主动填报，非 HJ355 附录）。
///
/// 表单 5 组项：站点、时间（年月日）、类型（多选：氨氮/总磷/总氮/化学需氧量）、
/// 现存数量（L/桶）、出站房数量（L/桶），全部运维手填。
/// **提交人不采集**——固定取登录账号（服务端以 token 为准）。
///
/// 站点与位置不由本页决定：「填报」入口先选站点、到站打卡（与「待办 → 确认接单」一个样），
/// 通过才进本页；站点随之锁定，打卡位置随提交上送留档。
class WasteLiquidFormPage extends ConsumerStatefulWidget {
  const WasteLiquidFormPage({super.key, required this.station, required this.checkin});

  /// 到站打卡时选定的站点，进来后不再换站
  final RepairStation station;

  /// 进本页前的到站打卡位置，提交时随记录上送留档
  final AmapFix checkin;

  @override
  ConsumerState<WasteLiquidFormPage> createState() => _WasteLiquidFormPageState();
}

/// 固定四类废液类型（多选）
const List<String> _kWasteTypes = <String>['氨氮', '总磷', '总氮', '化学需氧量'];

class _WasteLiquidFormPageState extends ConsumerState<WasteLiquidFormPage> {
  final TextEditingController _curLCtrl = TextEditingController();
  final TextEditingController _curBarrelCtrl = TextEditingController();
  final TextEditingController _outLCtrl = TextEditingController();
  final TextEditingController _outBarrelCtrl = TextEditingController();

  DateTime? _recordDate;
  final Set<String> _types = <String>{};

  bool _submitting = false;

  @override
  void dispose() {
    _curLCtrl.dispose();
    _curBarrelCtrl.dispose();
    _outLCtrl.dispose();
    _outBarrelCtrl.dispose();
    super.dispose();
  }

  String get _operatorName {
    final AuthState state = ref.read(authProvider);
    final String name = state.user?.name ?? '';
    return name.isEmpty ? '未知' : name;
  }

  Future<void> _pickDate() async {
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _recordDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      helpText: '选择时间',
    );
    if (date == null || !mounted) return;
    setState(() => _recordDate = date);
  }

  bool get _canSubmit {
    if (_submitting || _recordDate == null || _types.isEmpty) {
      return false;
    }
    // 现存 / 出站房 两组数量各自至少填一项
    final bool hasCurrent =
        _curLCtrl.text.trim().isNotEmpty || _curBarrelCtrl.text.trim().isNotEmpty;
    final bool hasOut =
        _outLCtrl.text.trim().isNotEmpty || _outBarrelCtrl.text.trim().isNotEmpty;
    return hasCurrent && hasOut;
  }

  num? _parseQty(String raw) {
    final String v = raw.trim();
    return v.isEmpty ? null : num.tryParse(v);
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    try {
      final Map<String, dynamic> result =
          await ref.read(wasteLiquidRepositoryProvider).submit(
                stationId: widget.station.id,
                recordDate: _fmtDate(_recordDate!),
                wasteTypes: _types.toList(),
                currentQtyL: _parseQty(_curLCtrl.text),
                currentQtyBarrel: _parseQty(_curBarrelCtrl.text),
                outQtyL: _parseQty(_outLCtrl.text),
                outQtyBarrel: _parseQty(_outBarrelCtrl.text),
                // 进本页前的到站打卡位置：服务端按接单同一套规则校验后随记录落库
                location: widget.checkin,
              );
      if (!mounted) return;
      final Object? date = result['recordDate'];
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已记录：${_types.join('、')}（${date ?? _fmtDate(_recordDate!)}）')),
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

  static String _fmtDate(DateTime d) {
    String p(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${p(d.month)}-${p(d.day)}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('废液收集、存储、转移清单')),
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: <Widget>[
        // ------------------------------------------------ 站点（到站打卡已定，不可改）
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: LockedStationTile(station: widget.station),
        ),

        // ------------------------------------------------ 时间（年月日）
        _dateTile(theme),

        // ------------------------------------------------ 类型（多选）
        _sectionTitle('类型（多选）'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: _kWasteTypes
              .map((String t) => FilterChip(
                    label: Text(t),
                    selected: _types.contains(t),
                    labelStyle: theme.textTheme.labelMedium!.copyWith(
                      color: _types.contains(t)
                          ? theme.colorScheme.primary
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight:
                          _types.contains(t) ? FontWeight.w600 : FontWeight.w400,
                    ),
                    visualDensity: VisualDensity.compact,
                    onSelected: _submitting
                        ? null
                        : (bool selected) => setState(() {
                              if (selected) {
                                _types.add(t);
                              } else {
                                _types.remove(t);
                              }
                            }),
                  ))
              .toList(),
        ),

        // ------------------------------------------------ 现存数量
        _sectionTitle('现存数量'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _qtyField(_curLCtrl, '数量（L）', '如 120'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _qtyField(_curBarrelCtrl, '数量（桶）', '如 2'),
            ),
          ],
        ),

        // ------------------------------------------------ 出站房数量
        _sectionTitle('出站房数量'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _qtyField(_outLCtrl, '数量（L）', '如 80'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _qtyField(_outBarrelCtrl, '数量（桶）', '如 1'),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '现存与出站房数量各需至少填一项（L 或 桶）',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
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
          child: Row(
            children: <Widget>[
              Expanded(
                  child: Text('提交人：$_operatorName', style: const TextStyle(fontSize: 13.5))),
              Text('APP 账号', style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        CheckinLocationLine(checkin: widget.checkin),
      ],
    );
  }

  Widget _qtyField(TextEditingController ctrl, String label, String hint) {
    return TextField(
      controller: ctrl,
      enabled: !_submitting,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
      ],
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
        hintText: hint,
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
      );

  Widget _dateTile(ThemeData theme) {
    return InkWell(
      onTap: _submitting ? null : _pickDate,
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
                _recordDate == null
                    ? '时间 *：请选择（年月日）'
                    : '时间 *：${_fmtDate(_recordDate!)}',
                style: TextStyle(
                  fontSize: 14,
                  color: _recordDate == null ? theme.hintColor : null,
                ),
              ),
            ),
            Icon(Icons.calendar_month_outlined, size: 18, color: theme.hintColor),
          ],
        ),
      ),
    );
  }
}
