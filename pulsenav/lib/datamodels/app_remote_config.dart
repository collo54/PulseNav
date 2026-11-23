// ignore_for_file: use_null_aware_elements
import 'json_helpers.dart';

/// Remote Config values with their compiled defaults. JSON keys are the
/// Remote Config keys. The allow-list parser (`fromRemote`) is added in a
/// later task; `fromJson` here only restores types and ranges.
class AppRemoteConfig {
  static const int defaultMaxDistilledWords = 2;
  static const int maxDistilledWordsMin = 1, maxDistilledWordsMax = 3;
  static const String defaultCloudFallbackModel = 'gemini-3.8-flash';
  static const String defaultDeepVerifyModel = 'gemini-4-hydrogen';
  static const String defaultAiInferenceMode = 'PREFER_ON_DEVICE';

  final int morseUnitMs;
  final int morseMinPerceptibleMs;
  final bool enableCloudFallback;
  final int maxDistilledWords; // 1..3
  final int alignmentTickIntervalMs;
  final double learningBlockPassRate; // 0..1
  final String cloudFallbackModel;
  final String deepVerifyModel;
  final String aiInferenceMode;

  const AppRemoteConfig({
    this.morseUnitMs = 250,
    this.morseMinPerceptibleMs = 60,
    this.enableCloudFallback = true,
    this.maxDistilledWords = defaultMaxDistilledWords,
    this.alignmentTickIntervalMs = 400,
    this.learningBlockPassRate = 1.0,
    this.cloudFallbackModel = defaultCloudFallbackModel,
    this.deepVerifyModel = defaultDeepVerifyModel,
    this.aiInferenceMode = defaultAiInferenceMode,
  });

  factory AppRemoteConfig.fromJson(Map<String, dynamic> json) {
    final words = readInt(
      json['max_distilled_words'],
      fallback: defaultMaxDistilledWords,
    );
    return AppRemoteConfig(
      morseUnitMs: readInt(json['morse_unit_ms'], fallback: 250, min: 1),
      morseMinPerceptibleMs: readInt(
        json['morse_min_perceptible_ms'],
        fallback: 60,
        min: 0,
      ),
      enableCloudFallback: readBool(
        json['enable_cloud_fallback'],
        fallback: true,
      ),
      // Out of range uses the default 2 (requirement 5.11).
      maxDistilledWords:
          words < maxDistilledWordsMin || words > maxDistilledWordsMax
          ? defaultMaxDistilledWords
          : words,
      alignmentTickIntervalMs: readInt(
        json['alignment_tick_interval_ms'],
        fallback: 400,
        min: 1,
      ),
      learningBlockPassRate: readDouble(
        json['learning_block_pass_rate'],
        fallback: 1.0,
        min: 0.0,
        max: 1.0,
      ),
      cloudFallbackModel: _nonEmpty(
        json['cloud_fallback_model'],
        defaultCloudFallbackModel,
      ),
      deepVerifyModel: _nonEmpty(
        json['deep_verify_model'],
        defaultDeepVerifyModel,
      ),
      aiInferenceMode: _nonEmpty(
        json['ai_inference_mode'],
        defaultAiInferenceMode,
      ),
    );
  }

  static const Set<String> allowedCloudFallbackModels = {
    'gemini-3.8-flash',
    'gemini-3.5-flash-lite',
  };
  static const Set<String> allowedDeepVerifyModels = {
    'gemini-4-hydrogen',
    'gemini-3.8-flash',
  };
  static const Set<String> allowedAiInferenceModes = {
    'PREFER_ON_DEVICE',
    'ONLY_ON_DEVICE',
    'PREFER_IN_CLOUD',
  };

  /// Parses fetched Remote Config values. Each key is checked on its own with
  /// exact, case-sensitive allow-lists and ranges. A wrong type, null, absent
  /// or out-of-range value takes that key's compiled default. Never throws.
  static AppRemoteConfig fromRemote(Map<String, Object?> values) {
    int? intIn(String key, int min, int max) {
      final v = values[key];
      return v is int && v >= min && v <= max ? v : null;
    }

    String? oneOf(String key, Set<String> allowed) {
      final v = values[key];
      return v is String && allowed.contains(v) ? v : null;
    }

    final passRate = values['learning_block_pass_rate'];
    final enable = values['enable_cloud_fallback'];
    return AppRemoteConfig(
      morseUnitMs: intIn('morse_unit_ms', 1, 2000) ?? 250,
      morseMinPerceptibleMs: intIn('morse_min_perceptible_ms', 0, 2000) ?? 60,
      enableCloudFallback: enable is bool ? enable : true,
      maxDistilledWords:
          intIn(
            'max_distilled_words',
            maxDistilledWordsMin,
            maxDistilledWordsMax,
          ) ??
          defaultMaxDistilledWords,
      alignmentTickIntervalMs:
          intIn('alignment_tick_interval_ms', 1, 60000) ?? 400,
      learningBlockPassRate: passRate is num && passRate >= 0 && passRate <= 1
          ? passRate.toDouble()
          : 1.0,
      cloudFallbackModel:
          oneOf('cloud_fallback_model', allowedCloudFallbackModels) ??
          defaultCloudFallbackModel,
      deepVerifyModel:
          oneOf('deep_verify_model', allowedDeepVerifyModels) ??
          defaultDeepVerifyModel,
      aiInferenceMode:
          oneOf('ai_inference_mode', allowedAiInferenceModes) ??
          defaultAiInferenceMode,
    );
  }

  static String _nonEmpty(Object? v, String fallback) {
    final s = readString(v, fallback: fallback, maxLength: 100);
    return s.isEmpty ? fallback : s;
  }

  Map<String, dynamic> toJson() => {
    'morse_unit_ms': morseUnitMs,
    'morse_min_perceptible_ms': morseMinPerceptibleMs,
    'enable_cloud_fallback': enableCloudFallback,
    'max_distilled_words': maxDistilledWords,
    'alignment_tick_interval_ms': alignmentTickIntervalMs,
    'learning_block_pass_rate': learningBlockPassRate,
    'cloud_fallback_model': cloudFallbackModel,
    'deep_verify_model': deepVerifyModel,
    'ai_inference_mode': aiInferenceMode,
  };

  /// The result is passed through [AppRemoteConfig.fromJson], so ranges apply.
  AppRemoteConfig copyWith({
    int? morseUnitMs,
    int? morseMinPerceptibleMs,
    bool? enableCloudFallback,
    int? maxDistilledWords,
    int? alignmentTickIntervalMs,
    double? learningBlockPassRate,
    String? cloudFallbackModel,
    String? deepVerifyModel,
    String? aiInferenceMode,
  }) => AppRemoteConfig.fromJson({
    ...toJson(),
    if (morseUnitMs != null) 'morse_unit_ms': morseUnitMs,
    if (morseMinPerceptibleMs != null)
      'morse_min_perceptible_ms': morseMinPerceptibleMs,
    if (enableCloudFallback != null)
      'enable_cloud_fallback': enableCloudFallback,
    if (maxDistilledWords != null) 'max_distilled_words': maxDistilledWords,
    if (alignmentTickIntervalMs != null)
      'alignment_tick_interval_ms': alignmentTickIntervalMs,
    if (learningBlockPassRate != null)
      'learning_block_pass_rate': learningBlockPassRate,
    if (cloudFallbackModel != null) 'cloud_fallback_model': cloudFallbackModel,
    if (deepVerifyModel != null) 'deep_verify_model': deepVerifyModel,
    if (aiInferenceMode != null) 'ai_inference_mode': aiInferenceMode,
  });

  @override
  bool operator ==(Object other) =>
      other is AppRemoteConfig &&
      other.morseUnitMs == morseUnitMs &&
      other.morseMinPerceptibleMs == morseMinPerceptibleMs &&
      other.enableCloudFallback == enableCloudFallback &&
      other.maxDistilledWords == maxDistilledWords &&
      other.alignmentTickIntervalMs == alignmentTickIntervalMs &&
      other.learningBlockPassRate == learningBlockPassRate &&
      other.cloudFallbackModel == cloudFallbackModel &&
      other.deepVerifyModel == deepVerifyModel &&
      other.aiInferenceMode == aiInferenceMode;

  @override
  int get hashCode => Object.hash(
    morseUnitMs,
    morseMinPerceptibleMs,
    enableCloudFallback,
    maxDistilledWords,
    alignmentTickIntervalMs,
    learningBlockPassRate,
    cloudFallbackModel,
    deepVerifyModel,
    aiInferenceMode,
  );

  @override
  String toString() => 'AppRemoteConfig(${toJson()})';
}
