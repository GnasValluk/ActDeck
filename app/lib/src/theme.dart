import 'package:flutter/material.dart';

/// Visual language for ActDeck: a dark stage console with a warm accent.
class ActDeckTheme {
  static const background = Color(0xFF080D18);
  static const panel = Color(0xFF0F1726);
  static const surface = Color(0xFF151F31);
  static const surfaceHigh = Color(0xFF1B2940);
  static const border = Color(0xFF24324A);
  static const accent = Color(0xFFF97316);
  static const accentSoft = Color(0x33F97316);
  static const text = Color(0xFFE7EDF7);
  static const muted = Color(0xFF8FA0B8);
  static const green = Color(0xFF22C55E);
  static const red = Color(0xFFEF4444);
  static const blue = Color(0xFF38BDF8);
  static const yellow = Color(0xFFFACC15);

  static ThemeData dark() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          surface: panel,
        ).copyWith(
          primary: accent,
          secondary: blue,
          error: red,
          surface: panel,
          onSurface: text,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: panel,
      dividerColor: border,
      splashFactory: InkSparkle.splashFactory,
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          color: text,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
        ),
        headlineSmall: TextStyle(
          color: text,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        titleMedium: TextStyle(
          color: text,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        bodyMedium: TextStyle(color: text, fontSize: 13),
        bodySmall: TextStyle(color: muted, fontSize: 12),
        labelSmall: TextStyle(
          color: muted,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
      iconTheme: const IconThemeData(color: muted, size: 20),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: surfaceHigh,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border),
        ),
        textStyle: const TextStyle(color: text, fontSize: 12),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(border),
        radius: const Radius.circular(8),
        thickness: WidgetStateProperty.all(5),
      ),
    );
  }

  /// Parse `#RRGGBB` / `#AARRGGBB` colors coming from the Rust model.
  static Color parse(String? value, {Color fallback = accent}) {
    if (value == null) return fallback;
    final cleaned = value.trim().replaceFirst('#', '');
    final parsed = int.tryParse(cleaned, radix: 16);
    if (parsed == null) return fallback;
    if (cleaned.length == 6) return Color(0xFF000000 | parsed);
    if (cleaned.length == 8) return Color(parsed);
    return fallback;
  }
}
