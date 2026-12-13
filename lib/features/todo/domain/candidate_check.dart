/// 候选核查记录：`GET /orders/{id}/candidate-checks` 的一项。
///
/// 来自 2062 报文（运维在仪器上点「标液核查」后回传），App 只做认领，不填数值。
class CandidateCheck {
  const CandidateCheck({
    required this.id,
    required this.checkTime,
    required this.isPass,
    this.stdConc,
    this.measuredValue,
    this.relError,
    this.mode,
    this.manualCheck,
    this.factorName,
    this.episodeId,
    this.calDoneTime,
    this.claimedOrderId,
    this.claimedOrderNo,
  });

  final int id;
  final String? checkTime;
  final bool isPass;
  final double? stdConc;
  final double? measuredValue;
  final double? relError;
  final String? mode;
  final int? manualCheck;
  final String? factorName;
  final String? episodeId;

  /// 该轮之后的自动校准完成时间（有值说明 3020 校准过）
  final String? calDoneTime;

  /// 已被别的工单认领时为非空，不可再选
  final int? claimedOrderId;
  final String? claimedOrderNo;

  bool get claimed => claimedOrderId != null;

  /// 可认领：合格且未被占用
  bool get selectable => isPass && !claimed;

  String get errorText {
    if (relError == null) return '—';
    final String sign = relError! > 0 ? '+' : '';
    return '$sign${relError!.toStringAsFixed(2)}%';
  }

  /// 只显示合格与否。
  ///
  /// `manual_check` 是 task 按「工单窗口 + 12 小时」推断出来的，2062 报文本身
  /// 没有「谁触发」这一位，推断会出错（例如等配件期间仪器自动核查），
  /// 所以不在界面上以「人工触发」示人；该字段的真实性由办结时的认领动作坐实。
  String get verdictLabel => isPass ? '合格' : '不合格';

  factory CandidateCheck.fromJson(Map<String, dynamic> json) {
    double? d(Object? v) => v == null ? null : double.tryParse(v.toString());
    int? i(Object? v) => v == null ? null : int.tryParse(v.toString());
    return CandidateCheck(
      id: (json['id'] as num).toInt(),
      checkTime: json['check_time']?.toString(),
      isPass: (json['is_pass'] as num?)?.toInt() == 1,
      stdConc: d(json['std_conc']),
      measuredValue: d(json['measured_value']),
      relError: d(json['rel_error']),
      mode: json['mode']?.toString(),
      manualCheck: i(json['manual_check']),
      factorName: json['factor_name']?.toString(),
      episodeId: json['episode_id']?.toString(),
      calDoneTime: json['cal_done_time']?.toString(),
      claimedOrderId: i(json['claimed_order_id']),
      claimedOrderNo: json['claimed_order_no']?.toString(),
    );
  }
}
