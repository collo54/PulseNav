// ignore_for_file: use_null_aware_elements
import 'json_helpers.dart';
import 'model_support.dart';
import 'route_event.dart';
import 'tactile_category.dart';

enum ReadingMode { spell, smartGlance }

enum InferenceSource { onDevice, inCloud, deepVerifyCloud, deterministicFallback }

class TactileReadResult {
  static const int rawOcrMaxLength = 500;
  static const int morsePreviewMaxLength = 1000;
  static const int modelIdMaxLength = 100;
  static const int idMaxLength = 128;

  /// Used when a stored distilledText is missing or empty.
  static const String defaultDistilledText = 'UNKNOWN';

  final String id;
  final ReadingMode readingMode;
  final String rawOcrSnippet; // max 500
  final String distilledText; // upper-case, 1..3 words
  final String morsePreview;
  final TactileCategory category;
  final double confidence; // 0..1
  final InferenceSource inferenceSource;
  final String modelId;
  final InferenceModeName inferenceMode;
  final OnDeviceStatus onDeviceStatus;
  final EscalationReason escalationReason;
  final int latencyMs; // >= 0
  final bool wasOffline;
  final int replayCount; // >= 0
  final DateTime createdAt; // UTC

  const TactileReadResult({
    required this.id,
    this.readingMode = ReadingMode.spell,
    this.rawOcrSnippet = '',
    this.distilledText = defaultDistilledText,
    this.morsePreview = '',
    this.category = TactileCategory.general,
    this.confidence = 0.0,
    this.inferenceSource = InferenceSource.deterministicFallback,
    this.modelId = '',
    this.inferenceMode = InferenceModeName.PREFER_ON_DEVICE,
    this.onDeviceStatus = OnDeviceStatus.UNAVAILABLE,
    this.escalationReason = EscalationReason.none,
    this.latencyMs = 0,
    this.wasOffline = false,
    this.replayCount = 0,
    required this.createdAt,
  });

  factory TactileReadResult.fromJson(Map<String, dynamic> json) =>
      TactileReadResult(
        id: readString(json['id'], fallback: '', maxLength: idMaxLength),
        readingMode:
            readEnum(json['readingMode'], ReadingMode.values, ReadingMode.spell),
        rawOcrSnippet: readString(json['rawOcrSnippet'],
            fallback: '', maxLength: rawOcrMaxLength),
        distilledText: normalizeDistilled(json['distilledText'],
            fallback: defaultDistilledText),
        morsePreview: readString(json['morsePreview'],
            fallback: '', maxLength: morsePreviewMaxLength),
        category: readEnum(
            json['category'], TactileCategory.values, TactileCategory.general),
        confidence: readDouble(json['confidence'],
            fallback: 0.0, min: 0.0, max: 1.0),
        inferenceSource: readEnum(json['inferenceSource'],
            InferenceSource.values, InferenceSource.deterministicFallback),
        modelId:
            readString(json['modelId'], fallback: '', maxLength: modelIdMaxLength),
        inferenceMode: readEnum(json['inferenceMode'],
            InferenceModeName.values, InferenceModeName.PREFER_ON_DEVICE),
        onDeviceStatus: readEnum(json['onDeviceStatus'],
            OnDeviceStatus.values, OnDeviceStatus.UNAVAILABLE),
        escalationReason: readEnum(json['escalationReason'],
            EscalationReason.values, EscalationReason.none),
        latencyMs: readInt(json['latencyMs'], fallback: 0, min: 0),
        wasOffline: readBool(json['wasOffline'], fallback: false),
        replayCount: readInt(json['replayCount'], fallback: 0, min: 0),
        createdAt: readUtcTime(json['createdAt']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'readingMode': readingMode.name,
        'rawOcrSnippet': rawOcrSnippet,
        'distilledText': distilledText,
        'morsePreview': morsePreview,
        'category': category.name,
        'confidence': confidence,
        'inferenceSource': inferenceSource.name,
        'modelId': modelId,
        'inferenceMode': inferenceMode.name,
        'onDeviceStatus': onDeviceStatus.name,
        'escalationReason': escalationReason.name,
        'latencyMs': latencyMs,
        'wasOffline': wasOffline,
        'replayCount': replayCount,
        'createdAt': isoUtc(createdAt),
      };

  /// Invariants (length limits, 1..3 upper-case words, confidence 0..1,
  /// non-negative counters) are re-applied to the copy.
  TactileReadResult copyWith({
    String? id,
    ReadingMode? readingMode,
    String? rawOcrSnippet,
    String? distilledText,
    String? morsePreview,
    TactileCategory? category,
    double? confidence,
    InferenceSource? inferenceSource,
    String? modelId,
    InferenceModeName? inferenceMode,
    OnDeviceStatus? onDeviceStatus,
    EscalationReason? escalationReason,
    int? latencyMs,
    bool? wasOffline,
    int? replayCount,
    DateTime? createdAt,
  }) =>
      TactileReadResult.fromJson({
        ...toJson(),
        if (id != null) 'id': id,
        if (readingMode != null) 'readingMode': readingMode.name,
        if (rawOcrSnippet != null) 'rawOcrSnippet': rawOcrSnippet,
        if (distilledText != null) 'distilledText': distilledText,
        if (morsePreview != null) 'morsePreview': morsePreview,
        if (category != null) 'category': category.name,
        if (confidence != null) 'confidence': confidence,
        if (inferenceSource != null) 'inferenceSource': inferenceSource.name,
        if (modelId != null) 'modelId': modelId,
        if (inferenceMode != null) 'inferenceMode': inferenceMode.name,
        if (onDeviceStatus != null) 'onDeviceStatus': onDeviceStatus.name,
        if (escalationReason != null) 'escalationReason': escalationReason.name,
        if (latencyMs != null) 'latencyMs': latencyMs,
        if (wasOffline != null) 'wasOffline': wasOffline,
        if (replayCount != null) 'replayCount': replayCount,
        if (createdAt != null) 'createdAt': isoUtc(createdAt),
      });

  @override
  bool operator ==(Object other) =>
      other is TactileReadResult &&
      other.id == id &&
      other.readingMode == readingMode &&
      other.rawOcrSnippet == rawOcrSnippet &&
      other.distilledText == distilledText &&
      other.morsePreview == morsePreview &&
      other.category == category &&
      other.confidence == confidence &&
      other.inferenceSource == inferenceSource &&
      other.modelId == modelId &&
      other.inferenceMode == inferenceMode &&
      other.onDeviceStatus == onDeviceStatus &&
      other.escalationReason == escalationReason &&
      other.latencyMs == latencyMs &&
      other.wasOffline == wasOffline &&
      other.replayCount == replayCount &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(
        id,
        readingMode,
        rawOcrSnippet,
        distilledText,
        morsePreview,
        category,
        confidence,
        inferenceSource,
        modelId,
        inferenceMode,
        onDeviceStatus,
        escalationReason,
        latencyMs,
        wasOffline,
        replayCount,
        createdAt,
      );

  @override
  String toString() => 'TactileReadResult(${toJson()})';
}
