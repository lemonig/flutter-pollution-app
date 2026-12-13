import 'package:flutter_test/flutter_test.dart';
import 'package:water_ops_app/features/report/domain/compare_rule.dart';

void main() {
  group('evaluateCompare 基础公式', () {
    test('绝对误差与相对误差计算（氨氮，绝对误差档）', () {
      final CompareResult r = evaluateCompare('氨氮', 1.483, 1.500);
      expect(r.absError, -0.017);
      expect(r.relError, -1.1);
      expect(r.isPass, isTrue);
      expect(r.rule, 'ABS:0.3');
    });

    test('任一值缺失返回全空', () {
      expect(evaluateCompare('氨氮', null, 1.5).isPass, isNull);
      expect(evaluateCompare('氨氮', 1.5, null).isPass, isNull);
      final CompareResult r = evaluateCompare('氨氮', null, null);
      expect(r.absError, isNull);
      expect(r.relError, isNull);
      expect(r.rule, isNull);
    });

    test('不支持的因子返回全空', () {
      expect(evaluateCompare('pH', 7.0, 7.0).isPass, isNull);
    });

    test('标准值为 0 时相对误差为 null，只按绝对误差判定', () {
      final CompareResult r = evaluateCompare('氨氮', 0.2, 0);
      expect(r.absError, 0.2);
      expect(r.relError, isNull);
      expect(r.isPass, isTrue);
      expect(r.rule, 'ABS:0.3');
    });
  });

  group('氨氮 / 总氮 分档（<2 绝对 ±0.3，其余相对 ±15%）', () {
    test('绝对误差档边界：恰为 0.3 判合格', () {
      expect(evaluateCompare('氨氮', 1.3, 1.0).isPass, isTrue);
    });

    test('绝对误差档超差判不合格', () {
      final CompareResult r = evaluateCompare('氨氮', 1.31, 1.0);
      expect(r.isPass, isFalse);
      expect(r.rule, 'ABS:0.3');
    });

    test('标准值 2 起走相对误差档（2 不小于 2）', () {
      final CompareResult r = evaluateCompare('氨氮', 2.3, 2.0);
      expect(r.rule, 'REL:15');
      expect(r.relError, 15.0);
      expect(r.isPass, isTrue);
    });

    test('相对误差档超差判不合格', () {
      final CompareResult r = evaluateCompare('氨氮', 2.4, 2.0);
      expect(r.relError, 20.0);
      expect(r.isPass, isFalse);
    });

    test('总氮同规则', () {
      expect(evaluateCompare('总氮', 1.512, 1.5).isPass, isTrue);
      expect(evaluateCompare('总氮', 1.85, 1.5).isPass, isFalse);
      expect(evaluateCompare('总氮', 1.85, 1.5).rule, 'ABS:0.3');
    });
  });

  group('总磷分档（<0.4 绝对 ±0.06，其余相对 ±15%）', () {
    test('绝对误差档边界', () {
      expect(evaluateCompare('总磷', 0.36, 0.3).isPass, isTrue);
      expect(evaluateCompare('总磷', 0.361, 0.3).isPass, isFalse);
    });

    test('相对误差档', () {
      final CompareResult r = evaluateCompare('总磷', 0.575, 0.5);
      expect(r.rule, 'REL:15');
      expect(r.relError, 15.0);
      expect(r.isPass, isTrue);
    });
  });

  group('化学需氧量分档', () {
    test('<30 走绝对误差 ±5', () {
      final CompareResult r = evaluateCompare('化学需氧量', 29, 24);
      expect(r.rule, 'ABS:5');
      expect(r.absError, 5.0);
      expect(r.isPass, isTrue);
      expect(evaluateCompare('化学需氧量', 29.1, 24).isPass, isFalse);
    });

    test('30~60 允许 ±30%', () {
      final CompareResult r = evaluateCompare('化学需氧量', 52, 40);
      expect(r.rule, 'REL:30');
      expect(r.relError, 30.0);
      expect(r.isPass, isTrue);
      expect(evaluateCompare('化学需氧量', 54, 40).isPass, isFalse);
    });

    test('60~100 允许 ±20%', () {
      final CompareResult r = evaluateCompare('化学需氧量', 96, 80);
      expect(r.rule, 'REL:20');
      expect(r.relError, 20.0);
      expect(r.isPass, isTrue);
      expect(evaluateCompare('化学需氧量', 97, 80).isPass, isFalse);
    });

    test('≥100 允许 ±15%', () {
      final CompareResult r = evaluateCompare('化学需氧量', 138, 120);
      expect(r.rule, 'REL:15');
      expect(r.relError, 15.0);
      expect(r.isPass, isTrue);
      expect(evaluateCompare('化学需氧量', 140, 120).isPass, isFalse);
    });

    test('档位边界：标准值恰为 30/60/100', () {
      expect(evaluateCompare('化学需氧量', 39, 30).rule, 'REL:30');
      expect(evaluateCompare('化学需氧量', 72, 60).rule, 'REL:20');
      expect(evaluateCompare('化学需氧量', 115, 100).rule, 'REL:15');
    });
  });

  group('显示精度', () {
    test('绝对误差保留 3 位小数', () {
      expect(evaluateCompare('氨氮', 1.2346, 1.0).absError, 0.235);
    });

    test('相对误差保留 1 位小数', () {
      expect(evaluateCompare('总磷', 0.44, 0.4).relError, 10.0);
    });
  });
}
