import 'package:material_ui/material_ui.dart';

import 'brand.dart';

/// Quinteca colours used across the app's own screens.
class BrandColors {
  BrandColors._();

  static const Color background = Color(0xFF081A2D);
  static const Color surface = Color(0xFF0E2540);
  static const Color surfaceHigh = Color(0xFF14304F);
  static const Color line = Color(0x1FFFFFFF);
  static const Color text = Colors.white;
  static const Color textSoft = Color(0xB3FFFFFF);
  static const Color textFaint = Color(0x66FFFFFF);
  static const Color onAccent = Color(0xFF04201C);
}

/// One dark Quinteca look for every screen of the app, so it matches the
/// Quint panel and never flashes white between screens.
ThemeData buildTheme(Brightness _) {
  final base = ColorScheme.fromSeed(
    seedColor: Brand.accent,
    brightness: Brightness.dark,
  );
  final scheme = base.copyWith(
    primary: Brand.accent,
    onPrimary: BrandColors.onAccent,
    secondary: Brand.accent,
    surface: BrandColors.surface,
    onSurface: BrandColors.text,
    onSurfaceVariant: BrandColors.textSoft,
    surfaceContainerLowest: BrandColors.background,
    surfaceContainerLow: BrandColors.surface,
    surfaceContainer: BrandColors.surface,
    surfaceContainerHigh: BrandColors.surfaceHigh,
    surfaceContainerHighest: BrandColors.surfaceHigh,
    secondaryContainer: Brand.accent.withValues(alpha: 0.18),
    onSecondaryContainer: Brand.accent,
    primaryContainer: Brand.accent.withValues(alpha: 0.18),
    onPrimaryContainer: BrandColors.text,
    outlineVariant: BrandColors.line,
  );
  final rounded =
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: BrandColors.background,
    canvasColor: BrandColors.background,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      foregroundColor: BrandColors.text,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        color: BrandColors.text,
        fontSize: 22,
        fontWeight: FontWeight.w700,
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: BrandColors.textSoft,
      textColor: BrandColors.text,
      subtitleTextStyle: TextStyle(color: BrandColors.textSoft, fontSize: 13),
    ),
    dividerTheme: const DividerThemeData(color: BrandColors.line, thickness: 1),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? BrandColors.onAccent
            : BrandColors.textSoft,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Brand.accent
            : BrandColors.surfaceHigh,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: BrandColors.textFaint,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: BrandColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: BrandColors.surfaceHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: BrandColors.surfaceHigh,
      contentTextStyle: const TextStyle(color: BrandColors.text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.08),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.accent,
        foregroundColor: BrandColors.onAccent,
        shape: rounded,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.accent,
        side: const BorderSide(color: Brand.accent),
        shape: rounded,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Brand.accent),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: Brand.accent,
      foregroundColor: BrandColors.onAccent,
      shape: rounded,
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    progressIndicatorTheme:
        const ProgressIndicatorThemeData(color: Brand.accent),
  );
}
