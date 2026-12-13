import 'package:flutter/material.dart';

import '../../../core/location/location_service.dart';
import '../data/repair_repository.dart' show RepairStation;

/// 表单里的站点行：到站打卡时选定的站点，进表单后不再换站。
///
/// 原先表单里是站点下拉；2026-12-10 起主动填报要先定站点才能打卡（对着站点画围栏），
/// 所以站点在进表单之前就定下了。
class LockedStationTile extends StatelessWidget {
  const LockedStationTile({super.key, required this.station});

  final RepairStation station;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Icon(Icons.place_outlined, size: 16, color: theme.hintColor),
        const SizedBox(width: 6),
        Expanded(child: Text(station.name, style: const TextStyle(fontSize: 14))),
        Icon(Icons.lock_outline, size: 14, color: theme.hintColor),
        const SizedBox(width: 4),
        Text('站点已按到站打卡锁定',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor)),
      ],
    );
  }
}

/// 表单里的「填报位置」只读行：到站打卡那一刻的位置，提交时随记录留档。
class CheckinLocationLine extends StatelessWidget {
  const CheckinLocationLine({super.key, required this.checkin});

  final AmapFix checkin;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Row(
      children: <Widget>[
        Icon(Icons.my_location, size: 14, color: theme.hintColor),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '填报位置：${checkin.displayAddress}（到站打卡，随记录留档）',
            style: TextStyle(fontSize: 11.5, color: theme.hintColor),
          ),
        ),
      ],
    );
  }
}
