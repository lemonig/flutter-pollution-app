/// 附录D 标样核查工单的「报警数据」：`GET /orders/{id}/alarm-data`。
///
/// 报警数据 = 触发派单的那轮复测核查（2062 报文产生，运维不填数值）；
/// 校准数据 = 首轮不合格后仪器的 3020 校准（running_log_calibrationrecords，
/// 与 Web 校准记录 / api/message/list 同一张表同源）。
///
/// 仅附录D 工单（rule_code=2062）请求本接口；其它工单后端返回 null。
library;

/// 一次报警事件的核查轮次 + 校准结果
class AlarmCheckData {
  const AlarmCheckData({
    required this.factorName,
    required this.checks,
    this.calibration,
  });

  final String? factorName;
  final List<AlarmCheckRow> checks;

  /// 首轮不合格后的那次校准；没有 3020 数据时为 null
  final AlarmCalibration? calibration;

  static const AlarmCheckData empty =
      AlarmCheckData(factorName: null, checks: <AlarmCheckRow>[]);

  bool get isEmpty => checks.isEmpty;

  factory AlarmCheckData.fromJson(Map<String, dynamic> json) {
    final Object? checks = json['checks'];
    return AlarmCheckData(
      factorName: json['factor_name']?.toString(),
      checks: checks is List
          ? checks
              .whereType<Map<String, dynamic>>()
              .map(AlarmCheckRow.fromJson)
              .toList(growable: false)
          : const <AlarmCheckRow>[],
      calibration: json['calibration'] is Map<String, dynamic>
          ? AlarmCalibration.fromJson(json['calibration'] as Map<String, dynamic>)
          : null,
    );
  }
}

/// 一轮标液核查
class AlarmCheckRow {
  const AlarmCheckRow({
    required this.checkTime,
    required this.isPass,
    this.stdConc,
    this.measuredValue,
    this.relError,
    this.roundNo,
  });

  final String? checkTime;

  /// 标液浓度
  final double? stdConc;

  /// 核查结果（仪器测值）
  final double? measuredValue;

  /// 相对误差 %
  final double? relError;

  final bool isPass;
  final int? roundNo;

  String get verdictLabel => isPass ? '合格' : '不合格';

  String get errorText {
    if (relError == null) return '—';
    final String sign = relError! > 0 ? '+' : '';
    return '$sign${relError!.toStringAsFixed(2)}%';
  }

  factory AlarmCheckRow.fromJson(Map<String, dynamic> json) {
    double? d(Object? v) => v == null ? null : double.tryParse(v.toString());
    return AlarmCheckRow(
      checkTime: json['check_time']?.toString(),
      stdConc: d(json['std_conc']),
      measuredValue: d(json['measured_value']),
      relError: d(json['rel_error']),
      isPass: (json['is_pass'] as num?)?.toInt() == 1,
      roundNo: (json['round_no'] as num?)?.toInt(),
    );
  }
}

/// 首轮不合格后的 3020 校准结果
class AlarmCalibration {
  const AlarmCalibration({
    this.calTime,
    this.lowConc,
    this.lowAbsorbance,
    this.highConc,
    this.highAbsorbance,
  });

  /// 校准时间（低点/高点来自同一条 3020 记录）
  final String? calTime;

  /// 标液1（低点）浓度
  final double? lowConc;

  /// 低点校准吸光度
  final double? lowAbsorbance;

  /// 标液2（高点）浓度
  final double? highConc;

  /// 高点校准吸光度
  final double? highAbsorbance;

  factory AlarmCalibration.fromJson(Map<String, dynamic> json) {
    double? d(Object? v) => v == null ? null : double.tryParse(v.toString());
    return AlarmCalibration(
      calTime: json['cal_time']?.toString(),
      lowConc: d(json['low_conc']),
      lowAbsorbance: d(json['low_absorbance']),
      highConc: d(json['high_conc']),
      highAbsorbance: d(json['high_absorbance']),
    );
  }
}
