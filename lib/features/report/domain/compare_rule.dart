/// 附录H 实际水样比对判定规则（纯函数，供表单即时预览）。
///
/// 与服务端 `WaterCompareService.evaluate` 保持一致：
/// 分档以**标准值**为准；误差按显示精度比较（绝对误差 3 位小数、相对误差 1 位小数）：
/// - 氨氮 / 总氮：标准值 < 2 → 允许 ±0.3 mg/L；其余允许 ±15%
/// - 总磷：标准值 < 0.4 → 允许 ±0.06 mg/L；其余允许 ±15%
/// - 化学需氧量：< 30 → 允许 ±5 mg/L；30~60 → ±30%；60~100 → ±20%；≥100 → ±15%
///
/// 公式：绝对误差 = 仪器值 − 标准值；相对误差 = (仪器值 − 标准值) / 标准值 × 100%。
/// 标准值为 0 时相对误差为 null，只按绝对误差档判定（此时必然落在绝对误差档）。
library;

import 'dart:math' as math;

/// 单组比对结果。
class CompareResult {
  const CompareResult({
    this.absError,
    this.relError,
    this.isPass,
    this.rule,
    this.isAbs,
    this.tolLabel,
  });

  /// 绝对误差（3 位小数）。
  final double? absError;

  /// 相对误差（%，1 位小数）；标准值为 0 时为 null。
  final double? relError;

  /// 测定结果：true 合格 / false 不合格；无法判定时为 null。
  final bool? isPass;

  /// 所用规则，如 `ABS:0.3` / `REL:15`。
  final String? rule;

  /// true=绝对误差档（低浓度）/ false=相对误差档；无法判定时为 null。
  final bool? isAbs;

  /// 允许误差展示值：`0.3` / `15` …（与 [rule] 冒号后一致）。
  final String? tolLabel;
}

enum _RuleKind { abs, rel }

/// 按因子名称与标准值/仪器值判定。任一值缺失或因子不支持时返回全空结果。
CompareResult evaluateCompare(String factorName, num? instrumentValue, num? stdValue) {
  if (instrumentValue == null || stdValue == null) {
    return const CompareResult();
  }
  final double inst = instrumentValue.toDouble();
  final double std = stdValue.toDouble();
  final double diff = inst - std;
  final double abs = _round(diff, 3);
  final double? rel = std == 0 ? null : _round(diff / std * 100, 1);

  _RuleKind kind;
  double tol;
  switch (factorName) {
    case '氨氮' || '总氮':
      if (std < 2) {
        kind = _RuleKind.abs;
        tol = 0.3;
      } else {
        kind = _RuleKind.rel;
        tol = 15;
      }
    case '总磷':
      if (std < 0.4) {
        kind = _RuleKind.abs;
        tol = 0.06;
      } else {
        kind = _RuleKind.rel;
        tol = 15;
      }
    case '化学需氧量':
      if (std < 30) {
        kind = _RuleKind.abs;
        tol = 5;
      } else if (std < 60) {
        kind = _RuleKind.rel;
        tol = 30;
      } else if (std < 100) {
        kind = _RuleKind.rel;
        tol = 20;
      } else {
        kind = _RuleKind.rel;
        tol = 15;
      }
    default:
      return const CompareResult();
  }

  final bool pass =
      kind == _RuleKind.abs ? abs.abs() <= tol : rel != null && rel.abs() <= tol;
  final String tolLabel = _fmtTol(tol);
  return CompareResult(
    absError: abs,
    relError: rel,
    isPass: pass,
    rule: kind == _RuleKind.abs ? 'ABS:$tolLabel' : 'REL:$tolLabel',
    isAbs: kind == _RuleKind.abs,
    tolLabel: tolLabel,
  );
}

double _round(double v, int digits) {
  final double f = math.pow(10, digits).toDouble();
  return (v * f).roundToDouble() / f;
}

/// 0.3 → '0.3'、0.06 → '0.06'、5.0 → '5'、15.0 → '15'（与服务端 rule_applied 一致）。
String _fmtTol(double tol) {
  if (tol == tol.roundToDouble()) {
    return tol.toStringAsFixed(0);
  }
  return tol.toString();
}
