import '../ui/app_theme_mode.dart';
import 'json_helpers.dart';
import 'model_support.dart';

class TactilePreferences {
  static const int morseUnitMsMin = 60, morseUnitMsMax = 250;
  static const double interLetterGapMin = 3.0, interLetterGapMax = 6.0;
  static const double wordGapMin = 7.0, wordGapMax = 10.0;
  static const int dotAmplitudeMin = 100, dashAmplitudeMin = 120;
  static const int amplitudeMax = 255;

  final int morseUnitMs; // 60..250
  final double intraCharGapMultiplier;
  final double interLetterGapMultiplier; // 3.0..6.0
  final double wordGapMultiplier; // 7.0..10.0
  final int dotAmplitude; // 100..255
  final int dashAmplitude; // 120..255
  final bool wordBoundaryThudEnabled;
  final bool alignmentHapticsEnabled;
  final bool categoryPrefixEnabled;
  final AppThemeMode themeMode;

  const TactilePreferences({
    this.morseUnitMs = 250,
    this.intraCharGapMultiplier = 1.0,
    this.interLetterGapMultiplier = 6.0,
    this.wordGapMultiplier = 7.0,
    this.dotAmplitude = 220,
    this.dashAmplitude = 255,
    this.wordBoundaryThudEnabled = true,
    this.alignmentHapticsEnabled = true,
    this.categoryPrefixEnabled = true,
    this.themeMode = AppThemeMode.light,
  });

  /// Builds an instance with every numeric value clamped to its range.
  /// Non-finite or non-numeric inputs take the default.
  factory TactilePreferences.clamped({
    Object? morseUnitMs,
    Object? intraCharGapMultiplier,
    Object? interLetterGapMultiplier,
    Object? wordGapMultiplier,
    Object? dotAmplitude,
    Object? dashAmplitude,
    bool wordBoundaryThudEnabled = true,
    bool alignmentHapticsEnabled = true,
    bool categoryPrefixEnabled = true,
    AppThemeMode themeMode = AppThemeMode.light,
  }) =>
      TactilePreferences(
        morseUnitMs: readClampedInt(morseUnitMs,
            fallback: 250, min: morseUnitMsMin, max: morseUnitMsMax),
        intraCharGapMultiplier:
            readDouble(intraCharGapMultiplier, fallback: 1.0),
        interLetterGapMultiplier: readDouble(interLetterGapMultiplier,
            fallback: 6.0, min: interLetterGapMin, max: interLetterGapMax),
        wordGapMultiplier: readDouble(wordGapMultiplier,
            fallback: 7.0, min: wordGapMin, max: wordGapMax),
        dotAmplitude: readClampedInt(dotAmplitude,
            fallback: 220, min: dotAmplitudeMin, max: amplitudeMax),
        dashAmplitude: readClampedInt(dashAmplitude,
            fallback: 255, min: dashAmplitudeMin, max: amplitudeMax),
        wordBoundaryThudEnabled: wordBoundaryThudEnabled,
        alignmentHapticsEnabled: alignmentHapticsEnabled,
        categoryPrefixEnabled: categoryPrefixEnabled,
        themeMode: themeMode,
      );

  factory TactilePreferences.fromJson(Map<String, dynamic> json) =>
      TactilePreferences.clamped(
        morseUnitMs: json['morseUnitMs'],
        intraCharGapMultiplier: json['intraCharGapMultiplier'],
        interLetterGapMultiplier: json['interLetterGapMultiplier'],
        wordGapMultiplier: json['wordGapMultiplier'],
        dotAmplitude: json['dotAmplitude'],
        dashAmplitude: json['dashAmplitude'],
        wordBoundaryThudEnabled:
            readBool(json['wordBoundaryThudEnabled'], fallback: true),
        alignmentHapticsEnabled:
            readBool(json['alignmentHapticsEnabled'], fallback: true),
        categoryPrefixEnabled:
            readBool(json['categoryPrefixEnabled'], fallback: true),
        themeMode: readEnum(
            json['themeMode'], AppThemeMode.values, AppThemeMode.light),
      );

  Map<String, dynamic> toJson() => {
        'morseUnitMs': morseUnitMs,
        'intraCharGapMultiplier': intraCharGapMultiplier,
        'interLetterGapMultiplier': interLetterGapMultiplier,
        'wordGapMultiplier': wordGapMultiplier,
        'dotAmplitude': dotAmplitude,
        'dashAmplitude': dashAmplitude,
        'wordBoundaryThudEnabled': wordBoundaryThudEnabled,
        'alignmentHapticsEnabled': alignmentHapticsEnabled,
        'categoryPrefixEnabled': categoryPrefixEnabled,
        'themeMode': themeMode.name,
      };

  /// Out-of-range values are clamped.
  TactilePreferences copyWith({
    int? morseUnitMs,
    double? intraCharGapMultiplier,
    double? interLetterGapMultiplier,
    double? wordGapMultiplier,
    int? dotAmplitude,
    int? dashAmplitude,
    bool? wordBoundaryThudEnabled,
    bool? alignmentHapticsEnabled,
    bool? categoryPrefixEnabled,
    AppThemeMode? themeMode,
  }) =>
      TactilePreferences.clamped(
        morseUnitMs: morseUnitMs ?? this.morseUnitMs,
        intraCharGapMultiplier:
            intraCharGapMultiplier ?? this.intraCharGapMultiplier,
        interLetterGapMultiplier:
            interLetterGapMultiplier ?? this.interLetterGapMultiplier,
        wordGapMultiplier: wordGapMultiplier ?? this.wordGapMultiplier,
        dotAmplitude: dotAmplitude ?? this.dotAmplitude,
        dashAmplitude: dashAmplitude ?? this.dashAmplitude,
        wordBoundaryThudEnabled:
            wordBoundaryThudEnabled ?? this.wordBoundaryThudEnabled,
        alignmentHapticsEnabled:
            alignmentHapticsEnabled ?? this.alignmentHapticsEnabled,
        categoryPrefixEnabled:
            categoryPrefixEnabled ?? this.categoryPrefixEnabled,
        themeMode: themeMode ?? this.themeMode,
      );

  @override
  bool operator ==(Object other) =>
      other is TactilePreferences &&
      other.morseUnitMs == morseUnitMs &&
      other.intraCharGapMultiplier == intraCharGapMultiplier &&
      other.interLetterGapMultiplier == interLetterGapMultiplier &&
      other.wordGapMultiplier == wordGapMultiplier &&
      other.dotAmplitude == dotAmplitude &&
      other.dashAmplitude == dashAmplitude &&
      other.wordBoundaryThudEnabled == wordBoundaryThudEnabled &&
      other.alignmentHapticsEnabled == alignmentHapticsEnabled &&
      other.categoryPrefixEnabled == categoryPrefixEnabled &&
      other.themeMode == themeMode;

  @override
  int get hashCode => Object.hash(
        morseUnitMs,
        intraCharGapMultiplier,
        interLetterGapMultiplier,
        wordGapMultiplier,
        dotAmplitude,
        dashAmplitude,
        wordBoundaryThudEnabled,
        alignmentHapticsEnabled,
        categoryPrefixEnabled,
        themeMode,
      );

  @override
  String toString() => 'TactilePreferences(${toJson()})';
}
