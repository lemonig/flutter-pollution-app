import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/location_service.dart';
import '../../../core/network/api_exception.dart';
import '../../inspect/presentation/inspect_entry_page.dart';
import '../../todo/presentation/accept_order_page.dart';
import '../data/repair_repository.dart' show RepairStation, repairRepositoryProvider;
import 'consumable_form_page.dart';
import 'my_reports_page.dart';
import 'repair_form_page.dart';
import 'report_station_picker_page.dart';
import 'standard_sample_form_page.dart';
import 'waste_liquid_form_page.dart';
import 'water_compare_form_page.dart';

/// 填报：运维表单入口。
///
/// 已开放：附录B 巡检维护、附录E 检修记录、附录F 试剂更换、附录G 标准样品更换、
/// 附录H 实际水样比对、附录I 废液收集存储转移清单。
/// 附录C/D 不在这里主动填报，仍在对应工单办结时填写。
///
/// 与「待办」的区别：这里填的记录 order_id 为空、source = APP；
/// 待办里的是报警产生的工单，办结时写的是 source = ORDER。
///
/// 流程（2026-12-10 起，与「待办 → 确认接单」一个样）：点任意一张 → 先定站点 → 到站打卡
/// （同一个打卡页、同一套围栏规则：在站点范围内才能继续）→ 才进表单，打卡位置随记录留档。
/// 附录B 自带站点列表，打卡接在「点站点」之后；附录E~I 只有负责多个站点时才出站点选择页。
class ReportPage extends ConsumerStatefulWidget {
  const ReportPage({super.key});

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  static const List<_FormEntry> _forms = <_FormEntry>[
    _FormEntry('附录B', '巡检维护', available: true),
    _FormEntry('附录E', '检修记录', available: true),
    _FormEntry('附录F', '试剂更换', available: true),
    _FormEntry('附录G', '标准样品更换', available: true),
    _FormEntry('附录H', '实际水样比对', available: true),
    _FormEntry('附录I', '收集、存储、转移清单', available: true),
  ];

  /// 正在打开的表单编码：取站点列表期间卡片上转圈，同时挡住重复点击
  String? _opening;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('填报'),
        actions: <Widget>[
          IconButton(
            tooltip: '我的填报',
            icon: const Icon(Icons.history, size: 20),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MyReportsPage()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: <Widget>[
          ..._forms.map((_FormEntry f) => _FormCard(
                entry: f,
                opening: _opening == f.code,
                onTap: f.available
                    ? () {
                        if (f.code == '附录B') {
                          // 附录B 自带站点列表：点站点 → 到站打卡 → 巡检单
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const InspectEntryPage()),
                          );
                        } else {
                          _openWithCheckin(f);
                        }
                      }
                    : () => ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('${f.label}：本期未开放')),
                        ),
              )),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Icon(Icons.location_on_outlined, size: 14, color: theme.hintColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '填报前需到站打卡：进入后先定位，确认在站点范围内再填写（与接单相同）。',
                  style: TextStyle(fontSize: 12, color: theme.hintColor, height: 1.4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 附录E~I 统一走这里：先定站点 → 到站打卡 → 才进表单。
  ///
  /// 打卡页要对着站点画围栏，所以站点必须先定；表单里的站点下拉因此移到了这里。
  Future<void> _openWithCheckin(_FormEntry f) async {
    if (_opening != null) return;
    setState(() => _opening = f.code);
    final NavigatorState nav = Navigator.of(context);
    try {
      final RepairStation? station = await _pickStation(f, nav);
      if (station == null || !mounted) return;

      final AmapFix? fix = await nav.push<AmapFix>(
        MaterialPageRoute<AmapFix>(
          builder: (_) => AcceptOrderPage.report(
            stationId: station.id,
            stationName: station.name,
            formTitle: '${f.code} ${f.label}',
          ),
        ),
      );
      if (fix == null || !mounted) return;

      await nav.push<bool>(
        MaterialPageRoute<bool>(builder: (_) => _formOf(f, station, fix)),
      );
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('打开失败：$e');
    } finally {
      if (mounted) setState(() => _opening = null);
    }
  }

  /// 先定站点：只负责一个站点直接用它，多个站点进选择页；没有可填报的站点时提示并返回 null。
  Future<RepairStation?> _pickStation(_FormEntry f, NavigatorState nav) async {
    final List<RepairStation> stations = await ref.read(repairRepositoryProvider).stations();
    if (!mounted) return null;
    if (stations.isEmpty) {
      _toast('暂无负责的站点');
      return null;
    }
    if (stations.length == 1) return stations.first;
    return nav.push<RepairStation>(
      MaterialPageRoute<RepairStation>(
        builder: (_) => ReportStationPickerPage(
          formTitle: '${f.code} ${f.label}',
          stations: stations,
        ),
      ),
    );
  }

  Widget _formOf(_FormEntry f, RepairStation station, AmapFix checkin) => switch (f.code) {
        '附录F' => ConsumableFormPage(station: station, checkin: checkin),
        '附录G' => StandardSampleFormPage(station: station, checkin: checkin),
        '附录H' => WaterCompareFormPage(station: station, checkin: checkin),
        '附录I' => WasteLiquidFormPage(station: station, checkin: checkin),
        _ => RepairFormPage(station: station, checkin: checkin),
      };

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

class _FormEntry {
  const _FormEntry(this.code, this.label, {required this.available});

  final String code;
  final String label;
  final bool available;
}

class _FormCard extends StatelessWidget {
  const _FormCard({required this.entry, required this.onTap, this.opening = false});

  final _FormEntry entry;
  final VoidCallback onTap;

  /// 正在为这张表取站点（马上要进去）
  final bool opening;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color fg = entry.available ? theme.colorScheme.primary : theme.hintColor;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: entry.available ? fg.withValues(alpha: 0.45) : theme.dividerColor,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(entry.code.replaceFirst('附录', ''),
                    style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('${entry.code} ${entry.label}',
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
              ),
              if (opening)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(entry.available ? Icons.chevron_right : Icons.lock_outline,
                    size: 18, color: theme.hintColor),
            ],
          ),
        ),
      ),
    );
  }
}
