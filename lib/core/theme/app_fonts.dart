import 'package:flutter/material.dart';

/// 字体族与数值排版。
///
/// 当前使用系统字体 + 兜底链，后续把思源系列字体放入 assets 后，
/// 只需在 pubspec 声明并把 [sansFamily] / [serifFamily] 改成对应 family 名。
class AppFonts {
  const AppFonts._();

  static const String? sansFamily = null;

  /// 思源黑体 / 苹方 / 微软雅黑
  static const List<String> sansFallback = <String>[
    'Noto Sans SC',
    'Source Han Sans SC',
    'PingFang SC',
    'Microsoft YaHei',
    'Heiti SC',
    'sans-serif',
  ];

  /// 思源宋体（标题可用）
  static const List<String> serifFallback = <String>[
    'Noto Serif SC',
    'Source Han Serif SC',
    'Songti SC',
    'SimSun',
    'serif',
  ];

  /// 等宽（数值 / 编码 / 报文）
  static const String monoFamily = 'monospace';

  static const List<String> monoFallback = <String>[
    'JetBrains Mono',
    'IBM Plex Mono',
    'Roboto Mono',
    'Menlo',
    'monospace',
  ];
}

/// 复用文本样式：数值一律等宽数字（tabular figures），便于纵向对齐。
class AppTextStyles {
  const AppTextStyles._();

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// 大号数值（看板当前值）
  static TextStyle metric(
    BuildContext context, {
    double fontSize = 34,
    Color? color,
    FontWeight fontWeight = FontWeight.w600,
  }) {
    return TextStyle(
      fontFamily: AppFonts.monoFamily,
      fontFamilyFallback: AppFonts.monoFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: 1.1,
      letterSpacing: -0.5,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      fontFeatures: tabular,
    );
  }

  /// 表格 / 卡片内数值
  static TextStyle numeric(
    BuildContext context, {
    double fontSize = 14,
    Color? color,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      fontFeatures: tabular,
    );
  }

  static const TextStyle mono = TextStyle(
    fontFamily: AppFonts.monoFamily,
    fontFamilyFallback: AppFonts.monoFallback,
    fontFeatures: tabular,
  );

  /// 页面标题（英文/数字用衬线更稳，中文回落黑体）
  static TextStyle pageTitle(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return theme.textTheme.titleLarge!.copyWith(
      fontFamilyFallback: AppFonts.serifFallback,
      fontWeight: FontWeight.w600,
    );
  }
}
