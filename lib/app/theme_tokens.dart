import 'package:flutter/material.dart';

/// 集中式间距设计令牌（禁止在页面与组件中散落裸数值）。
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double section = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

/// 集中式圆角设计令牌。
abstract final class AppRadii {
  static const double sm = 8;
  static const double badge = 10;
  static const double md = 12;
  static const double lg = 16;
}

/// 响应式断点与内容宽度上限令牌。
abstract final class AppBreakpoints {
  static const double compactInfoRow = 460;
  static const double rail = 640;
  static const double maxContentWidth = 880;
}

/// 布局尺寸与分隔线令牌。
abstract final class AppLayout {
  static const double hairline = 1;
  static const double infoLabelWidth = 112;
  static const double overrideBadgeMaxWidth = 220;
  static const double overrideDialogMaxWidth = 480;
  static const double overrideDialogMaxHeightFactor = 0.75;
}

/// 预设主题色令牌（全仓唯一色值定义源）。
enum AppAccentPreset {
  indigo('indigo', '靛蓝', Color(0xFF3F51B5)),
  teal('teal', '青碧', Color(0xFF00796B)),
  amber('amber', '琥珀', Color(0xFFB45309)),
  rose('rose', '绯红', Color(0xFFBE123C));

  const AppAccentPreset(this.id, this.label, this.seedColor);

  final String id;
  final String label;
  final Color seedColor;

  static AppAccentPreset fromId(String? raw) {
    for (final preset in values) {
      if (preset.id == raw) return preset;
    }
    return AppAccentPreset.indigo;
  }
}

final Map<(Brightness, AppAccentPreset), ThemeData> _themeCache = {};

/// 构建并缓存 Material 3 跨端浅/深色主题。
ThemeData buildAppTheme({
  required Brightness brightness,
  required AppAccentPreset accent,
}) {
  return _themeCache.putIfAbsent((brightness, accent), () {
    final scheme = ColorScheme.fromSeed(
      seedColor: accent.seedColor,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.sm),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        labelType: NavigationRailLabelType.all,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
      ),
    );
  });
}
