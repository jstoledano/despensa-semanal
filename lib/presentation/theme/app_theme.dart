import 'package:material_ui/material_ui.dart';

abstract final class AppColors {
  static const deepGreen = Color(0xFF174D3C);
  static const green = Color(0xFF2F6B55);
  static const sage = Color(0xFF7E9F8B);
  static const cream = Color(0xFFFAF6EC);
  static const creamSurface = Color(0xFFFFFDF8);
  static const creamDark = Color(0xFFF0E8D8);
  static const terracotta = Color(0xFFA64B2A);
  static const terracottaLight = Color(0xFFD28A68);
  static const ochre = Color(0xFFB8832E);
  static const ink = Color(0xFF1E2B24);
  static const mutedInk = Color(0xFF526158);
  static const line = Color(0xFFE3DAC8);
  static const clay = Color(0xFF8C5A3C);
  static const blueGreen = Color(0xFF477280);

  static const chartPalette = <Color>[
    deepGreen,
    terracotta,
    ochre,
    green,
    clay,
    blueGreen,
    sage,
    terracottaLight,
  ];
}

abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
}

ThemeData buildAppTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.deepGreen,
        brightness: Brightness.light,
      ).copyWith(
        primary: AppColors.deepGreen,
        onPrimary: AppColors.creamSurface,
        primaryContainer: const Color(0xFFD8E8DD),
        onPrimaryContainer: AppColors.deepGreen,
        secondary: AppColors.terracotta,
        onSecondary: AppColors.creamSurface,
        secondaryContainer: const Color(0xFFF5DFD3),
        onSecondaryContainer: const Color(0xFF5B2514),
        surface: AppColors.creamSurface,
        onSurface: AppColors.ink,
        onSurfaceVariant: AppColors.mutedInk,
        outline: const Color(0xFFA99F8D),
        outlineVariant: AppColors.line,
        error: const Color(0xFFA32F2F),
        onError: Colors.white,
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.cream,
  );
  final textTheme = base.textTheme
      .apply(bodyColor: AppColors.ink, displayColor: AppColors.ink)
      .copyWith(
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          height: 1.15,
          color: AppColors.ink,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          height: 1.2,
          color: AppColors.ink,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
          height: 1.25,
          color: AppColors.ink,
        ),
        titleSmall: base.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        bodyLarge: base.textTheme.bodyLarge?.copyWith(
          height: 1.45,
          color: AppColors.ink,
        ),
        bodyMedium: base.textTheme.bodyMedium?.copyWith(
          height: 1.45,
          color: AppColors.ink,
        ),
        bodySmall: base.textTheme.bodySmall?.copyWith(
          height: 1.35,
          color: AppColors.mutedInk,
        ),
        labelLarge: base.textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
      );
  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.cream,
      foregroundColor: AppColors.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge?.copyWith(fontSize: 20),
    ),
    cardTheme: CardThemeData(
      color: AppColors.creamSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.line),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.creamSurface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.deepGreen.withValues(alpha: 0.14),
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 11.5,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AppColors.deepGreen : AppColors.mutedInk,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 22,
          color: selected ? AppColors.deepGreen : AppColors.mutedInk,
        );
      }),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.deepGreen,
        foregroundColor: AppColors.creamSurface,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.deepGreen,
        side: const BorderSide(color: AppColors.deepGreen),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.deepGreen,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: AppColors.creamSurface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.deepGreen, width: 1.6),
      ),
      labelStyle: const TextStyle(color: AppColors.mutedInk),
      hintStyle: const TextStyle(color: AppColors.mutedInk),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.line,
      thickness: 1,
      space: 1,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.terracotta,
      linearTrackColor: AppColors.line,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.deepGreen,
      contentTextStyle: const TextStyle(color: AppColors.creamSurface),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
