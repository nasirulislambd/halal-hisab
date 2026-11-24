import 'package:flutter/material.dart';

import 'app_colors.dart';

/// লাইট ও ডার্ক থিম। ফোনের সেটিং অনুযায়ী নিজে থেকেই বদলায়।
class AppTheme {
  AppTheme._();

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.brandGreen,
      brightness: Brightness.light,
    ).copyWith(
      primary: AppColors.brandGreen,
      onPrimary: AppColors.white,
      primaryContainer: AppColors.mintTint,
      onPrimaryContainer: AppColors.deepGreen,
      secondary: AppColors.limeGreen,
      tertiary: AppColors.brandGold,
      surface: AppColors.warmWhite,
      onSurface: AppColors.ink,
      error: AppColors.negative,
    );
    return _base(scheme).copyWith(
      scaffoldBackgroundColor: AppColors.warmWhite,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.deepGreen,
        foregroundColor: AppColors.white,
        elevation: 0,
        centerTitle: false,
      ),
    );
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.brandGreen,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFF5CC49A),
      secondary: AppColors.limeGreen,
      tertiary: AppColors.brandGold,
      error: const Color(0xFFFF8A73),
    );
    return _base(scheme).copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
        elevation: 0,
      ),
    );
  }

  static ThemeData _base(ColorScheme scheme) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.brightness == Brightness.light
            ? AppColors.white
            : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        margin: EdgeInsets.zero,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.brightness == Brightness.light
            ? AppColors.brandGreen
            : scheme.primary,
        foregroundColor: scheme.brightness == Brightness.light
            ? AppColors.white
            : scheme.onPrimary,
      ),
    );
  }
}
