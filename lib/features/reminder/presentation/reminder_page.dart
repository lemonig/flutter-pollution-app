import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../../auth/domain/entities/app_user.dart';
import '../../auth/providers/auth_providers.dart';
import '../../todo/data/order_repository.dart';
import '../data/reminder_repository.dart';

/// 提醒：与 Web 告警台账（operation/alarm-book）同源的非「严重」告警。
///
/// 数据源：app-service `GET /reminders/alarms`（zn_alarm_data，已过滤「严重」行）。
/// 未派单的告警可像平台一样人工主动生成工单（试剂保存单元 3 条规则 → 试剂更换工单，
/// 其余 → 检修记录工单，与后端同规则），生成后自动派给站点运维，在「待办」里处理；
/// 标样核查报警的工单由系统按核查事件自动派单，这里只做提示。
class ReminderPage extends ConsumerWidget {
  const ReminderPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<AlarmReminder>> alarms = ref.watch(alarmRemindersProvider);
    // 管理员只读（与填报页同一口径）：能看数据，不在 App 上开单
    final bool readOnly = ref.watch(authProvider).user?.isAdmin ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('提醒'),
        actions: <Widget>[
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.invalidate(alarmRemindersProvider),
            icon: const Icon(Icons.refresh, size: 20),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(alarmRemindersProvider);
          await ref.read(alarmRemindersProvider.future);
        },
        child: alarms.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (Object error, StackTrace _) => ListView(
            children: <Widget>[
              const SizedBox(height: 100),
              EmptyPlaceholder(
                icon: Icons.cloud_off_outlined,
                title: '提醒加载失败',
                message: '$error\n\n下拉或点右上角刷新重试',
              ),
            ],
          ),
          data: (List<AlarmReminder> list) {
            if (list.isEmpty) {
              return ListView(
                children: const <Widget>[
                  SizedBox(height: 120),
                  EmptyPlaceholder(
                    icon: Icons.notifications_none,
                    title: '暂无提醒',
                    message: '站点的非严重告警会出现在这里（与平台告警台账一致）；下拉可刷新',
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
              itemCount: list.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (BuildContext context, int index) => _AlarmCard(
                alarm: list[index],
                readOnly: readOnly,
                onCreate: () => _createDispatch(context, ref, list[index]),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _createDispatch(BuildContext context, WidgetRef ref, AlarmReminder alarm) async {
    final String type = alarm.targetType;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('确认生成工单'),
        content: Text(
            '将为【${alarm.stationName ?? '-'}】的【${alarm.ruleName ?? alarm.ruleId ?? '-'}】'
            '生成【$type】，生成后自动派给该站点运维。确定生成吗？'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('生成工单')),
        ],
      ),
    );
    if (ok != true) return;

    try {
      final Map<String, dynamic> data =
          await ref.read(reminderRepositoryProvider).createDispatch(alarm.id);
      // 提醒列表就地更新；待办还挂着旧缓存（分支常驻不重建），一并失效让其立即重取
      ref.invalidate(alarmRemindersProvider);
      ref.invalidate(todoOrdersProvider);
      if (!context.mounted) return;
      final bool existed = data['existed'] == true;
      final String taskNumber = data['taskNumber']?.toString() ?? '';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(existed ? '该告警已有工单 $taskNumber' : '已生成${data['taskType'] ?? type} $taskNumber'),
      ));
      final Object? warning = data['warning'];
      if (warning != null && warning.toString().isNotEmpty && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(warning.toString())));
      }
    } on ApiException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }
}

extension on AlarmReminder {
  /// 将生成哪种工单（与后端 DispatchTypeResolver 同规则，仅作确认框提示；实际类型以后端返回为准）
  String get targetType {
    const List<String> reagentRules = <String>[
      'alarm_instrument_19',
      'alarm_instrument_20',
      'alarm_instrument_40',
    ];
    if (unitName == '试剂保存单元' || reagentRules.contains(ruleId)) {
      return '试剂更换工单';
    }
    return '检修记录工单';
  }
}

class _AlarmCard extends StatelessWidget {
  const _AlarmCard({required this.alarm, required this.readOnly, required this.onCreate});

  final AlarmReminder alarm;
  final bool readOnly;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    alarm.stationName ?? '未知站点',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _Tag(text: alarm.severity ?? '一般', color: _severityColor(alarm.severityLevel)),
                const SizedBox(width: 6),
                if (alarm.hasDispatch)
                  _Tag(text: alarm.dispatchStatusLabel, color: _statusColor(alarm.dispatchTaskStatus))
                else if (alarm.isQa)
                  const _Tag(text: '系统派单', color: Colors.blueGrey)
                else
                  const _Tag(text: '未派单', color: Colors.grey),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                _Tag(text: alarm.ruleName ?? alarm.ruleId ?? '—', color: theme.colorScheme.primary),
                if (alarm.deviceName != null && alarm.deviceName!.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 6),
                  _Tag(text: alarm.deviceName!, color: Colors.blueGrey),
                ],
              ],
            ),
            if (alarm.alarmDescription != null && alarm.alarmDescription!.isNotEmpty) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                alarm.alarmDescription!,
                style: theme.textTheme.bodyMedium,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Icon(Icons.schedule, size: 13, color: theme.hintColor),
                const SizedBox(width: 4),
                Text(
                  alarm.dataTime ?? '',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    alarm.hasDispatch
                        ? '${alarm.dispatchTaskType ?? ''} ${alarm.dispatchTaskNumber ?? ''}'
                        : (alarm.gmtCreate ?? ''),
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                  ),
                ),
              ],
            ),
            if (!alarm.hasDispatch) ...<Widget>[
              // 已派单的告警不再出操作区（工单号已在上一行展示）
              if (alarm.isQa) ...<Widget>[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '标样核查工单由系统按核查事件自动派单',
                    style: TextStyle(fontSize: 12, color: theme.hintColor),
                  ),
                ),
              ] else if (readOnly) ...<Widget>[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '管理员只读，可在 Web 告警台账生成工单',
                    style: TextStyle(fontSize: 12, color: theme.hintColor),
                  ),
                ),
              ] else ...<Widget>[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: onCreate,
                    icon: const Icon(Icons.assignment_add, size: 16),
                    label: const Text('生成工单', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Color _severityColor(int? level) {
    if (level == 2) return Colors.orange;
    if (level == 3) return Colors.blueGrey;
    return Colors.orange;
  }

  Color _statusColor(int? status) {
    switch (status) {
      case 0:
        return Colors.orange;
      case 1:
        return Colors.blue;
      case 2:
        return Colors.green;
      default:
        return Colors.blueGrey;
    }
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w600),
      ),
    );
  }
}
