import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_colors.dart';
import 'app_fonts.dart';

/// Material 3 主题：莱茵蓝 × 冰川青。
///
/// 约定：圆角统一 3px（卡片 / 按钮 / 输入框），胶囊徽章 100px。
class AppTheme {
  const AppTheme._();

  static const double radius = 3;
  static const BorderRadius borderRadius = BorderRadius.all(
    Radius.circular(radius),
  );

  static ThemeData light() {
    const _Palette p = _Palette(
      brightness: Brightness.light,
      primary: AppColors.primary,
      primaryContainer: AppColors.primarySoft,
      onPrimaryContainer: AppColors.primaryDark,
      accent: AppColors.accent,
      accentContainer: AppColors.accentSoft,
      background: AppColors.background,
      surface: AppColors.surface,
      border: AppColors.border,
      textPrimary: AppColors.textPrimary,
      textMuted: AppColors.textMuted,
      danger: AppColors.danger,
      dangerContainer: AppColors.dangerSoft,
      success: AppColors.success,
      appBarBackground: AppColors.primary,
      appBarForeground: Colors.white,
    );
    return _build(p);
  }

  static ThemeData dark() {
    const _Palette p = _Palette(
      brightness: Brightness.dark,
      primary: AppDarkColors.primary,
      primaryContainer: AppDarkColors.primarySoft,
      onPrimaryContainer: AppDarkColors.textPrimary,
      accent: AppDarkColors.accent,
      accentContainer: AppDarkColors.accentSoft,
      background: AppDarkColors.background,
      surface: AppDarkColors.surface,
      border: AppDarkColors.border,
      textPrimary: AppDarkColors.textPrimary,
      textMuted: AppDarkColors.textMuted,
      danger: AppDarkColors.danger,
      dangerContainer: Color(0xFF3A1A22),
      success: AppDarkColors.success,
      appBarBackground: AppDarkColors.surface,
      appBarForeground: AppDarkColors.textPrimary,
    );
    return _build(p);
  }

  static ThemeData _build(_Palette p) {
    final bool isLight = p.brightness == Brightness.light;

    final ColorScheme scheme = ColorScheme(
      brightness: p.brightness,
      primary: p.primary,
      onPrimary: isLight ? Colors.white : const Color(0xFF04162B),
      primaryContainer: p.primaryContainer,
      onPrimaryContainer: p.onPrimaryContainer,
      secondary: p.accent,
      onSecondary: const Color(0xFF06283A),
      secondaryContainer: p.accentContainer,
      onSecondaryContainer: isLight ? AppColors.primaryDark : p.textPrimary,
      tertiary: p.success,
      onTertiary: Colors.white,
      error: p.danger,
      onError: Colors.white,
      errorContainer: p.dangerContainer,
      onErrorContainer: p.danger,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textMuted,
      surfaceContainerLowest: p.surface,
      surfaceContainerLow: p.background,
      surfaceContainer: p.background,
      surfaceContainerHigh: p.background,
      surfaceContainerHighest: p.background,
      outline: p.border,
      outlineVariant: p.border,
      shadow: const Color(0x1A0E2E56),
      scrim: const Color(0x66102030),
      inverseSurface: p.textPrimary,
      onInverseSurface: p.surface,
      inversePrimary: p.accent,
    );

    final TextTheme textTheme = _textTheme(p);

    return ThemeData(
      useMaterial3: true,
      brightness: p.brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.background,
      canvasColor: p.background,
      dividerColor: p.border,
      fontFamilyFallback: AppFonts.sansFallback,
      textTheme: textTheme,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,

      appBarTheme: AppBarTheme(
        backgroundColor: p.appBarBackground,
        foregroundColor: p.appBarForeground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: textTheme.titleMedium!.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: p.appBarForeground,
        ),
        iconTheme: IconThemeData(color: p.appBarForeground, size: 22),
        actionsIconTheme: IconThemeData(color: p.appBarForeground, size: 22),
        systemOverlayStyle: isLight
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),

      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: borderRadius,
          side: BorderSide(color: p.border),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight ? p.surface : p.background,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        hintStyle: textTheme.bodyMedium!.copyWith(color: p.textMuted),
        labelStyle: textTheme.bodyMedium!.copyWith(color: p.textMuted),
        floatingLabelStyle: textTheme.bodyMedium!.copyWith(color: p.primary),
        prefixIconColor: p.textMuted,
        suffixIconColor: p.textMuted,
        prefixIconConstraints: const BoxConstraints(minWidth: 44),
        border: _inputBorder(p.border),
        enabledBorder: _inputBorder(p.border),
        focusedBorder: _inputBorder(p.primary, width: 1.4),
        errorBorder: _inputBorder(p.danger),
        focusedErrorBorder: _inputBorder(p.danger, width: 1.4),
        disabledBorder: _inputBorder(p.border),
        errorStyle: textTheme.bodySmall!.copyWith(color: p.danger),
        errorMaxLines: 2,
      ),

      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: isLight
              ? AppColors.border
              : const Color(0xFF16304F),
          disabledForegroundColor: isLight
              ? AppColors.textMuted
              : AppDarkColors.textMuted,
          elevation: 0,
          minimumSize: const Size.fromHeight(46),
          textStyle: textTheme.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: borderRadius),
        ),
      ),

      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.primary,
          side: BorderSide(color: p.border),
          minimumSize: const Size.fromHeight(46),
          textStyle: textTheme.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: borderRadius),
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.primary,
          textStyle: textTheme.labelMedium,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: const RoundedRectangleBorder(borderRadius: borderRadius),
        ),
      ),

      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith<Color?>(
          (Set<WidgetState> states) =>
              states.contains(WidgetState.selected) ? p.primary : null,
        ),
        checkColor: const WidgetStatePropertyAll<Color>(Colors.white),
        side: BorderSide(color: p.border, width: 1.2),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
        ),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),

      dividerTheme: DividerThemeData(
        color: p.border,
        thickness: 0.8,
        space: 0.8,
      ),

      snackBarTheme: SnackBarThemeData(
        backgroundColor: isLight ? AppColors.textPrimary : p.surface,
        contentTextStyle: textTheme.bodyMedium!.copyWith(
          color: isLight ? Colors.white : p.textPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        insetPadding: const EdgeInsets.all(16),
        shape: const RoundedRectangleBorder(borderRadius: borderRadius),
        elevation: 0,
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(color: p.border),
        ),
        titleTextStyle: textTheme.titleMedium,
        contentTextStyle: textTheme.bodyMedium!.copyWith(color: p.textMuted),
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: p.surface,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
        ),
      ),

      listTileTheme: ListTileThemeData(
        iconColor: p.textMuted,
        textColor: p.textPrimary,
        titleTextStyle: textTheme.bodyLarge,
        subtitleTextStyle: textTheme.bodySmall,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        minTileHeight: 52,
      ),

      chipTheme: ChipThemeData(
        backgroundColor: p.background,
        selectedColor: p.primaryContainer,
        side: BorderSide(color: p.border),
        labelStyle: textTheme.labelMedium!,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),

      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: p.accent,
        linearTrackColor: p.border,
        circularTrackColor: Colors.transparent,
      ),

      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: isLight ? AppColors.textPrimary : p.surface,
          borderRadius: borderRadius,
        ),
        textStyle: textTheme.bodySmall!.copyWith(color: Colors.white),
      ),

      // 页面转场向 iOS / 微信靠拢：横向滑入 + 右滑返回
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        },
      ),
    );
  }

  static OutlineInputBorder _inputBorder(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: color, width: width),
    );
  }

  static TextTheme _textTheme(_Palette p) {
    final Color text = p.textPrimary;
    final Color muted = p.textMuted;
    const List<FontFeature> tabular = AppTextStyles.tabular;

    return TextTheme(
      displayLarge: TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w600,
        height: 1.15,
        letterSpacing: -0.5,
        color: text,
        fontFeatures: tabular,
      ),
      displayMedium: TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: -0.3,
        color: text,
        fontFeatures: tabular,
      ),
      displaySmall: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: text,
        fontFeatures: tabular,
      ),
      headlineMedium: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: text,
      ),
      headlineSmall: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: text,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: text,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: text,
      ),
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: text,
      ),
      bodyLarge: TextStyle(fontSize: 15, height: 1.5, color: text),
      bodyMedium: TextStyle(fontSize: 14, height: 1.5, color: text),
      bodySmall: TextStyle(fontSize: 12, height: 1.45, color: muted),
      labelLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: text,
      ),
      labelMedium: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: text,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        height: 1.2,
        color: muted,
        letterSpacing: 0.2,
      ),
    );
  }
}

class _Palette {
  const _Palette({
    required this.brightness,
    required this.primary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.accent,
    required this.accentContainer,
    required this.background,
    required this.surface,
    required this.border,
    required this.textPrimary,
    required this.textMuted,
    required this.danger,
    required this.dangerContainer,
    required this.success,
    required this.appBarBackground,
    required this.appBarForeground,
  });

  final Brightness brightness;
  final Color primary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color accent;
  final Color accentContainer;
  final Color background;
  final Color surface;
  final Color border;
  final Color textPrimary;
  final Color textMuted;
  final Color danger;
  final Color dangerContainer;
  final Color success;
  final Color appBarBackground;
  final Color appBarForeground;
}
