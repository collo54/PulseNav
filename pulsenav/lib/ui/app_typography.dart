import 'package:material_ui/material_ui.dart';

/// Typography helpers.
abstract final class AppTypography {
  static const List<FontFeature> tabularFeatures = [
    FontFeature.tabularFigures(),
  ];

  /// Returns [base] with tabular figures. Use for WPM values, millisecond
  /// timings, Levenshtein scores and live Morse sequences.
  static TextStyle tabular([TextStyle? base]) =>
      (base ?? const TextStyle()).copyWith(fontFeatures: tabularFeatures);

  /// Builds the app text theme from [base] with sizes suited to low vision.
  static TextTheme textTheme(TextTheme base, Color text) {
    return base
        .copyWith(
          headlineMedium: base.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700),
          titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          bodyLarge: base.bodyLarge?.copyWith(fontSize: 18),
          bodyMedium: base.bodyMedium?.copyWith(fontSize: 16),
          labelLarge: base.labelLarge?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        )
        .apply(bodyColor: text, displayColor: text);
  }
}
