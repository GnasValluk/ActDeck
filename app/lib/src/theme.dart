import 'package:flutter/material.dart';

/// ActDeck visual language: a quiet graphite stage console with one warm
/// amber-orange accent. Deliberately flat — solid colors only.
class ActDeckTheme {
  // ---------------------------------------------------------------------------
  // Surfaces
  // ---------------------------------------------------------------------------
  static const background = Color(0xFF0A0B0D);
  static const panel = Color(0xFF101216);
  static const surface = Color(0xFF161A1F);
  static const surfaceHigh = Color(0xFF1D222A);
  static const surfaceHighest = Color(0xFF242A33);
  static const border = Color(0xFF262B33);
  static const borderStrong = Color(0xFF343B46);

  // ---------------------------------------------------------------------------
  // Brand — primary is warm amber-orange ("vàng cam").
  // ---------------------------------------------------------------------------
  static const accent = Color(0xFFF9A524);
  static const accentBright = Color(0xFFFFBE55);
  static const accentDeep = Color(0xFFD9850A);
  static const accentSoft = Color(0x24F9A524);
  static const onAccent = Color(0xFF1A1203);

  // ---------------------------------------------------------------------------
  // Text
  // ---------------------------------------------------------------------------
  static const text = Color(0xFFF3F4F6);
  static const textStrong = Color(0xFFFFFFFF);
  static const muted = Color(0xFF9BA3AF);
  static const faint = Color(0xFF7B8492);

  // ---------------------------------------------------------------------------
  // Feedback
  // ---------------------------------------------------------------------------
  static const green = Color(0xFF3FCF8E);
  static const red = Color(0xFFF05D5D);
  static const blue = Color(0xFF5AA9FF);
  static const yellow = Color(0xFFF2C94C);
  static const purple = Color(0xFFB49BFF);
  static const successSurface = Color(0xFF0E2A1E);
  static const errorSurface = Color(0xFF2B1517);
  static const warningSurface = Color(0xFF32260D);

  // ---------------------------------------------------------------------------
  // Shape & motion tokens
  // ---------------------------------------------------------------------------
  static const radiusSm = 8.0;
  static const radius = 12.0;
  static const radiusLg = 16.0;

  static const fast = Duration(milliseconds: 140);
  static const medium = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 360);
  static const curve = Curves.easeOutCubic;
  static const curveSmooth = Curves.easeInOutCubic;

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: accentSoft,
      onPrimaryContainer: accentBright,
      secondary: accentBright,
      onSecondary: onAccent,
      secondaryContainer: surfaceHigh,
      onSecondaryContainer: text,
      surface: panel,
      onSurface: text,
      surfaceContainerHighest: surfaceHigh,
      onSurfaceVariant: muted,
      error: red,
      onError: Colors.white,
      outline: border,
      outlineVariant: borderStrong,
      shadow: Color(0x99000000),
      scrim: Color(0xB3000000),
    );

    const textTheme = TextTheme(
      displaySmall: TextStyle(
        color: textStrong,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        height: 1.1,
      ),
      headlineMedium: TextStyle(
        color: textStrong,
        fontSize: 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      headlineSmall: TextStyle(
        color: text,
        fontSize: 17,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      titleLarge: TextStyle(
        color: text,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: text,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      titleSmall: TextStyle(
        color: text,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: TextStyle(color: text, fontSize: 14, height: 1.45),
      bodyMedium: TextStyle(color: text, fontSize: 12.5, height: 1.45),
      bodySmall: TextStyle(color: muted, fontSize: 11.5, height: 1.4),
      labelLarge: TextStyle(
        color: text,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: TextStyle(
        color: muted,
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
      labelSmall: TextStyle(
        color: muted,
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.1,
      ),
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: panel,
      dividerColor: border,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      textTheme: textTheme,
      iconTheme: const IconThemeData(color: muted, size: 18),
      dividerTheme: const DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: panel,
        surfaceTintColor: Colors.transparent,
        foregroundColor: text,
        elevation: 0,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 420),
        decoration: BoxDecoration(
          color: surfaceHighest,
          borderRadius: BorderRadius.circular(radiusSm),
          border: Border.all(color: borderStrong),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        textStyle: const TextStyle(color: text, fontSize: 11.5),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.hovered) ? borderStrong : border,
        ),
        radius: const Radius.circular(99),
        thickness: const WidgetStatePropertyAll(6),
        crossAxisMargin: 2,
        mainAxisMargin: 2,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) return surfaceHigh;
            if (states.contains(WidgetState.pressed)) return accentDeep;
            if (states.contains(WidgetState.hovered)) return accentBright;
            return accent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.disabled) ? faint : onAccent,
          ),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          shadowColor: const WidgetStatePropertyAll(Colors.transparent),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm + 1),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.1,
            ),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.hovered)) return accentSoft;
            return Colors.transparent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled) ? faint : text,
          ),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          ),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return const BorderSide(color: border);
            }
            if (states.contains(WidgetState.hovered) ||
                states.contains(WidgetState.focused)) {
              return const BorderSide(color: accent);
            }
            return const BorderSide(color: borderStrong);
          }),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm + 1),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.hovered) ? text : muted,
          ),
          overlayColor: const WidgetStatePropertyAll(accentSoft),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm),
            ),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.hovered) ? accent : muted,
          ),
          overlayColor: const WidgetStatePropertyAll(accentSoft),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm),
            ),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: background,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 13,
        ),
        hintStyle: const TextStyle(color: faint, fontSize: 11.5),
        labelStyle: const TextStyle(color: muted, fontSize: 11),
        floatingLabelStyle: const TextStyle(color: accent, fontSize: 10.5),
        helperStyle: const TextStyle(color: faint, fontSize: 10),
        errorStyle: const TextStyle(color: red, fontSize: 10.5),
        prefixIconColor: muted,
        suffixIconColor: muted,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm + 1),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm + 1),
          borderSide: const BorderSide(color: accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm + 1),
          borderSide: const BorderSide(color: red),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm + 1),
          borderSide: const BorderSide(color: red, width: 1.4),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm + 1),
          borderSide: const BorderSide(color: border),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 24,
        shadowColor: const Color(0x99000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: const BorderSide(color: border),
        ),
        titleTextStyle: const TextStyle(
          color: text,
          fontSize: 16,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        contentTextStyle: const TextStyle(
          color: text,
          fontSize: 13,
          height: 1.5,
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surfaceHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shadowColor: const Color(0x99000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: const BorderSide(color: border),
        ),
        textStyle: const TextStyle(color: text, fontSize: 12.5),
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(
            color: muted,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 1,
          ),
        ),
        menuPadding: const EdgeInsets.symmetric(vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: surfaceHigh,
        elevation: 10,
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
        contentTextStyle: const TextStyle(color: text, fontSize: 12),
        actionTextColor: accent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: const BorderSide(color: borderStrong),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: accent,
        inactiveTrackColor: border,
        thumbColor: accentBright,
        overlayColor: accentSoft,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
        tickMarkShape: SliderTickMarkShape.noTickMark,
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return surfaceHigh;
          if (states.contains(WidgetState.selected)) return accent;
          return surfaceHigh;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.transparent;
          return borderStrong;
        }),
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return faint;
          if (states.contains(WidgetState.selected)) return onAccent;
          return muted;
        }),
        overlayColor: const WidgetStatePropertyAll(accentSoft),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(onAccent),
        side: const BorderSide(color: borderStrong, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        visualDensity: VisualDensity.compact,
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : muted,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: accent,
        linearTrackColor: border,
        circularTrackColor: border,
        linearMinHeight: 3,
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(surfaceHigh),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius),
              side: const BorderSide(color: border),
            ),
          ),
        ),
        textStyle: const TextStyle(color: text, fontSize: 12),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
    );

    return base.copyWith(
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: accent,
        selectionColor: Color(0x55F9A524),
        selectionHandleColor: accent,
      ),
      splashColor: accent.withValues(alpha: 0.08),
      highlightColor: Colors.white.withValues(alpha: 0.03),
      hoverColor: Colors.white.withValues(alpha: 0.03),
      focusColor: accentSoft,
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
