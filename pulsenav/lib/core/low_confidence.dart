/// Low-confidence classification of a Smart Glance result (requirement 2.29).
abstract final class LowConfidence {
  /// Confidence strictly below this value is low.
  static const double threshold = 0.3;

  static const Set<String> _placeholders = {'', 'UNKNOWN', 'BLANK', 'NO TEXT'};

  /// True when [confidence] is below 0.3 or the trimmed, uppercased
  /// [distilledText] is empty, `UNKNOWN`, `BLANK` or `NO TEXT`.
  static bool isLowConfidence(String distilledText, double confidence) =>
      confidence < threshold ||
      _placeholders.contains(distilledText.trim().toUpperCase());
}
