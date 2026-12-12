import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import '../models/stage.dart';

@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors._(this.brightness);
  final Brightness brightness;
  static const light = AppColors._(Brightness.light);
  static const dark = AppColors._(Brightness.dark);
  bool get isLight => brightness == Brightness.light;
  Color get bg => isLight ? const Color(0xFFF2F2F7) : AppTheme.bg;
  Color get surface => isLight ? const Color(0xFFFFFFFF) : AppTheme.surface;
  Color get surfaceHi => isLight ? const Color(0xFFE5E5EA) : AppTheme.surfaceHi;
  Color get border => isLight ? const Color(0xFFD8D8DF) : AppTheme.border;
  Color get textPrimary =>
      isLight ? const Color(0xFF1C1C1E) : AppTheme.textPrimary;
  Color get textSecondary =>
      isLight ? const Color(0xFF636366) : AppTheme.textSecondary;
  Color get textTertiary =>
      isLight ? const Color(0xFF68686D) : AppTheme.textTertiary;
  Color get accent => isLight ? const Color(0xFFD52820) : AppTheme.accent;
  Color get blue => isLight ? const Color(0xFF0066CC) : AppTheme.blue;
  Color get green => isLight ? const Color(0xFF167131) : AppTheme.green;
  Color get orange => isLight ? const Color(0xFF984F00) : AppTheme.orange;
  Color get yellow => isLight ? const Color(0xFF805600) : AppTheme.yellow;
  Color get purple => isLight ? const Color(0xFF8944AB) : AppTheme.purple;
  Color get gray => isLight ? const Color(0xFF636366) : AppTheme.gray;
  Color get nevColor => isLight ? const Color(0xFF167131) : AppTheme.nevColor;
  Color get hybridColor =>
      isLight ? const Color(0xFF0066CC) : AppTheme.hybridColor;
  Color get iceColor => isLight ? const Color(0xFFC10015) : AppTheme.iceColor;
  Color get unknownEnergyColor =>
      isLight ? const Color(0xFF636366) : AppTheme.unknownEnergyColor;
  Color get imageBg => isLight ? const Color(0xFFECEEF2) : AppTheme.imageBg;
  Color get presale =>
      isLight ? const Color(0xFFC50D40) : const Color(0xFFFF375F);
  Color get surfaceMuted =>
      isLight ? const Color(0xFFEBEBF0) : const Color(0xFF292929);

  Color get placeholderFg => isLight ? textSecondary : Colors.white70;
  Color get placeholderMuted => isLight ? textTertiary : Colors.white54;
  BoxShadow? get cardShadow => isLight
      ? const BoxShadow(
          color: Color(0x0A000000),
          blurRadius: 12,
          offset: Offset(0, 2),
        )
      : null;

  List<Color> placeholderGradient(String seed) {
    if (!isLight) return AppTheme.placeholderGradient(seed);
    const gradients = [
      [Color(0xFFE6EAF5), Color(0xFFD7DDF0)],
      [Color(0xFFDFEEF2), Color(0xFFCEE3E8)],
      [Color(0xFFEEE4F5), Color(0xFFE0D2EC)],
      [Color(0xFFF4EAE0), Color(0xFFE8DACB)],
    ];
    return gradients[seed.hashCode.abs() % gradients.length];
  }

  SystemUiOverlayStyle get overlay =>
      (isLight ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: bg,
            systemNavigationBarIconBrightness: isLight
                ? Brightness.dark
                : Brightness.light,
          );
  @override
  AppColors copyWith({Brightness? brightness}) =>
      AppColors._(brightness ?? this.brightness);
  @override
  AppColors lerp(AppColors? other, double t) => t < .5 ? this : other ?? this;
  Color stageColor(String? stage) => switch (stage) {
    LaunchStages.miit => gray,
    LaunchStages.officialImages => purple,
    LaunchStages.teaser => blue,
    LaunchStages.launchEvent => orange,
    LaunchStages.presale => presale,
    LaunchStages.listed => blue,
    LaunchStages.onSale => green,
    _ => gray,
  };
}

extension AppColorsBuildContext on BuildContext {
  AppColors get colors =>
      Theme.of(this).extension<AppColors>() ?? AppColors.dark;
}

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

  static ThemeData light({String? fontFamily}) =>
      _build(AppColors.light, fontFamily);
  static ThemeData dark({String? fontFamily}) =>
      _build(AppColors.dark, fontFamily);
  static ThemeData _build(AppColors c, String? fontFamily) {
    final family = fontFamily;
    // 显式 TextStyle 不会自动继承 ThemeData.fontFamily（如 AppBar 标题、
    // Chip 标签是直接包在 DefaultTextStyle 里的），这里统一补上字体族与回退，
    // 否则测试（未加载默认字体）或换字体族时会出现方块字。
    final fallback = family == null ? null : <String>[family];
    TextStyle? fam(TextStyle? s) =>
        s?.copyWith(fontFamily: family, fontFamilyFallback: fallback);

    final base = ThemeData(
      useMaterial3: true,
      extensions: [c],
      brightness: c.brightness,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: c.bg,
      canvasColor: c.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: c.accent,
        brightness: c.brightness,
        primary: c.accent,
        secondary: c.blue,
        surface: c.surface,
        onSurface: c.textPrimary,
        onPrimary: Colors.white,
        error: const Color(0xFFFF453A),
      ),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        systemOverlayStyle: c.overlay,
        backgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: fam(
          TextStyle(
            color: c.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        iconTheme: IconThemeData(color: c.textPrimary),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 0.5),
      textTheme: TextTheme(
        bodyMedium: TextStyle(color: c.textPrimary, fontSize: 14),
        bodySmall: TextStyle(color: c.textSecondary, fontSize: 12),
      ),
    );
    return base.copyWith(
      // 让所有主题文本样式都带上中文字体回退
      textTheme: base.textTheme.apply(fontFamilyFallback: fallback),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamilyFallback: fallback,
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: c.surfaceHi,
        selectedColor: c.accent.withValues(alpha: 0.24),
        labelStyle: fam(TextStyle(color: c.textSecondary, fontSize: 12.5)),
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface,
        hintStyle: fam(TextStyle(color: c.textTertiary, fontSize: 14)),
        labelStyle: fam(TextStyle(color: c.textSecondary, fontSize: 14)),
        helperStyle: fam(TextStyle(color: c.textTertiary, fontSize: 11.5)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.accent, width: 1.2),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppTheme.surfaceHi,
        contentTextStyle: fam(
          const TextStyle(color: Colors.white, fontSize: 14),
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : c.textSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? c.green : c.surfaceHi,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: c.surface),
      dialogTheme: DialogThemeData(backgroundColor: c.surface),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          selectedBackgroundColor: c.surfaceHi,
          selectedForegroundColor: c.textPrimary,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.accent),
    );
  }
}
