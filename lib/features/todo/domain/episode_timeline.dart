/// 工单关联的「标液核查 + 校准过程值」，处理页顶部折叠面板用。
///
/// 核查来自 app_standard_check（同一 episode 的全部轮次）；
/// 校准来自 running_log（3020 参数：零点 i13061/i13091、量程 i13062/i13092）。
class EpisodeTimeline {
  const EpisodeTimeline({
    this.episodeId,
    this.factorName,
    this.checks = const <CheckPoint>[],
    this.calibrations = const <CalibrationPoint>[],
  });

  final String? episodeId;
  final String? factorName;
  final List<CheckPoint> checks;
  final List<CalibrationPoint> calibrations;

  bool get isEmpty => checks.isEmpty && calibrations.isEmpty;

  factory EpisodeTimeline.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(String key, T Function(Map<String, dynamic>) f) {
      final Object? raw = json[key];
      if (raw is! List) return <T>[];
      return raw.whereType<Map<String, dynamic>>().map(f).toList(growable: false);
    }

    return EpisodeTimeline(
      episodeId: json['episode_id']?.toString(),
      factorName: json['factor_name']?.toString(),
      checks: list<CheckPoint>('checks', CheckPoint.fromJson),
      calibrations: list<CalibrationPoint>('calibrations', CalibrationPoint.fromJson),
    );
  }
}

class CheckPoint {
  const CheckPoint({
    required this.time,
    required this.isPass,
    this.stdConc,
    this.measuredValue,
    this.relError,
    this.roundNo,
    this.manualCheck,
  });

  final String? time;
  final bool isPass;
  final double? stdConc;
  final double? measuredValue;
  final double? relError;
  final int? roundNo;

  /// 1 = 人工在仪器上触发（维护后那次）
  final int? manualCheck;

  String get relErrorText {
    if (relError == null) return '—';
    final String sign = relError! > 0 ? '+' : '';
    return '$sign${relError!.toStringAsFixed(2)}%';
  }

  String get verdictLabel => isPass ? '合格' : '不合格';

  factory CheckPoint.fromJson(Map<String, dynamic> j) {
    double? d(Object? v) => v == null ? null : double.tryParse(v.toString());
    return CheckPoint(
      time: j['time']?.toString(),
      isPass: (j['is_pass'] as num?)?.toInt() == 1,
      stdConc: d(j['std_conc']),
      measuredValue: d(j['measured_value']),
      relError: d(j['rel_error']),
      roundNo: (j['round_no'] as num?)?.toInt(),
      manualCheck: (j['manual_check'] as num?)?.toInt(),
    );
  }
}

class CalibrationPoint {
  const CalibrationPoint({
    required this.time,
    this.zeroConc,
    this.zeroSignal,
    this.spanConc,
    this.spanSignal,
    this.slope,
    this.correlation,
  });

  final String? time;

  /// 标液1（低点）：零点校准液浓度 / 信号值（吸光度）
  final String? zeroConc;
  final String? zeroSignal;

  /// 标液2（高点）：量程校准液浓度 / 信号值（吸光度）
  final String? spanConc;
  final String? spanSignal;

  final String? slope;
  final String? correlation;

  factory CalibrationPoint.fromJson(Map<String, dynamic> j) {
    String? s(Object? v) => v?.toString();
    return CalibrationPoint(
      time: s(j['time']),
      zeroConc: s(j['zero_conc']),
      zeroSignal: s(j['zero_signal']),
      spanConc: s(j['span_conc']),
      spanSignal: s(j['span_signal']),
      slope: s(j['slope']),
      correlation: s(j['correlation']),
    );
  }
}
