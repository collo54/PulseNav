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

    // High-Contrast uses 2dp structural borders; others use thin lines.
    final borderWidth = isHc ? 2.0 : 1.0;
    final inkSide = BorderSide(color: p.outline, width: p.outlineWidth);
    const buttonShape = StadiumBorder();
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

    OutlineInputBorder field(BorderSide side) => OutlineInputBorder(
          borderRadius: AppSpacing.borderRadiusField,
          borderSide: side,
        );

    return base.copyWith(
      extensions: <ThemeExtension<dynamic>>[p],
      textTheme: AppTypography.textTheme(base.textTheme, p.textPrimary),
      primaryTextTheme: AppTypography.textTheme(base.primaryTextTheme, p.textPrimary),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTypography.screenTitle.copyWith(color: p.ink),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.pastelPeriwinkle,
          foregroundColor: p.onFill(p.pastelPeriwinkle),
          elevation: 0,
          minimumSize: minSize,
          shape: StadiumBorder(side: inkSide),
          textStyle: AppTypography.pill,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          backgroundColor: p.surface,
          elevation: 0,
          minimumSize: minSize,
          shape: buttonShape,
          side: inkSide,
          textStyle: AppTypography.pill,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.ink,
          minimumSize: minSize,
          shape: buttonShape,
          textStyle: AppTypography.pill,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        labelStyle: AppTypography.body.copyWith(color: p.inkSecondary),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        border: field(inkSide),
        enabledBorder: field(inkSide),
        focusedBorder: field(BorderSide(color: p.ink, width: 2)),
        errorBorder: field(BorderSide(color: p.danger, width: p.outlineWidth)),
        focusedErrorBorder: field(BorderSide(color: p.danger, width: 2)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.pastelPeriwinkle,
        inactiveTrackColor: p.ink,
        thumbColor: p.pastelPeriwinkle,
        trackHeight: 6,
        tickMarkShape: SliderTickMarkShape.noTickMark,
        thumbShape: EditorialSliderThumb(
          fill: p.pastelPeriwinkle,
          border: p.outline,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 28),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusMd,
          side: BorderSide(color: p.hairline, width: borderWidth),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSpacing.edgeActionHeight,
        elevation: 0,
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        indicatorColor: p.pastelPeriwinkle,
        indicatorShape: const StadiumBorder(),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 26,
            color: selected ? p.onFill(p.pastelPeriwinkle) : p.ink,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return AppTypography.pill.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? p.onFill(p.pastelPeriwinkle) : p.ink,
          );
        }),
      ),
      dividerTheme: DividerThemeData(color: p.hairline, thickness: borderWidth),
    );
  }
}

/// Slider thumb: 28dp circle with an ink border, no shadow.
class EditorialSliderThumb extends SliderComponentShape {
  const EditorialSliderThumb({required this.fill, required this.border});

  final Color fill;
  final Color border;

  static const double diameter = 28;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(diameter);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    canvas.drawCircle(center, diameter / 2, Paint()..color = fill);
    canvas.drawCircle(
      center,
      diameter / 2 - 1,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }
}