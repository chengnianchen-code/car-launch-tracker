import 'package:flutter/material.dart';

import '../models/stage.dart';

/// 全局配色：近黑背景 + 苹果钱包风格的卡片配色。
class AppTheme {
  AppTheme._();

  static const bg = Color(0xFF0B0C0E);
  static const surface = Color(0xFF16181D);
  static const surfaceHi = Color(0xFF1F222A);
  static const border = Color(0x14FFFFFF); // 白 8%
  static const textPrimary = Color(0xFFF2F3F5);
  static const textSecondary = Color(0xFF9AA1AB);
  static const textTertiary = Color(0xFF626A75);

  /// 发布会主色（日历主色点 / 强调色）。
  static const accent = Color(0xFFFFB340);

  /// 预售/上市/开售次色点。
  static const blue = Color(0xFF4E9BFF);

  /// 阶段徽标颜色（iOS 风格）。
  static Color stageColor(String? stage) => switch (stage) {
        LaunchStages.miit => const Color(0xFF98989F),
        LaunchStages.officialImages => const Color(0xFFBF5AF2),
        LaunchStages.teaser => const Color(0xFF64D2FF),
        LaunchStages.launchEvent => const Color(0xFFFF9F0A),
        LaunchStages.presale => const Color(0xFFFF375F),
        LaunchStages.listed => const Color(0xFF0A84FF),
        LaunchStages.onSale => const Color(0xFF30D158),
        _ => const Color(0xFF98989F),
      };

  /// 无图占位的渐变色对（按车 id 散列选取）。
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
        onPrimary: Colors.black,
        error: Color(0xFFFF453A),
      ),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: fam(const TextStyle(
          color: textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        )),
        iconTheme: const IconThemeData(color: textPrimary),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1),
      textTheme: const TextTheme(
        bodyMedium: TextStyle(color: textPrimary, fontSize: 14),
        bodySmall: TextStyle(color: textSecondary, fontSize: 12),
      ),
    );
    return base.copyWith(
      // 让所有主题文本样式都带上中文字体回退
      textTheme: base.textTheme.apply(fontFamilyFallback: fallback),
      primaryTextTheme:
          base.primaryTextTheme.apply(fontFamilyFallback: fallback),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: surface,
        selectedColor: accent.withValues(alpha: 0.22),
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
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accent, width: 1.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceHi,
        contentTextStyle: fam(const TextStyle(color: textPrimary, fontSize: 14)),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.black
              : textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? accent
              : surfaceHi,
        ),
      ),
      progressIndicatorTheme:
          const ProgressIndicatorThemeData(color: accent),
    );
  }
}
