/// 巡检单（附录B 巡检维护）领域模型：与 app-service `/inspect/orders/{dispatchId}` 对应。
library;

/// 巡检单头（含工单状态，来自 app_dispatch join app_inspect_order）
class InspectOrderHead {
  const InspectOrderHead({
    required this.dispatchId,
    required this.taskStatus,
    required this.taskNumber,
    required this.stationName,
    required this.planDate,
    required this.templateName,
    this.deviceCount,
    this.remark,
    this.summary,
  });

  final int dispatchId;
  /// 0 待接单 / 1 处理中 / 2 已办结
  final int taskStatus;
  final String taskNumber;
  final String stationName;
  final String planDate;
  final String templateName;
  final int? deviceCount;
  final String? remark;
  /// 本月巡检情况小结
  final String? summary;

  static InspectOrderHead fromJson(Map<String, dynamic> j) => InspectOrderHead(
        dispatchId: (j['dispatch_id'] as num?)?.toInt() ?? 0,
        taskStatus: (j['task_status'] as num?)?.toInt() ?? 0,
        taskNumber: (j['task_number'] ?? '').toString(),
        stationName: (j['station_name'] ?? '').toString(),
        planDate: (j['plan_date'] ?? '').toString(),
        templateName: (j['template_name'] ?? '').toString(),
        deviceCount: (j['device_count'] as num?)?.toInt(),
        remark: (j['remark'] ?? '')?.toString(),
        summary: (j['summary'] ?? '')?.toString(),
      );
}

/// 巡检项（人工项）：下发时预生成，勾选后回传 id
class InspectItemRow {
  const InspectItemRow({
    required this.id,
    required this.groupName,
    required this.itemName,
    this.result,
    this.note,
  });

  final int id;
  final String groupName;
  final String itemName;
  /// NORMAL √ / ABNORMAL × / null 未检查
  final String? result;
  final String? note;

  bool get isChecked => result != null;
  bool get isNormal => result == 'NORMAL';
  bool get isAbnormal => result == 'ABNORMAL';

  static InspectItemRow fromJson(Map<String, dynamic> j) => InspectItemRow(
        id: (j['id'] as num).toInt(),
        groupName: (j['groupName'] ?? j['group_name'] ?? '').toString(),
        itemName: (j['itemName'] ?? j['item_name'] ?? '').toString(),
        result: (j['result'] as String?)?.isEmpty == true ? null : j['result'] as String?,
        note: (j['note'] as String?)?.isEmpty == true ? null : j['note'] as String?,
      );
}

/// 一台仪器一张表（页签）
class InspectDeviceSheet {
  const InspectDeviceSheet({
    required this.deviceId,
    required this.factorName,
    required this.instrumentName,
    required this.specModel,
    required this.items,
    required this.checked,
    required this.total,
    this.remark,
    this.summary,
  });

  final int deviceId;
  final String factorName;
  final String instrumentName;
  final String specModel;
  final List<InspectItemRow> items;
  final int checked;
  final int total;

  /// 异常情况处理记录（该仪器所有 × 项的处理记录汇总，服务端生成）
  final String? remark;

  /// 本月巡检情况小结（该仪器）
  final String? summary;

  bool get allChecked => checked >= total && total > 0;

  static InspectDeviceSheet fromJson(Map<String, dynamic> j) => InspectDeviceSheet(
        deviceId: (j['deviceId'] as num?)?.toInt() ?? 0,
        factorName: (j['factorName'] ?? '').toString(),
        instrumentName: (j['instrumentName'] ?? '').toString(),
        specModel: (j['specModel'] ?? '').toString(),
        items: (j['items'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(InspectItemRow.fromJson)
            .toList(growable: false),
        checked: (j['checked'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
        remark: (j['remark'] as String?)?.isEmpty == true ? null : j['remark'] as String?,
        summary: (j['summary'] as String?)?.isEmpty == true ? null : j['summary'] as String?,
      );
}

/// 检查统计
class InspectStats {
  const InspectStats({
    required this.total,
    required this.checked,
    required this.normal,
    required this.abnormal,
    required this.unchecked,
  });

  final int total;
  final int checked;
  final int normal;
  final int abnormal;
  final int unchecked;

  static InspectStats fromJson(Map<String, dynamic> j) => InspectStats(
        total: (j['total'] as num?)?.toInt() ?? 0,
        checked: (j['checked'] as num?)?.toInt() ?? 0,
        normal: (j['normal'] as num?)?.toInt() ?? 0,
        abnormal: (j['abnormal'] as num?)?.toInt() ?? 0,
        unchecked: (j['unchecked'] as num?)?.toInt() ?? 0,
      );
}

/// 巡检单明细：{ order, sheets, stats }
class InspectSheetData {
  const InspectSheetData({
    required this.order,
    required this.sheets,
    required this.stats,
  });

  final InspectOrderHead order;
  final List<InspectDeviceSheet> sheets;
  final InspectStats stats;

  static InspectSheetData fromJson(Map<String, dynamic> j) => InspectSheetData(
        order: InspectOrderHead.fromJson(
            (j['order'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}),
        sheets: (j['sheets'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(InspectDeviceSheet.fromJson)
            .toList(growable: false),
        stats: InspectStats.fromJson(
            (j['stats'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{}),
      );
}

/// 我提交过的巡检单（我的填报 · 巡检）
class MyInspectOrder {
  const MyInspectOrder({
    required this.id,
    required this.dispatchId,
    required this.stationName,
    required this.planDate,
    required this.inspectDate,
    required this.deviceCount,
    required this.totalCount,
    required this.normalCount,
    required this.abnormalCount,
    required this.uncheckedCount,
    required this.submitTime,
  });

  final int id;
  final int dispatchId;
  final String stationName;
  final String planDate;
  final String inspectDate;
  final int deviceCount;
  final int totalCount;
  final int normalCount;
  final int abnormalCount;
  final int uncheckedCount;
  final String submitTime;

  static MyInspectOrder fromJson(Map<String, dynamic> j) => MyInspectOrder(
        id: (j['id'] as num?)?.toInt() ?? 0,
        dispatchId: (j['dispatch_id'] as num?)?.toInt() ?? 0,
        stationName: (j['station_name'] ?? '').toString(),
        planDate: (j['plan_date'] ?? '').toString(),
        inspectDate: (j['inspect_date'] ?? '').toString(),
        deviceCount: (j['device_count'] as num?)?.toInt() ?? 0,
        totalCount: (j['total_count'] as num?)?.toInt() ?? 0,
        normalCount: (j['normal_count'] as num?)?.toInt() ?? 0,
        abnormalCount: (j['abnormal_count'] as num?)?.toInt() ?? 0,
        uncheckedCount: (j['unchecked_count'] as num?)?.toInt() ?? 0,
        submitTime: (j['submit_time'] ?? '').toString(),
      );
}
