import 'package:flutter/material.dart';

import 'bfc_colors.dart';

class BfcTheme {
  const BfcTheme._();

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: BfcColors.red,
      onPrimary: BfcColors.white,
      primaryContainer: BfcColors.redSoft,
      onPrimaryContainer: BfcColors.redDark,
      secondary: BfcColors.charcoal,
      onSecondary: BfcColors.white,
      secondaryContainer: BfcColors.surfaceVariant,
      onSecondaryContainer: BfcColors.charcoal,
      tertiary: BfcColors.orange,
      onTertiary: BfcColors.white,
      tertiaryContainer: BfcColors.orangeSoft,
      onTertiaryContainer: BfcColors.orange,
      surface: BfcColors.white,
      onSurface: BfcColors.charcoal,
      error: BfcColors.redDark,
      onError: BfcColors.white,
      outline: BfcColors.border,
    );

    const manrope = 'Manrope';
    const inter = 'Inter';

    final textTheme = const TextTheme(
      displayLarge: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w800,
        fontSize: 36,
        height: 40 / 36,
        letterSpacing: -0.6,
        color: BfcColors.ink,
      ),
      displayMedium: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w800,
        fontSize: 28,
        height: 32 / 28,
        letterSpacing: -0.5,
        color: BfcColors.ink,
      ),
      headlineLarge: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w700,
        fontSize: 24,
        height: 30 / 24,
        letterSpacing: -0.3,
        color: BfcColors.charcoal,
      ),
      headlineMedium: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w700,
        fontSize: 20,
        height: 26 / 20,
        letterSpacing: -0.25,
        color: BfcColors.charcoal,
      ),
      headlineSmall: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w700,
        fontSize: 18,
        height: 24 / 18,
        letterSpacing: -0.2,
        color: BfcColors.charcoal,
      ),
      titleLarge: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w700,
        fontSize: 16,
        height: 22 / 16,
        letterSpacing: -0.15,
        color: BfcColors.charcoal,
      ),
      titleMedium: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w600,
        fontSize: 14,
        height: 19 / 14,
        color: BfcColors.charcoal,
      ),
      titleSmall: TextStyle(
        fontFamily: inter,
        fontWeight: FontWeight.w600,
        fontSize: 13,
        height: 18 / 13,
        color: BfcColors.charcoal,
      ),
      bodyLarge: TextStyle(
        fontFamily: inter,
        fontWeight: FontWeight.w400,
        fontSize: 15,
        height: 22 / 15,
        color: BfcColors.charcoal,
      ),
      bodyMedium: TextStyle(
        fontFamily: inter,
        fontWeight: FontWeight.w400,
        fontSize: 13,
        height: 19 / 13,
        color: BfcColors.charcoal,
      ),
      bodySmall: TextStyle(
        fontFamily: inter,
        fontWeight: FontWeight.w400,
        fontSize: 11,
        height: 15 / 11,
        color: BfcColors.charcoal,
      ),
      labelLarge: TextStyle(
        fontFamily: manrope,
        fontWeight: FontWeight.w700,
        fontSize: 14,
        height: 20 / 14,
        color: BfcColors.charcoal,
      ),
      labelMedium: TextStyle(
        fontFamily: inter,
        fontWeight: FontWeight.w600,
        fontSize: 12,
        height: 16 / 12,
        color: BfcColors.charcoal,
      ),
      labelSmall: TextStyle(
        fontFamily: inter,
        fontWeight: FontWeight.w600,
        fontSize: 10,
        height: 14 / 10,
        letterSpacing: 0.2,
        color: BfcColors.charcoal,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: BfcColors.background,
      fontFamily: inter,
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: BfcColors.white,
        foregroundColor: BfcColors.charcoal,
        elevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: BfcColors.red,
          foregroundColor: BfcColors.white,
          minimumSize: const Size(64, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: BfcColors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: BfcColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: BfcColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: BfcColors.red, width: 1.4),
        ),
      ),
      cardTheme: CardThemeData(
        color: BfcColors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: BfcColors.border),
        ),
      ),
    );
  }
}
