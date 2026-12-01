/// Material 3 theme builders for the OpenCodex design system.
library;

import 'package:material_ui/material_ui.dart';

import 'oc_dimens.dart';
import 'oc_palette.dart';
import 'oc_typography.dart';

enum OcThemeMode { system, dark, light, amoled }

ThemeData buildOcTheme(OcColors c) {
  final Brightness b = c.brightness;
  final TextTheme textTheme = OcType.textTheme(b);
  final ColorScheme scheme = ColorScheme(
    brightness: b,
    primary: c.accent,
    onPrimary: c.onAccent,
    primaryContainer: c.accentContainer,
    onPrimaryContainer: c.onAccentContainer,
    secondary: c.accentHover,
    onSecondary: c.onAccent,
    secondaryContainer: c.accentContainer,
    onSecondaryContainer: c.onAccentContainer,
    tertiary: c.info,
    onTertiary: c.onAccent,
    tertiaryContainer: c.surfaceHigh,
    onTertiaryContainer: c.textPrimary,
    error: c.danger,
    onError: b == Brightness.dark ? const Color(0xFF1C0E0C) : Colors.white,
    errorContainer: Color.alphaBlend(
      c.danger.withValues(alpha: 0.18),
      c.surface,
    ),
    onErrorContainer: c.danger,
    surface: c.background,
    onSurface: c.textPrimary,
    surfaceContainerLowest: c.background,
    surfaceContainerLow: c.background,
    surfaceContainer: c.surface,
    surfaceContainerHigh: c.surfaceHigh,
    surfaceContainerHighest: c.surfaceOverlay,
    onSurfaceVariant: c.textSecondary,
    outline: c.borderStrong,
    outlineVariant: c.border,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: b == Brightness.dark
        ? const Color(0xFFEFE9E3)
        : const Color(0xFF221F1B),
    onInverseSurface: b == Brightness.dark
        ? const Color(0xFF171412)
        : const Color(0xFFF7F4EF),
    inversePrimary: c.accent,
    surfaceTint: Colors.transparent,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: c.background,
    canvasColor: c.background,
    textTheme: textTheme,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.standard,
    // Zoom (M3) on every platform: consistent brand motion; the Cupertino
    // builder moved to cupertino_ui and is not exported by material_ui.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: ZoomPageTransitionsBuilder(),
        TargetPlatform.iOS: ZoomPageTransitionsBuilder(),
        TargetPlatform.macOS: ZoomPageTransitionsBuilder(),
        TargetPlatform.linux: ZoomPageTransitionsBuilder(),
        TargetPlatform.windows: ZoomPageTransitionsBuilder(),
      },
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.background,
      surfaceTintColor: Colors.transparent,
      foregroundColor: c.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge,
      iconTheme: IconThemeData(color: c.textSecondary, size: 22),
    ),
    dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: c.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.lg),
        side: BorderSide(color: c.border),
      ),
      margin: EdgeInsets.zero,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: c.textSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
      visualDensity: const VisualDensity(vertical: -0.5),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.surface,
      hintStyle: textTheme.bodyLarge?.copyWith(color: c.textTertiary),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: OcSpace.lg,
        vertical: OcSpace.md,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
        borderSide: BorderSide(color: c.accent, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
        borderSide: BorderSide(color: c.danger),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: c.onAccent,
        textStyle: textTheme.labelLarge,
        minimumSize: const Size(64, 44),
        padding: const EdgeInsets.symmetric(horizontal: OcSpace.xl),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OcRadius.md),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.textPrimary,
        textStyle: textTheme.labelLarge,
        minimumSize: const Size(64, 44),
        side: BorderSide(color: c.borderStrong),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OcRadius.md),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.accent,
        textStyle: textTheme.labelLarge,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: c.textSecondary,
        minimumSize: const Size(44, 44),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: c.accent,
      foregroundColor: c.onAccent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: c.surfaceHigh,
      selectedColor: c.accentContainer,
      labelStyle: textTheme.labelMedium?.copyWith(color: c.textPrimary),
      side: BorderSide(color: c.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.sm),
      ),
      padding: const EdgeInsets.symmetric(horizontal: OcSpace.sm, vertical: 2),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: c.background,
      indicatorColor: c.accentContainer,
      selectedIconTheme: IconThemeData(color: c.accent, size: 22),
      unselectedIconTheme: IconThemeData(color: c.textTertiary, size: 22),
      selectedLabelTextStyle: textTheme.labelMedium?.copyWith(color: c.accent),
      unselectedLabelTextStyle: textTheme.labelMedium,
      useIndicator: true,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: c.textPrimary,
      unselectedLabelColor: c.textTertiary,
      indicatorColor: c.accent,
      dividerColor: c.border,
      labelStyle: textTheme.labelLarge,
      unselectedLabelStyle: textTheme.labelLarge,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.onAccent : c.textTertiary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.accent : c.surfaceOverlay,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: c.accent,
      thumbColor: c.accent,
      inactiveTrackColor: c.surfaceOverlay,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: c.accent,
      linearTrackColor: c.surfaceOverlay,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? c.accent : Colors.transparent,
      ),
      side: BorderSide(color: c.borderStrong, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.lg),
      ),
      titleTextStyle: textTheme.titleLarge,
      contentTextStyle: textTheme.bodyMedium,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: c.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(OcRadius.sheet),
        ),
      ),
      showDragHandle: true,
      dragHandleColor: c.borderStrong,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surfaceOverlay),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(OcRadius.md),
          ),
        ),
        elevation: const WidgetStatePropertyAll(8),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surfaceOverlay,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
      textStyle: textTheme.bodyMedium,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: c.surfaceOverlay,
        borderRadius: BorderRadius.circular(OcRadius.sm),
        border: Border.all(color: c.border),
      ),
      textStyle: textTheme.bodySmall,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.surfaceOverlay,
      contentTextStyle: textTheme.bodyMedium,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(c.borderStrong),
      thickness: WidgetStatePropertyAll(6),
      radius: const Radius.circular(OcRadius.full),
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      backgroundColor: c.background,
      selectedItemColor: c.accent,
      unselectedItemColor: c.textTertiary,
      type: BottomNavigationBarType.fixed,
    ),
    expansionTileTheme: ExpansionTileThemeData(
      backgroundColor: c.surface,
      collapsedBackgroundColor: c.surface,
      iconColor: c.textSecondary,
      collapsedIconColor: c.textSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
      collapsedShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OcRadius.md),
      ),
    ),
    splashColor: c.accent.withValues(alpha: 0.08),
    highlightColor: c.accent.withValues(alpha: 0.05),
    extensions: <ThemeExtension<dynamic>>[c],
  );
}

/// ThemeExtension accessor: `context.oc` returns the active [OcColors].
extension OcColorsContext on BuildContext {
  OcColors get oc => Theme.of(this).extension<OcColors>()!;
}
