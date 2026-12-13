import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

/// 提醒（告警提醒）：与 Web 告警台账（operation/alarm-book）同源的非「严重」告警。
/// 数据源：app-service `GET /reminders/alarms`（后端直读 zn_alarm_data，含关联工单摘要）
class AlarmReminder {
  const AlarmReminder({
    required this.id,
    required this.assignmentStatus,
    required this.isQa,
    this.stationId,
    this.stationName,
    this.dataTime,
    this.deviceCode,
    this.deviceName,
    this.unitName,
    this.ruleId,
    this.ruleName,
    this.severity,
    this.severityLevel,
    this.alarmDescription,
    this.gmtCreate,
    this.dispatchId,
    this.dispatchTaskNumber,
    this.dispatchTaskStatus,
    this.dispatchTaskType,
    this.dispatchGenerationType,
  });

  final int id;
  final int? stationId;
  final String? stationName;

  /// 报警发生时间（平台报警数据的 data_time）
  final String? dataTime;
  final String? deviceCode;

  /// 因子/设备名（台账列「因子」读的就是 device_name）
  final String? deviceName;

  /// 所属单元：分析单元 / 仪器 / 试剂保存单元 …，决定手动开单的工单类型
  final String? unitName;
  final String? ruleId;
  final String? ruleName;
  final String? severity;
  final int? severityLevel;
  final String? alarmDescription;
  final String? gmtCreate;

  /// 报警行派单状态：0 待派单 / 1 已派单 / 2 已闭环 / 3 已忽略
  final int assignmentStatus;

  /// 标样核查报警（首轮/复测）：工单由引擎按核查事件自动生成，不提供手动开单
  final bool isQa;

  final int? dispatchId;
  final String? dispatchTaskNumber;
  final int? dispatchTaskStatus;
  final String? dispatchTaskType;
  final String? dispatchGenerationType;

  bool get hasDispatch => dispatchId != null;

  /// 可人工主动生成工单：还没工单，且不是标样核查报警
  bool get canCreateDispatch => !hasDispatch && !isQa;

  String get dispatchStatusLabel {
    switch (dispatchTaskStatus) {
      case 0:
        return '待接单';
      case 1:
        return '处理中';
      case 2:
        return '已办结';
      default:
        return '工单';
    }
  }

  /// 容错转换：severity_level 等列在库里是 varchar，可能回数字也可能回字符串
  static int? _toInt(Object? v) {
    if (v == null) return null;
    if (v is num) return v.toInt();
    final String s = v.toString().trim();
    if (s.isEmpty) return null;
    return int.tryParse(s);
  }

  factory AlarmReminder.fromJson(Map<String, dynamic> json) {
    return AlarmReminder(
      id: (json['id'] as num).toInt(),
      stationId: _toInt(json['station_id']),
      stationName: json['station_name']?.toString(),
      dataTime: json['data_time']?.toString(),
      deviceCode: json['device_code']?.toString(),
      deviceName: json['device_name']?.toString(),
      unitName: json['unit_name']?.toString(),
      ruleId: json['rule_id']?.toString(),
      ruleName: json['rule_name']?.toString(),
      severity: json['severity']?.toString(),
      severityLevel: _toInt(json['severity_level']),
      alarmDescription: json['alarm_description']?.toString(),
      gmtCreate: json['gmt_create']?.toString(),
      assignmentStatus: _toInt(json['assignment_status']) ?? 0,
      isQa: json['qa'] == 1 || json['qa'] == true,
      dispatchId: _toInt(json['dispatch_id']),
      dispatchTaskNumber: json['dispatch_task_number']?.toString(),
      dispatchTaskStatus: _toInt(json['dispatch_task_status']),
      dispatchTaskType: json['dispatch_task_type']?.toString(),
      dispatchGenerationType: json['dispatch_generation_type']?.toString(),
    );
  }
}

/// 提醒数据源：app-service `/reminders/**`
class ReminderRepository {
  ReminderRepository(this._dio);

  final Dio _dio;

  /// 非严重告警列表（含关联工单摘要）
  Future<List<AlarmReminder>> alarms() async {
    final Object? data = await _get('/reminders/alarms');
    if (data is! Map<String, dynamic>) return const <AlarmReminder>[];
    final Object? list = data['list'];
    if (list is! List) return const <AlarmReminder>[];
    return list
        .whereType<Map<String, dynamic>>()
        .map(AlarmReminder.fromJson)
        .toList(growable: false);
  }

  /// 对未派单告警人工生成工单（类型规则与平台一致），返回 {dispatchId, taskNumber, ...}
  Future<Map<String, dynamic>> createDispatch(int alarmId) async {
    try {
      final Response<Map<String, dynamic>> res = await _dio.post<Map<String, dynamic>>(
        '/reminders/alarms/$alarmId/dispatch',
      );
      _assertOk(res.data);
      final Object? data = res.data?['data'];
      return data is Map<String, dynamic> ? data : <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<Object?> _get(String path) async {
    try {
      final Response<Map<String, dynamic>> res =
          await _dio.get<Map<String, dynamic>>(path);
      _assertOk(res.data);
      return res.data?['data'];
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  /// 后端业务失败返回 HTTP 200 + {code:400,message,data?}，必须显式检查。
  void _assertOk(Map<String, dynamic>? body) {
    if (body == null) {
      throw const ApiException('响应为空', type: ApiErrorType.unknown);
    }
    final dynamic code = body['code'];
    if (code is num && code == 0) return;
    final String message = (body['message'] ?? '操作失败，请稍后重试').toString();
    throw ApiException(message, code: code?.toString());
  }
}

final Provider<ReminderRepository> reminderRepositoryProvider = Provider<ReminderRepository>(
  (Ref ref) => ReminderRepository(ref.watch(dioProvider)),
);

final FutureProvider<List<AlarmReminder>> alarmRemindersProvider =
    FutureProvider<List<AlarmReminder>>((Ref ref) {
  return ref.watch(reminderRepositoryProvider).alarms();
});
