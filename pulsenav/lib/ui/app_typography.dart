import 'package:material_ui/material_ui.dart';

/// Typography helpers and the editorial type scale (requirement 10.8).
///
/// The family is bundled under `assets/fonts/` and never fetched at runtime.
abstract final class AppTypography {
  static const String fontFamily = 'PlusJakartaSans';

  /// Monospace family for Morse strings and big numbers.
  static const String monoFamily = 'monospace';

  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  /// Screen title: 22 sp, weight 800, letterSpacing -0.3.
  static const TextStyle screenTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w800,
    letterSpacing: -0.3,
  );

  /// Hero readout: 32 sp, weight 800, tabular figures.
  static const TextStyle heroReadout = TextStyle(
    fontFamily: fontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w800,
    fontFeatures: tabularFeatures,
  );

  /// Card title and section header: 18 sp, weight 700.
  static const TextStyle cardTitle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 18,
    fontWeight: FontWeight.w700,
  );

  /// Body: 15 sp, weight 500, line height 1.35.
  static const TextStyle body = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );

  /// Pill and badge label: 14 sp, weight 600.
  static const TextStyle pill = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );

  /// Morse strings: monospace with tabular figures, weight 700.
  static const TextStyle morse = TextStyle(
    fontFamily: monoFamily,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    fontFeatures: tabularFeatures,
  );

  /// Large numbers (stats, values): tabular figures, weight 800.
  static const TextStyle bigNumber = TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w800,
    fontFeatures: tabularFeatures,
  );

  /// Returns [base] with tabular figures. Use for WPM values, millisecond
  /// timings, Levenshtein scores and live Morse sequences.
  static TextStyle tabular([TextStyle? base]) =>
      (base ?? const TextStyle()).copyWith(fontFeatures: tabularFeatures);

  /// Builds the app text theme from [base] using the type scale.
  static TextTheme textTheme(TextTheme base, Color text) {
    return base
        .apply(fontFamily: fontFamily)
        .copyWith(
          headlineMedium: screenTitle,
          titleLarge: screenTitle,
          titleMedium: cardTitle,
          titleSmall: pill,
          bodyLarge: body,
          bodyMedium: body,
          bodySmall: body.copyWith(fontSize: 13),
          labelLarge: pill,
          labelMedium: pill,
          labelSmall: pill.copyWith(fontSize: 12),
        )
        .apply(bodyColor: text, displayColor: text);
  }
}
