import 'package:flutter/material.dart';

/// 浅色主题配色：莱茵蓝 × 冰川青。
///
/// 约束：语义色仅用于状态标识，禁止做装饰色。
class AppColors {
  const AppColors._();

  // ---------- 品牌色 ----------
  static const Color primary = Color(0xFF1B4D8F); // 莱茵蓝
  static const Color primaryDark = Color(0xFF0E2E56); // 深渊蓝
  static const Color primaryLight = Color(0xFF2E7BD6); // 渐变收尾
  static const Color accent = Color(0xFF29C2E8); // 冰川青

  /// 135° 线性渐变：首页概览大卡 / 登录页视觉锚点
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[primary, primaryLight],
  );

  static const LinearGradient deepGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[primaryDark, primary],
  );

  // ---------- 中性色 ----------
  static const Color background = Color(0xFFF2F5F9);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color border = Color(0xFFD8E1EC);
  static const Color textPrimary = Color(0xFF10243D);
  static const Color textMuted = Color(0xFF5B7288);
  static const Color disabled = Color(0xFFF2F5F9);

  // ---------- 语义状态色 ----------
  static const Color success = Color(0xFF2FA36B); // 达标绿
  static const Color warning = Color(0xFFE0A020); // 预警黄
  static const Color danger = Color(0xFFD64545); // 超标红
  static const Color offline = Color(0xFF7D8FA3); // 离线灰蓝

  /// 选中的浅色底（列表选中、标签选中）
  static const Color primarySoft = Color(0xFFE8F0FA);
  static const Color accentSoft = Color(0xFFE6F8FD);
  static const Color dangerSoft = Color(0xFFFBECEC);
  static const Color successSoft = Color(0xFFEAF6F0);
  static const Color warningSoft = Color(0xFFFCF4E3);
}

/// 暗色主题配色：夜间巡检 / 大屏。
class AppDarkColors {
  const AppDarkColors._();

  static const Color background = Color(0xFF061225);
  static const Color surface = Color(0xFF0C1F3B);
  static const Color primary = Color(0xFF4A8FE0); // 提亮值，勿与浅色混用
  static const Color primaryDark = Color(0xFF0E2E56);
  static const Color accent = Color(0xFF55D6FF);
  static const Color textPrimary = Color(0xFFE4EDF8);
  static const Color textMuted = Color(0xFF7E96B8);
  static const Color success = Color(0xFF5FD99B);
  static const Color warning = Color(0xFFE5B345);
  static const Color danger = Color(0xFFE86A6A);
  static const Color offline = Color(0xFF7D8FA3);
  static const Color border = Color(0x334A8FE0); // rgba(74,143,224,0.20)
  static const Color primarySoft = Color(0xFF12305A);
  static const Color accentSoft = Color(0xFF0B3348);
}
