import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/features/todo/domain/todo_order.dart';

/// 工单类型判别：检修记录工单 / 附录D 标样核查工单 / 普通报警工单三者的口径互不干扰。
/// 检修记录工单办结填的是附录E 检修记录，不能再被当成「填完现场情况就能办结」的普通报警单。
void main() {
  TodoOrder build({
    String taskType = '告警工单',
    String? sourceKey,
    String? ruleCode,
    String? taskSourceCode = 'zn_alarm_data',
  }) {
    return TodoOrder(
      id: 1,
      taskNumber: 'njwrysyz-jxjl-20261204-000003',
      taskType: taskType,
      taskStatus: 1,
      taskTime: '2026-12-04 13:21:13',
      sourceKey: sourceKey,
      ruleCode: ruleCode,
      taskSourceCode: taskSourceCode,
    );
  }

  group('TodoOrder isRepairOrder', () {
    test('告警台账手动开出的检修记录工单', () {
      final TodoOrder o = build(
          taskType: '检修记录工单', sourceKey: 'ALARM:105', ruleCode: 'alarm_instrument_38');
      expect(o.isRepairOrder, isTrue);
      expect(o.isStdCheckOrder, isFalse);
      expect(o.isAlarmOrder, isTrue);
    });

    test('巡检工单与试剂更换工单都不是', () {
      expect(build(taskType: '巡检工单', taskSourceCode: 'inspect_plan').isRepairOrder, isFalse);
      expect(build(taskType: '试剂更换工单', sourceKey: 'ALARM:96').isRepairOrder, isFalse);
    });

    test('附录D 标样核查工单（告警工单类型）不是检修记录工单', () {
      final TodoOrder o = build(sourceKey: 'STD_CHECK:c5538bdc', ruleCode: '2062');
      expect(o.isRepairOrder, isFalse);
      expect(o.isStdCheckOrder, isTrue);
    });
  });
}
