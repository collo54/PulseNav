import 'json_helpers.dart';
import 'model_support.dart';

enum LearningPhase { introduce, practice, blockTest, repetitionPhase }

class LetterMastery {
  final int attempts; // >= 0
  final int correct; // 0..attempts
  final int totalResponseMs; // >= 0
  final DateTime? lastPracticedAt; // UTC

  const LetterMastery({
    this.attempts = 0,
    this.correct = 0,
    this.totalResponseMs = 0,
    this.lastPracticedAt,
  });

  factory LetterMastery.fromJson(Map<String, dynamic> json) {
    final attempts = readInt(json['attempts'], fallback: 0, min: 0);
    return LetterMastery(
      attempts: attempts,
      correct: readInt(json['correct'], fallback: 0, min: 0, max: attempts),
      totalResponseMs: readInt(json['totalResponseMs'], fallback: 0, min: 0),
      lastPracticedAt: readUtcTimeOrNull(json['lastPracticedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'attempts': attempts,
        'correct': correct,
        'totalResponseMs': totalResponseMs,
        'lastPracticedAt':
            lastPracticedAt == null ? null : isoUtc(lastPracticedAt!),
      };

  /// Pass an explicit `null` for [lastPracticedAt] to clear it. `correct` is
  /// kept within 0..attempts.
  LetterMastery copyWith({
    int? attempts,
    int? correct,
    int? totalResponseMs,
    Object? lastPracticedAt = kUnset,
  }) {
    final a = (attempts ?? this.attempts) < 0 ? 0 : (attempts ?? this.attempts);
    final c = correct ?? this.correct;
    return LetterMastery(
      attempts: a,
      correct: c < 0 ? 0 : (c > a ? a : c),
      totalResponseMs: (totalResponseMs ?? this.totalResponseMs) < 0
          ? 0
          : (totalResponseMs ?? this.totalResponseMs),
      lastPracticedAt: identical(lastPracticedAt, kUnset)
          ? this.lastPracticedAt
          : lastPracticedAt as DateTime?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LetterMastery &&
      other.attempts == attempts &&
      other.correct == correct &&
      other.totalResponseMs == totalResponseMs &&
      other.lastPracticedAt == lastPracticedAt;

  @override
  int get hashCode =>
      Object.hash(attempts, correct, totalResponseMs, lastPracticedAt);

  @override
  String toString() => 'LetterMastery(${toJson()})';
}

class MorseLearningProfile {
  static const int maxBlockIndex = 8;

  /// Plaisier curriculum order, 3 letters per block.
  static const List<String> defaultCurriculumOrder = [
    'A', 'F', 'K', 'M', 'O', 'T', 'I', 'S', 'B', 'C', 'D', 'E', 'G', //
    'H', 'J', 'L', 'N', 'P', 'Q', 'R', 'U', 'V', 'W', 'X', 'Y', 'Z',
  ];

  /// Letters of block 0, unlocked at the start.
  static const List<String> defaultUnlockedLetters = ['A', 'F', 'K'];

  final List<String> curriculumOrder;
  final int currentBlockIndex; // 0..8
  final LearningPhase currentPhase;
  final List<String> unlockedLetters;
  final Map<String, LetterMastery> letterStats;

  /// expected letter -> responded letter -> count (>= 1).
  final Map<String, Map<String, int>> confusionMatrix;
  final List<String> completedSentences;
  final List<String> adaptiveFocusLetters;
  final int totalPracticeSeconds; // >= 0

  const MorseLearningProfile({
    this.curriculumOrder = defaultCurriculumOrder,
    this.currentBlockIndex = 0,
    this.currentPhase = LearningPhase.introduce,
    this.unlockedLetters = defaultUnlockedLetters,
    this.letterStats = const {},
    this.confusionMatrix = const {},
    this.completedSentences = const [],
    this.adaptiveFocusLetters = const [],
    this.totalPracticeSeconds = 0,
  });

  factory MorseLearningProfile.fromJson(Map<String, dynamic> json) {
    final order = readStringList(json['curriculumOrder']);
    final unlocked = json['unlockedLetters'] is List
        ? readStringList(json['unlockedLetters'])
        : defaultUnlockedLetters;
    return MorseLearningProfile(
      curriculumOrder: order.isEmpty ? defaultCurriculumOrder : order,
      currentBlockIndex: readInt(json['currentBlockIndex'],
          fallback: 0, min: 0, max: maxBlockIndex),
      currentPhase: readEnum(
          json['currentPhase'], LearningPhase.values, LearningPhase.introduce),
      unlockedLetters: unlocked,
      letterStats: _parseStats(json['letterStats']),
      confusionMatrix: parseConfusionMatrix(json['confusionMatrix']),
      completedSentences: readStringList(json['completedSentences']),
      adaptiveFocusLetters: readStringList(json['adaptiveFocusLetters']),
      totalPracticeSeconds:
          readInt(json['totalPracticeSeconds'], fallback: 0, min: 0),
    );
  }

  static Map<String, LetterMastery> _parseStats(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, LetterMastery>{};
    raw.forEach((k, v) {
      if (k is String && v is Map) {
        out[k] = LetterMastery.fromJson(Map<String, dynamic>.from(v));
      }
    });
    return Map.unmodifiable(out);
  }

  /// Drops entries whose count is below 1 or not a number, and empty rows.
  static Map<String, Map<String, int>> parseConfusionMatrix(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, Map<String, int>>{};
    raw.forEach((expected, row) {
      if (expected is! String || row is! Map) return;
      final inner = <String, int>{};
      row.forEach((responded, count) {
        if (responded is! String) return;
        final n = readInt(count, fallback: 0);
        if (n >= 1) inner[responded] = n;
      });
      if (inner.isNotEmpty) out[expected] = Map.unmodifiable(inner);
    });
    return Map.unmodifiable(out);
  }

  Map<String, dynamic> toJson() => {
        'curriculumOrder': curriculumOrder,
        'currentBlockIndex': currentBlockIndex,
        'currentPhase': currentPhase.name,
        'unlockedLetters': unlockedLetters,
        'letterStats': {
          for (final e in letterStats.entries) e.key: e.value.toJson(),
        },
        'confusionMatrix': {
          for (final e in confusionMatrix.entries)
            e.key: Map<String, int>.from(e.value),
        },
        'completedSentences': completedSentences,
        'adaptiveFocusLetters': adaptiveFocusLetters,
        'totalPracticeSeconds': totalPracticeSeconds,
      };

  MorseLearningProfile copyWith({
    List<String>? curriculumOrder,
    int? currentBlockIndex,
    LearningPhase? currentPhase,
    List<String>? unlockedLetters,
    Map<String, LetterMastery>? letterStats,
    Map<String, Map<String, int>>? confusionMatrix,
    List<String>? completedSentences,
    List<String>? adaptiveFocusLetters,
    int? totalPracticeSeconds,
  }) {
    final block = currentBlockIndex ?? this.currentBlockIndex;
    final seconds = totalPracticeSeconds ?? this.totalPracticeSeconds;
    return MorseLearningProfile(
      curriculumOrder: curriculumOrder ?? this.curriculumOrder,
      currentBlockIndex: block < 0 ? 0 : (block > maxBlockIndex ? maxBlockIndex : block),
      currentPhase: currentPhase ?? this.currentPhase,
      unlockedLetters: unlockedLetters ?? this.unlockedLetters,
      letterStats: letterStats ?? this.letterStats,
      confusionMatrix: confusionMatrix == null
          ? this.confusionMatrix
          : parseConfusionMatrix(confusionMatrix),
      completedSentences: completedSentences ?? this.completedSentences,
      adaptiveFocusLetters: adaptiveFocusLetters ?? this.adaptiveFocusLetters,
      totalPracticeSeconds: seconds < 0 ? 0 : seconds,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MorseLearningProfile &&
      deepEquals(other.curriculumOrder, curriculumOrder) &&
      other.currentBlockIndex == currentBlockIndex &&
      other.currentPhase == currentPhase &&
      deepEquals(other.unlockedLetters, unlockedLetters) &&
      deepEquals(other.letterStats, letterStats) &&
      deepEquals(other.confusionMatrix, confusionMatrix) &&
      deepEquals(other.completedSentences, completedSentences) &&
      deepEquals(other.adaptiveFocusLetters, adaptiveFocusLetters) &&
      other.totalPracticeSeconds == totalPracticeSeconds;

  @override
  int get hashCode => Object.hash(
        deepHash(curriculumOrder),
        currentBlockIndex,
        currentPhase,
        deepHash(unlockedLetters),
        deepHash(letterStats),
        deepHash(confusionMatrix),
        deepHash(completedSentences),
        deepHash(adaptiveFocusLetters),
        totalPracticeSeconds,
      );

  @override
  String toString() => 'MorseLearningProfile(${toJson()})';
}
