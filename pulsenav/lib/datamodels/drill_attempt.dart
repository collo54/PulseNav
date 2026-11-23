// ignore_for_file: use_null_aware_elements
import 'json_helpers.dart';
import 'model_support.dart';

enum DrillType {
  quickstart,
  blockLetter,
  repetition,
  wordRecognition,
  sentenceExercise,
  touchPlayback,
}

class DrillAttempt {
  static const int idMaxLength = 128;
  static const int textMaxLength = 500;

  final String id;
  final String deckId;
  final DrillType drillType;
  final String expectedText;
  final String respondedText;
  final bool isExactMatch;
  final double normalizedLevenshtein; // 0..1
  final int wordLength; // >= 0
  final int responseDurationMs; // >= 0
  final int playbackReplays; // >= 0
  final int unitMsUsed;
  final DateTime timestamp; // UTC

  const DrillAttempt({
    required this.id,
    this.deckId = '',
    this.drillType = DrillType.quickstart,
    this.expectedText = '',
    this.respondedText = '',
    this.isExactMatch = false,
    this.normalizedLevenshtein = 1.0,
    this.wordLength = 0,
    this.responseDurationMs = 0,
    this.playbackReplays = 0,
    this.unitMsUsed = 80,
    required this.timestamp,
  });

  factory DrillAttempt.fromJson(Map<String, dynamic> json) => DrillAttempt(
        id: readString(json['id'], fallback: '', maxLength: idMaxLength),
        deckId:
            readString(json['deckId'], fallback: '', maxLength: idMaxLength),
        drillType: readEnum(
            json['drillType'], DrillType.values, DrillType.quickstart),
        expectedText: readString(json['expectedText'],
            fallback: '', maxLength: textMaxLength),
        respondedText: readString(json['respondedText'],
            fallback: '', maxLength: textMaxLength),
        isExactMatch: readBool(json['isExactMatch'], fallback: false),
        normalizedLevenshtein: readDouble(json['normalizedLevenshtein'],
            fallback: 1.0, min: 0.0, max: 1.0),
        wordLength: readInt(json['wordLength'], fallback: 0, min: 0),
        responseDurationMs:
            readInt(json['responseDurationMs'], fallback: 0, min: 0),
        playbackReplays: readInt(json['playbackReplays'], fallback: 0, min: 0),
        unitMsUsed: readInt(json['unitMsUsed'], fallback: 80, min: 0),
        timestamp: readUtcTime(json['timestamp']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'deckId': deckId,
        'drillType': drillType.name,
        'expectedText': expectedText,
        'respondedText': respondedText,
        'isExactMatch': isExactMatch,
        'normalizedLevenshtein': normalizedLevenshtein,
        'wordLength': wordLength,
        'responseDurationMs': responseDurationMs,
        'playbackReplays': playbackReplays,
        'unitMsUsed': unitMsUsed,
        'timestamp': isoUtc(timestamp),
      };

  /// Invariants are re-applied to the copy.
  DrillAttempt copyWith({
    String? id,
    String? deckId,
    DrillType? drillType,
    String? expectedText,
    String? respondedText,
    bool? isExactMatch,
    double? normalizedLevenshtein,
    int? wordLength,
    int? responseDurationMs,
    int? playbackReplays,
    int? unitMsUsed,
    DateTime? timestamp,
  }) =>
      DrillAttempt.fromJson({
        ...toJson(),
        if (id != null) 'id': id,
        if (deckId != null) 'deckId': deckId,
        if (drillType != null) 'drillType': drillType.name,
        if (expectedText != null) 'expectedText': expectedText,
        if (respondedText != null) 'respondedText': respondedText,
        if (isExactMatch != null) 'isExactMatch': isExactMatch,
        if (normalizedLevenshtein != null)
          'normalizedLevenshtein': normalizedLevenshtein,
        if (wordLength != null) 'wordLength': wordLength,
        if (responseDurationMs != null) 'responseDurationMs': responseDurationMs,
        if (playbackReplays != null) 'playbackReplays': playbackReplays,
        if (unitMsUsed != null) 'unitMsUsed': unitMsUsed,
        if (timestamp != null) 'timestamp': isoUtc(timestamp),
      });

  @override
  bool operator ==(Object other) =>
      other is DrillAttempt &&
      other.id == id &&
      other.deckId == deckId &&
      other.drillType == drillType &&
      other.expectedText == expectedText &&
      other.respondedText == respondedText &&
      other.isExactMatch == isExactMatch &&
      other.normalizedLevenshtein == normalizedLevenshtein &&
      other.wordLength == wordLength &&
      other.responseDurationMs == responseDurationMs &&
      other.playbackReplays == playbackReplays &&
      other.unitMsUsed == unitMsUsed &&
      other.timestamp == timestamp;

  @override
  int get hashCode => Object.hash(
        id,
        deckId,
        drillType,
        expectedText,
        respondedText,
        isExactMatch,
        normalizedLevenshtein,
        wordLength,
        responseDurationMs,
        playbackReplays,
        unitMsUsed,
        timestamp,
      );

  @override
  String toString() => 'DrillAttempt(${toJson()})';
}
