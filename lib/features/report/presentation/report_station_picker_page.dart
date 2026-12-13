import 'package:flutter/material.dart';

import '../data/repair_repository.dart' show RepairStation;

/// 「填报」入口的站点选择页：附录E~I 主动填报先在这里定站点。
///
/// 到站打卡要对着某个站点画围栏、判远近，所以得先知道「去的是哪个站」——
/// 这一步顶替了原来表单里的站点下拉。选完站点由调用方接到站打卡页
/// （`AcceptOrderPage.report`），打卡通过才进表单。
/// 只负责一个站点时调用方不会进这一页，直接打卡。
class ReportStationPickerPage extends StatelessWidget {
  const ReportStationPickerPage({
    super.key,
    required this.formTitle,
    required this.stations,
  });

  /// 要填的表，如「附录E 检修记录」（提示用）
  final String formTitle;

  /// 当前账号可填报的站点（调用方已取好）
  final List<RepairStation> stations;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('选择站点')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Text(
              '选择要填报「$formTitle」的站点，下一步到站打卡。',
              style: TextStyle(fontSize: 12.5, color: theme.hintColor),
            ),
          ),
          for (int i = 0; i < stations.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 8),
            _StationCard(
              station: stations[i],
              onTap: () => Navigator.of(context).pop(stations[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _StationCard extends StatelessWidget {
  const _StationCard({required this.station, required this.onTap});

  final RepairStation station;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Row(
            children: <Widget>[
              Icon(Icons.place_outlined, size: 18, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  station.name,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.chevron_right, size: 20, color: theme.hintColor),
            ],
          ),
        ),
      ),
    );
  }
}
