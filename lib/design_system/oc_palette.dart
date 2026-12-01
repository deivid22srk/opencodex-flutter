/// Design tokens: color palette of OpenCodex Flutter.
///
/// The identity is an original blend inspired by calm, warm desktop coding
/// tools: a "warm charcoal" dark surface family with a terracotta "ember"
/// accent, a warm paper light theme and a pure black AMOLED variant.
///
/// All values are hand-picked tokens (no assets are copied from any product).
library;

import 'package:material_ui/material_ui.dart';

/// Semantic color slots used across the app. Registered as a ThemeExtension
/// so widgets can access it via `context.oc`.
@immutable
class OcColors extends ThemeExtension<OcColors> {
  const OcColors({
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceOverlay,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentHover,
    required this.onAccent,
    required this.accentContainer,
    required this.onAccentContainer,
    required this.success,
    required this.danger,
    required this.warning,
    required this.info,
    required this.codeBackground,
    required this.diffAdd,
    required this.diffRemove,
    required this.userBubble,
    required this.dotGrid,
  });

  final Color background;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceOverlay;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentHover;
  final Color onAccent;
  final Color accentContainer;
  final Color onAccentContainer;
  final Color success;
  final Color danger;
  final Color warning;
  final Color info;
  final Color codeBackground;
  final Color diffAdd;
  final Color diffRemove;
  final Color userBubble;
  final Color dotGrid;

  Brightness get brightness =>
      textPrimary.computeLuminance() > 0.5 ? Brightness.dark : Brightness.light;

  @override
  OcColors copyWith({Color? accent, Color? accentHover}) => OcColors(
    background: background,
    surface: surface,
    surfaceHigh: surfaceHigh,
    surfaceOverlay: surfaceOverlay,
    border: border,
    borderStrong: borderStrong,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    textTertiary: textTertiary,
    accent: accent ?? this.accent,
    accentHover: accentHover ?? this.accentHover,
    onAccent: onAccent,
    accentContainer: accentContainer,
    onAccentContainer: onAccentContainer,
    success: success,
    danger: danger,
    warning: warning,
    info: info,
    codeBackground: codeBackground,
    diffAdd: diffAdd,
    diffRemove: diffRemove,
    userBubble: userBubble,
    dotGrid: dotGrid,
  );

  @override
  OcColors lerp(covariant ThemeExtension<OcColors>? other, double t) {
    if (other is! OcColors) return this;
    // Real per-slot interpolation so theme transitions fade instead of snap
    // at t == 0.5.
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return OcColors(
      background: l(background, other.background),
      surface: l(surface, other.surface),
      surfaceHigh: l(surfaceHigh, other.surfaceHigh),
      surfaceOverlay: l(surfaceOverlay, other.surfaceOverlay),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textTertiary: l(textTertiary, other.textTertiary),
      accent: l(accent, other.accent),
      accentHover: l(accentHover, other.accentHover),
      onAccent: l(onAccent, other.onAccent),
      accentContainer: l(accentContainer, other.accentContainer),
      onAccentContainer: l(onAccentContainer, other.onAccentContainer),
      success: l(success, other.success),
      danger: l(danger, other.danger),
      warning: l(warning, other.warning),
      info: l(info, other.info),
      codeBackground: l(codeBackground, other.codeBackground),
      diffAdd: l(diffAdd, other.diffAdd),
      diffRemove: l(diffRemove, other.diffRemove),
      userBubble: l(userBubble, other.userBubble),
      dotGrid: l(dotGrid, other.dotGrid),
    );
  }
}

/// The default "ember" terracotta accent.
const Color ocEmber = Color(0xFFE07856);

/// Selectable accent colors (Settings > Appearance).
const List<(String, Color)> ocAccentChoices = [
  ('Ember', ocEmber),
  ('Terracotta', Color(0xFFC25E3A)),
  ('Verdigris', Color(0xFF4FA095)),
  ('Indigo', Color(0xFF7A7FDB)),
  ('Rose', Color(0xFFD16A88)),
  ('Amber', Color(0xFFD9A045)),
  ('Moss', Color(0xFF7FA97E)),
];

/// Warm charcoal (default dark theme).
///
/// Text colors meet WCAG AA (≥ 4.5:1) on every surface they are used on:
/// background / surface / surfaceHigh / surfaceOverlay (see docs/ui-ux/
/// design-system.md for the measured ratios).
const OcColors ocDarkColors = OcColors(
  background: Color(0xFF171412),
  surface: Color(0xFF1E1B18),
  surfaceHigh: Color(0xFF262220),
  surfaceOverlay: Color(0xFF2C2824),
  border: Color(0xFF2E2925),
  borderStrong: Color(0xFF3C352E),
  textPrimary: Color(0xFFEFE9E3),
  textSecondary: Color(0xFFB4AA9F),
  textTertiary: Color(0xFF978D84),
  accent: ocEmber,
  accentHover: Color(0xFFEC8D6E),
  onAccent: Color(0xFF1C110B),
  accentContainer: Color(0xFF3A2620),
  onAccentContainer: Color(0xFFF4CDBB),
  success: Color(0xFF7BC47F),
  danger: Color(0xFFE5675F),
  warning: Color(0xFFD9A662),
  info: Color(0xFF79B8F1),
  codeBackground: Color(0xFF14110F),
  diffAdd: Color(0xFF3D6B44),
  diffRemove: Color(0xFF7C3B36),
  userBubble: Color(0xFF262220),
  dotGrid: Color(0xFF211E1B),
);

/// Warm paper (light theme).
///
/// The accent was deepened (`#C05B36` → `#AD4C2C`) and the tertiary text
/// darkened so both pass WCAG AA on background, surface and surfaceHigh.
const OcColors ocLightColors = OcColors(
  background: Color(0xFFF7F4EF),
  surface: Color(0xFFFEFCFA),
  surfaceHigh: Color(0xFFF1EDE6),
  surfaceOverlay: Color(0xFFE9E4DB),
  border: Color(0xFFE3DDD3),
  borderStrong: Color(0xFFCFC8BC),
  textPrimary: Color(0xFF221F1B),
  textSecondary: Color(0xFF6C665D),
  textTertiary: Color(0xFF6B635A),
  accent: Color(0xFFAD4C2C),
  accentHover: Color(0xFF933F22),
  onAccent: Color(0xFFFFF6F2),
  accentContainer: Color(0xFFF7DDD1),
  onAccentContainer: Color(0xFF5C2A17),
  success: Color(0xFF2E7636),
  danger: Color(0xFFC0392F),
  warning: Color(0xFF8A6119),
  info: Color(0xFF2F6DA8),
  codeBackground: Color(0xFFF2EFE9),
  diffAdd: Color(0xFFCFE8CF),
  diffRemove: Color(0xFFF3CFCB),
  userBubble: Color(0xFFF1EDE6),
  dotGrid: Color(0xFFEAE5DC),
);

/// Pure black AMOLED variant.
const OcColors ocAmoledColors = OcColors(
  background: Color(0xFF000000),
  surface: Color(0xFF0B0A09),
  surfaceHigh: Color(0xFF151311),
  surfaceOverlay: Color(0xFF1C1917),
  border: Color(0xFF211E1B),
  borderStrong: Color(0xFF2E2A26),
  textPrimary: Color(0xFFEFE9E3),
  textSecondary: Color(0xFFB0A69B),
  textTertiary: Color(0xFF8A8078),
  accent: ocEmber,
  accentHover: Color(0xFFEC8D6E),
  onAccent: Color(0xFF1C110B),
  accentContainer: Color(0xFF2E1D17),
  onAccentContainer: Color(0xFFF4CDBB),
  success: Color(0xFF7BC47F),
  danger: Color(0xFFE5675F),
  warning: Color(0xFFD9A662),
  info: Color(0xFF79B8F1),
  codeBackground: Color(0xFF070605),
  diffAdd: Color(0xFF2E5234),
  diffRemove: Color(0xFF6B322D),
  userBubble: Color(0xFF151311),
  dotGrid: Color(0xFF0E0C0B),
);

/// Applies the user-selected accent on top of a base palette.
OcColors ocWithAccent(OcColors base, Color accent) {
  final Color hover = Color.lerp(accent, Colors.white, 0.14)!;
  final Color container = Color.alphaBlend(
    accent.withValues(alpha: 0.22),
    base.surface,
  );
  final Color onContainer = base.brightness == Brightness.dark
      ? Color.lerp(accent, Colors.white, 0.55)!
      : Color.lerp(accent, Colors.black, 0.55)!;
  return OcColors(
    background: base.background,
    surface: base.surface,
    surfaceHigh: base.surfaceHigh,
    surfaceOverlay: base.surfaceOverlay,
    border: base.border,
    borderStrong: base.borderStrong,
    textPrimary: base.textPrimary,
    textSecondary: base.textSecondary,
    textTertiary: base.textTertiary,
    accent: accent,
    accentHover: hover,
    onAccent: base.onAccent,
    accentContainer: container,
    onAccentContainer: onContainer,
    success: base.success,
    danger: base.danger,
    warning: base.warning,
    info: base.info,
    codeBackground: base.codeBackground,
    diffAdd: base.diffAdd,
    diffRemove: base.diffRemove,
    userBubble: base.userBubble,
    dotGrid: base.dotGrid,
  );
}
