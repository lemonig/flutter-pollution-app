/// 工单（待办）领域模型：与 app-service `/orders/todo` 返回字段对应。
class TodoOrder {
  const TodoOrder({
    required this.id,
    required this.taskNumber,
    required this.taskType,
    required this.taskStatus,
    required this.taskTime,
    this.stationId,
    this.stationName,
    this.taskContent,
    this.dispatchReason,
    this.deviceName,
    this.orderTakerName,
    this.handleResult,
    this.taskSourceCode,
    this.ruleCode,
    this.sourceKey,
  });

  final int id;
  final String taskNumber;
  final String taskType;
  final int taskStatus;
  final String? taskTime;
  final int? stationId;
  final String? stationName;
  final String? taskContent;
  final String? dispatchReason;
  final String? deviceName;
  final String? orderTakerName;
  final String? handleResult;

  /// 工单来源：`zn_alarm_data` = 报警引擎自动开出的工单（普通报警 / 标样核查都可能是）；
  /// `source_key` 才是区分两类单的依据（STD_CHECK: / ALARM:）
  final String? taskSourceCode;
  final String? ruleCode;
  final String? sourceKey;

  bool get isPending => taskStatus == 0;
  bool get isProcessing => taskStatus == 1;

  /// 普通报警工单：没有核查记录可认领，只需填现场情况即可办结
  bool get isAlarmOrder => taskSourceCode == 'zn_alarm_data';

  /// 附录D 标样核查工单：办结前必须认领一条合格的核查记录。
  ///
  /// 判别依据是业务幂等键前缀 `STD_CHECK:`（task 与 zn_water_alarm 两代建单方都写）
  /// 或 `rule_code=2062`；不能用 taskSourceCode——2026-12-02 起标样核查单也写
  /// zn_alarm_data（Web 抽屉按它关联报警），它已区分不了两类单。
  bool get isStdCheckOrder =>
      (sourceKey?.startsWith('STD_CHECK:') ?? false) || ruleCode == '2062';

  /// 检修记录工单：告警台账手动开单时非试剂类的报警都归这一类（form/ai-discuss/06）。
  /// 办结表单就是附录E 检修记录——与「填报 → 附录E 检修记录」同一口径，不可改选其它附表。
  bool get isRepairOrder => taskType == '检修记录工单';

  /// 建站工单：Web 新建站点时下发，工单里只有平台下发的上传参数（站点名称/编码/上传IP/端口/密码）。
  ///
  /// 运维把这些信息录入现场仪器后点「完成建站」，那一刻服务端校验定位是否在站点范围内。
  /// 没有表单要填，所以不能走通用办结页。
  ///
  /// 判别用 task_type（与 szjc StationBuildOrderService.TASK_TYPE 一致）；
  /// source_key 前缀 STATION_BUILD: 作为兜底，兼容只写了幂等键的建单方。
  bool get isStationBuildOrder =>
      taskType == '建站工单' || (sourceKey?.startsWith('STATION_BUILD:') ?? false);

  String get statusLabel {
    switch (taskStatus) {
      case 0:
        return '待接单';
      case 1:
        return '处理中';
      case 2:
        return '已办结';
      default:
        return '状态$taskStatus';
    }
  }

  /// 后端 LocalDateTime 序列化为 2026-11-23T14:51:36，展示时还原成空格分隔
  static String? _prettyTime(String? raw) {
    if (raw == null || raw.isEmpty) return raw;
    return raw.replaceFirst('T', ' ');
  }

  factory TodoOrder.fromJson(Map<String, dynamic> json) {
    return TodoOrder(
      id: (json['id'] as num).toInt(),
      taskNumber: json['task_number']?.toString() ?? '',
      taskType: json['task_type']?.toString() ?? '',
      taskStatus: (json['task_status'] as num?)?.toInt() ?? 0,
      taskTime: _prettyTime(json['task_time']?.toString()),
      stationId: (json['station_id'] as num?)?.toInt(),
      stationName: json['station_name']?.toString(),
      taskContent: json['task_content']?.toString(),
      dispatchReason: json['dispatch_reason']?.toString(),
      deviceName: json['device_name']?.toString(),
      orderTakerName: json['order_taker_name']?.toString(),
      handleResult: json['handle_result']?.toString(),
      taskSourceCode: json['task_source_code']?.toString(),
      ruleCode: json['rule_code']?.toString(),
      sourceKey: json['source_key']?.toString(),
    );
  }
}
