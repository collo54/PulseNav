import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';
import 'app_spacing.dart';
import 'app_theme_mode.dart';
import 'app_typography.dart';

export 'app_theme_mode.dart';

/// Builds the Material 3 theme for each [AppThemeMode].
abstract final class AppTheme {
  static AppColorPalette paletteFor(AppThemeMode mode) => switch (mode) {
        AppThemeMode.light => AppColorPalette.light,
        AppThemeMode.dark => AppColorPalette.dark,
        AppThemeMode.highContrast => AppColorPalette.highContrast,
      };

  static ThemeData build(AppThemeMode mode) {
    final p = paletteFor(mode);
    final isHc = mode == AppThemeMode.highContrast;
    final brightness =
        mode == AppThemeMode.light ? Brightness.light : Brightness.dark;

    // High-Contrast uses 2dp structural borders; others use 1dp.
    final borderWidth = isHc ? 2.0 : 1.0;
    final borderSide = BorderSide(color: p.borderStrong, width: borderWidth);
    const buttonShape = RoundedRectangleBorder(
      borderRadius: AppSpacing.borderRadiusMd,
    );
    const minSize = Size(AppSpacing.touchMin, AppSpacing.touchMin);

    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.primary,
      onPrimary: p.onPrimary,
      secondary: p.secondary,
      onSecondary: p.canvas,
      error: p.danger,
      onError: p.canvas,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      outline: p.borderStrong,
      outlineVariant: p.borderSubtle,
      surfaceContainerHighest: p.surfaceElevated,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.canvas,
      canvasColor: p.canvas,
    );

    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[p],
      textTheme: AppTypography.textTheme(base.textTheme, p.textPrimary),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.primary,
          foregroundColor: p.onPrimary,
          minimumSize: const Size(AppSpacing.touchMin, AppSpacing.touchMin),
          shape: isHc
              ? RoundedRectangleBorder(
                  borderRadius: AppSpacing.borderRadiusMd,
                  side: borderSide,
                )
              : buttonShape,
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.primary,
          minimumSize: minSize,
          shape: buttonShape,
          side: BorderSide(color: isHc ? p.primary : p.borderStrong, width: 2),
          textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.primary,
        inactiveTrackColor: p.borderSubtle,
        thumbColor: p.primary,
        trackHeight: 8,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 16),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 28),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusLg,
          side: isHc ? borderSide : BorderSide(color: p.borderSubtle),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSpacing.edgeActionHeight,
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: p.primary,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 28,
            color: selected ? p.onPrimary : p.textPrimary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: p.textPrimary,
          );
        }),
      ),
      dividerTheme: DividerThemeData(color: p.borderSubtle, thickness: borderWidth),
    );
  }
}
