import 'package:flutter/material.dart';

import '../models/stage.dart';

/// 全局配色：iOS 深色风格（系统级灰阶 + Apple 红）。
/// 大圆角（22–28）、充足留白、无边框线网格。
class AppTheme {
  AppTheme._();

  /// 系统背景（iOS systemBackground 深色）。
  static const bg = Color(0xFF000000);

  /// 卡片/分组背景（iOS secondarySystemBackground 深色）。
  static const surface = Color(0xFF1C1C1E);

  /// 更高一级填充（选中圆底、输入框底等）。
  static const surfaceHi = Color(0xFF2C2C2E);

  /// 分隔线/边框（iOS separator 深色）。
  static const border = Color(0xFF38383A);

  static const textPrimary = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFF8E8E93);
  static const textTertiary = Color(0xFF6E6E73);

  /// Apple 红：日历"今天"实心圆、主强调色。
  static const accent = Color(0xFFFF3B30);

  /// iOS 系统蓝（链接/次要强调）。
  static const blue = Color(0xFF0A84FF);
  static const green = Color(0xFF30D158);
  static const orange = Color(0xFFFF9F0A);
  static const yellow = Color(0xFFFFD60A);
  static const purple = Color(0xFFBF5AF2);
  static const gray = Color(0xFF8E8E93);

  /// 纯电徽标：iOS 绿。
  static const nevColor = Color(0xFF30D158);

  /// 混动徽标：iOS 蓝。
  static const hybridColor = Color(0xFF0A84FF);

  /// 燃油徽标：红色；待确认由中性灰单独表示。
  static const iceColor = Color(0xFFFF453A); // iOS red
  static const unknownEnergyColor = Color(0xFF8E8E93);

  /// 深色车图底，与整车图自然融合，避免浅色留白形成白边。
  static const imageBg = Color(0xFF151517);

  /// 阶段徽标颜色（iOS 系统色）。
  static Color stageColor(String? stage) => switch (stage) {
    LaunchStages.miit => gray,
    LaunchStages.officialImages => purple,
    LaunchStages.teaser => blue,
    LaunchStages.launchEvent => orange,
    LaunchStages.presale => const Color(0xFFFF375F),
    LaunchStages.listed => blue,
    LaunchStages.onSale => green,
    _ => gray,
  };

  /// 无图占位的渐变色对（按车 id 散列选取；深色系、低饱和）。
  static const _placeholderGradients = <List<Color>>[
    [Color(0xFF3A3D66), Color(0xFF23243C)],
    [Color(0xFF1F4A5C), Color(0xFF12262E)],
    [Color(0xFF4A2C5E), Color(0xFF261631)],
    [Color(0xFF54341F), Color(0xFF2B1B10)],
  ];

  static List<Color> placeholderGradient(String seed) {
    final i = seed.hashCode.abs() % _placeholderGradients.length;
    return _placeholderGradients[i];
  }

  static ThemeData dark({String? fontFamily}) {
    final family = fontFamily;
    // 显式 TextStyle 不会自动继承 ThemeData.fontFamily（如 AppBar 标题、
    // Chip 标签是直接包在 DefaultTextStyle 里的），这里统一补上字体族与回退，
    // 否则测试（未加载默认字体）或换字体族时会出现方块字。
    final fallback = family == null ? null : <String>[family];
    TextStyle? fam(TextStyle? s) =>
        s?.copyWith(fontFamily: family, fontFamilyFallback: fallback);

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        secondary: blue,
        surface: surface,
        onSurface: textPrimary,
        onPrimary: Colors.white,
        error: Color(0xFFFF453A),
      ),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: fam(
          const TextStyle(
            color: textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        iconTheme: const IconThemeData(color: textPrimary),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 0.5),
      textTheme: const TextTheme(
        bodyMedium: TextStyle(color: textPrimary, fontSize: 14),
        bodySmall: TextStyle(color: textSecondary, fontSize: 12),
      ),
    );
    return base.copyWith(
      // 让所有主题文本样式都带上中文字体回退
      textTheme: base.textTheme.apply(fontFamilyFallback: fallback),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamilyFallback: fallback,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: surfaceHi,
        selectedColor: accent.withValues(alpha: 0.24),
        labelStyle: fam(const TextStyle(color: textSecondary, fontSize: 12.5)),
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: fam(const TextStyle(color: textTertiary, fontSize: 14)),
        labelStyle: fam(const TextStyle(color: textSecondary, fontSize: 14)),
        helperStyle: fam(const TextStyle(color: textTertiary, fontSize: 11.5)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: accent, width: 1.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceHi,
        contentTextStyle: fam(
          const TextStyle(color: textPrimary, fontSize: 14),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? green : surfaceHi,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: accent),
    );
  }
}
