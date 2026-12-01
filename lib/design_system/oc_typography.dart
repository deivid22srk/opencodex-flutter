/// Typography scale of OpenCodex Flutter.
///
/// UI: Inter (sans). Code/diff/terminal: JetBrains Mono. Loaded via
/// google_fonts with graceful fallback to platform fonts when offline.
library;

import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import 'oc_palette.dart';

class OcType {
  OcType._();

  static const double _uiLineHeight = 1.42;
  static const double _monoLineHeight = 1.45;

  static TextTheme textTheme(Brightness brightness) {
    // Derived from the palette so text colors can never drift away from the
    // WCAG-verified tokens in oc_palette.dart.
    final OcColors base = brightness == Brightness.dark
        ? ocDarkColors
        : ocLightColors;
    final Color primary = base.textPrimary;
    final Color secondary = base.textSecondary;
    final Color accent = base.accent;

    return TextTheme(
      displayLarge: _ui(44, FontWeight.w600, primary, 1.15, -1.0),
      displayMedium: _ui(36, FontWeight.w600, primary, 1.2, -0.75),
      displaySmall: _ui(30, FontWeight.w600, primary, 1.22, -0.5),
      headlineLarge: _ui(26, FontWeight.w600, primary, 1.25, -0.4),
      headlineMedium: _ui(22, FontWeight.w600, primary, 1.28, -0.3),
      headlineSmall: _ui(19, FontWeight.w600, primary, 1.32, -0.2),
      titleLarge: _ui(17, FontWeight.w600, primary, 1.35, -0.15),
      titleMedium: _ui(15.5, FontWeight.w600, primary, 1.38, -0.1),
      titleSmall: _ui(13.5, FontWeight.w600, secondary, 1.4, -0.05),
      bodyLarge: _ui(15.5, FontWeight.w400, primary, _uiLineHeight, 0),
      bodyMedium: _ui(14.5, FontWeight.w400, primary, _uiLineHeight, 0),
      bodySmall: _ui(12.5, FontWeight.w400, secondary, 1.36, 0.05),
      labelLarge: _ui(14, FontWeight.w600, primary, 1.3, 0.1),
      labelMedium: _ui(12, FontWeight.w600, secondary, 1.3, 0.2),
      labelSmall: _ui(10.5, FontWeight.w600, accent, 1.2, 0.4),
    );
  }

  static TextStyle _ui(
    double size,
    FontWeight weight,
    Color color,
    double height,
    double letterSpacing,
  ) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  /// Mono styles for code blocks, diffs and the terminal.
  static TextStyle mono({
    required Brightness brightness,
    double size = 13,
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
  }) {
    final Color fallback = brightness == Brightness.dark
        ? const Color(0xFFE4DCD3)
        : const Color(0xFF2A2723);
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color ?? fallback,
      height: height ?? _monoLineHeight,
      letterSpacing: 0,
    );
  }

  /// Monospace chip used for inline code and file path mentions.
  static TextStyle monoChip({
    required Brightness brightness,
    double size = 12.5,
    Color? color,
  }) {
    final Color c =
        color ??
        (brightness == Brightness.dark
            ? const Color(0xFFF0B9A2)
            : const Color(0xFF9C4B2B));
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: FontWeight.w500,
      color: c,
      height: 1.3,
    );
  }
}
