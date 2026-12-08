import 'package:flutter/material.dart';

/// Shared presentation tokens. Sky coordinates, symbols, and chart colors
/// stay in their own renderer and are deliberately not styled by this theme.
ThemeData celestifyTheme() {
  final colors =
      ColorScheme.fromSeed(
        seedColor: const Color(0xff8bddd3),
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xff9de5d8),
        onPrimary: const Color(0xff102e2d),
        primaryContainer: const Color(0xff183734),
        onPrimaryContainer: const Color(0xffc3f8ee),
        secondary: const Color(0xffc0c8ff),
        secondaryContainer: const Color(0xff232b4a),
        onSecondaryContainer: const Color(0xffe0e4ff),
        surface: const Color(0xff0d1421),
        surfaceContainerLow: const Color(0xff121c2e),
        surfaceContainer: const Color(0xff172236),
        surfaceContainerHigh: const Color(0xff1c2941),
        onSurface: const Color(0xffeaf0fa),
        onSurfaceVariant: const Color(0xffb0c0d4),
        outline: const Color(0xff8294ad),
        outlineVariant: const Color(0xff35455e),
      );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  final base = ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    scaffoldBackgroundColor: colors.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.surface,
      foregroundColor: colors.onSurface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: colors.onSurface,
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -.3,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        side: BorderSide(color: colors.outline),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: shape),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(shape: shape),
    ),
    chipTheme: ChipThemeData(
      selectedColor: colors.primaryContainer,
      side: BorderSide(color: colors.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    dividerTheme: DividerThemeData(color: colors.outlineVariant),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.9,
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.25,
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(height: 1.44),
    ),
  );
}
