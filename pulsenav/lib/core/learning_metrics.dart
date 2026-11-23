import '../datamodels/drill_attempt.dart';
import '../datamodels/morse_learning_profile.dart';
import 'app_constants.dart';

/// Pure learning-mode math: edit distance, confusion matrix, mastery and
/// block unlock. No Flutter or Firebase dependencies.
class LearningMetrics {
  const LearningMetrics._();

  /// Classic Levenshtein edit distance (insert, delete, substitute = 1).
  static int levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var prev = List<int>.generate(b.length + 1, (j) => j);
    var cur = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      cur[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        var v = prev[j] + 1;
        if (cur[j - 1] + 1 < v) v = cur[j - 1] + 1;
        if (prev[j - 1] + cost < v) v = prev[j - 1] + cost;
        cur[j] = v;
      }
      final t = prev;
      prev = cur;
      cur = t;
    }
    return prev[b.length];
  }

  /// levenshtein(expected, responded) / expected.length, clamped to [0, 1].
  /// Empty expected: 0 if responded is empty, otherwise 1.
  static double normalizedLevenshtein(String expected, String responded) {
    if (expected.isEmpty) return responded.isEmpty ? 0.0 : 1.0;
    final d = levenshtein(expected, responded) / expected.length;
    return d < 0 ? 0.0 : (d > 1 ? 1.0 : d);
  }

  /// Returns a new matrix. Increments `[expected[i]][responded[i]]` for each
  /// `i < min(len)` where the uppercased characters differ. Does not mutate
  /// [matrix].
  static Map<String, Map<String, int>> updateConfusion(
    Map<String, Map<String, int>> matrix,
    String expected,
    String responded,
  ) {
    final out = <String, Map<String, int>>{
      for (final e in matrix.entries) e.key: Map<String, int>.from(e.value),
    };
    final exp = expected.toUpperCase();
    final res = responded.toUpperCase();
    final n = exp.length < res.length ? exp.length : res.length;
    for (var i = 0; i < n; i++) {
      if (exp[i] == res[i]) continue;
      final row = out.putIfAbsent(exp[i], () => <String, int>{});
      row[res[i]] = (row[res[i]] ?? 0) + 1;
    }
    return out;
  }

  /// Folds a drill attempt into the profile: per-letter mastery, confusion
  /// matrix and practice time. Block index and unlocked letters are not
  /// changed here; see [applyBlockResult].
  static MorseLearningProfile applyAttempt(
    MorseLearningProfile p,
    DrillAttempt a,
  ) {
    final exp = a.expectedText.toUpperCase();
    final res = a.respondedText.toUpperCase();
    final letterCount = exp.split('').where(_isLetter).length;
    final perLetterMs =
        letterCount == 0 ? 0 : (a.responseDurationMs / letterCount).round();

    final stats = Map<String, LetterMastery>.from(p.letterStats);
    for (var i = 0; i < exp.length; i++) {
      final ch = exp[i];
      if (!_isLetter(ch)) continue;
      final old = stats[ch] ?? const LetterMastery();
      final ok = i < res.length && res[i] == ch;
      stats[ch] = old.copyWith(
        attempts: old.attempts + 1,
        correct: old.correct + (ok ? 1 : 0),
        totalResponseMs: old.totalResponseMs + perLetterMs,
        lastPracticedAt: a.timestamp,
      );
    }

    return p.copyWith(
      letterStats: Map.unmodifiable(stats),
      confusionMatrix: updateConfusion(p.confusionMatrix, exp, res),
      totalPracticeSeconds:
          p.totalPracticeSeconds + (a.responseDurationMs / 1000).round(),
    );
  }

  /// True when [accuracy] (0..1) is at least [passRate].
  static bool blockPassed(double accuracy, double passRate) =>
      accuracy >= passRate;

  /// Letters of blocks `0..blockIndex` (clamped to the valid range), in block
  /// order.
  static List<String> lettersThroughBlock(int blockIndex) {
    final last = blockIndex < 0
        ? 0
        : (blockIndex >= kBlocks.length ? kBlocks.length - 1 : blockIndex);
    return [
      for (var i = 0; i <= last; i++) ...kBlocks[i].split(''),
    ];
  }

  /// Applies a Block Test result. On pass at block `i < 8` the next profile has
  /// `currentBlockIndex == i + 1` and `unlockedLetters` equal to the letters of
  /// blocks `0..i+1`. On fail, or at the last block, the profile is returned
  /// unchanged.
  static MorseLearningProfile applyBlockResult(
    MorseLearningProfile p,
    double accuracy,
    double passRate,
  ) {
    final i = p.currentBlockIndex;
    if (!blockPassed(accuracy, passRate) ||
        i >= MorseLearningProfile.maxBlockIndex) {
      return p;
    }
    return p.copyWith(
      currentBlockIndex: i + 1,
      unlockedLetters: lettersThroughBlock(i + 1),
    );
  }

  /// Play Suffix Only: the part of [expected] not yet entered. If [entered] is
  /// not a prefix of [expected], the suffix after the common prefix length
  /// (capped to [expected]) is still returned from `entered.length`.
  static String suffixToReplay(String expected, String entered) {
    if (entered.length >= expected.length) return '';
    return expected.substring(entered.length);
  }

  static bool _isLetter(String ch) {
    if (ch.isEmpty) return false;
    final c = ch.codeUnitAt(0);
    return c >= 65 && c <= 90;
  }
}
