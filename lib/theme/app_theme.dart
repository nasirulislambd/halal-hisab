import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Light and dark themes. Fonts: Inter for English and digits, Hind Siliguri for Bangla.
/// Both fonts are bundled in the app, no internet needed.
class AppTheme {
  AppTheme._();

  static const fontFamily = 'Inter';
  static const fontFallback = ['HindSiliguri'];

  /// The app name ("Halal Hisab") is written in Montserrat: wide and flat.
  static const brandFont = 'Montserrat';

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.brandGreen, brightness: Brightness.light).copyWith(
      primary: AppColors.brandGreen,
      onPrimary: AppColors.white,
      primaryContainer: AppColors.mint,
      onPrimaryContainer: AppColors.deepGreen,
      secondary: AppColors.limeGreen,
      onSecondary: AppColors.ink,
      tertiary: AppColors.brandGold,
      onTertiary: AppColors.ink,
      surface: AppColors.paper,
      onSurface: AppColors.ink,
      onSurfaceVariant: const Color(0xFF5B6662),
      surfaceContainerLowest: AppColors.white,
      surfaceContainerLow: const Color(0xFFF7F9F6),
      surfaceContainer: const Color(0xFFF0F3EF),
      surfaceContainerHigh: const Color(0xFFEAEEE9),
      surfaceContainerHighest: const Color(0xFFE2E8E3),
      outline: const Color(0xFFB7C2BC),
      outlineVariant: const Color(0xFFDCE3DE),
      error: AppColors.amberDark,
      onError: AppColors.white,
    );
    return _base(scheme);
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.brandGreen, brightness: Brightness.dark).copyWith(
      primary: const Color(0xFF5DD39E),
      onPrimary: AppColors.forest,
      primaryContainer: const Color(0xFF12392C),
      onPrimaryContainer: const Color(0xFFCFF3E0),
      secondary: AppColors.limeGreen,
      onSecondary: AppColors.ink,
      tertiary: AppColors.brandGold,
      onTertiary: AppColors.ink,
      surface: const Color(0xFF0B110E),
      onSurface: const Color(0xFFF1F5F2),
      onSurfaceVariant: const Color(0xFFA3B0AA),
      surfaceContainerLowest: const Color(0xFF070B09),
      surfaceContainerLow: const Color(0xFF111915),
      surfaceContainer: const Color(0xFF151F1A),
      surfaceContainerHigh: const Color(0xFF1B2621),
      surfaceContainerHighest: const Color(0xFF223029),
      outline: const Color(0xFF3F4F47),
      outlineVariant: const Color(0xFF26332C),
      error: AppColors.brandGold,
      onError: AppColors.ink,
    );
    return _base(scheme);
  }

  static ThemeData _base(ColorScheme scheme) {
    final light = scheme.brightness == Brightness.light;
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      scaffoldBackgroundColor: Colors.transparent,
      splashFactory: InkSparkle.splashFactory,
    );
    final text = base.textTheme
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface)
        .copyWith(
          headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
          titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
          titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          titleSmall: base.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        );
    final sheetColor = light ? const Color(0xFFF8FAF7) : const Color(0xFF101814);

    return base.copyWith(
      textTheme: text,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge?.copyWith(color: scheme.onSurface, fontSize: 22),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: light ? Colors.white.withValues(alpha: 0.78) : Colors.white.withValues(alpha: 0.05),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: light ? Colors.white : Colors.white.withValues(alpha: 0.08)),
        ),
        margin: EdgeInsets.zero,
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: light ? Colors.white.withValues(alpha: 0.7) : Colors.white.withValues(alpha: 0.06),
        selectedColor: light ? AppColors.deepGreen : AppColors.limeGreen,
        labelStyle: TextStyle(fontWeight: FontWeight.w600, color: scheme.onSurface, fontSize: 14),
        secondaryLabelStyle: TextStyle(
          fontWeight: FontWeight.w700,
          color: light ? Colors.white : AppColors.ink,
          fontSize: 14,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: light ? Colors.white.withValues(alpha: 0.85) : Colors.white.withValues(alpha: 0.06),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 16,
            fontFamily: fontFamily,
            fontFamilyFallback: fontFallback,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 50),
          foregroundColor: scheme.onSurface,
          backgroundColor: light ? Colors.white.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.04),
          side: BorderSide(color: scheme.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            fontFamily: fontFamily,
            fontFamilyFallback: fontFallback,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: light ? AppColors.brandGreen : scheme.primary,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            fontFamily: fontFamily,
            fontFamilyFallback: fontFallback,
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        showDragHandle: true,
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: sheetColor,
        dragHandleColor: scheme.outline,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sheetColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: sheetColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        elevation: 8,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: light ? AppColors.ink : const Color(0xFF223029),
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
        ),
        actionTextColor: AppColors.limeGreen,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.brandGreen : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.brandGreen : null,
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        iconColor: scheme.onSurfaceVariant,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.brandGreen),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: AppColors.brandGreen,
        foregroundColor: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}
