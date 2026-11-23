// ignore_for_file: use_null_aware_elements
import '../datamodels/drill_attempt.dart';
import '../datamodels/json_helpers.dart';

/// Weekly learning summary stored at `users/{uid}/weekly_summaries/{weekId}`.
class WeeklySummary {
  final String weekId; // ISO week, e.g. '2025-W07'
  final double avgResponseLatencyMs; // >= 0
  final double accuracyTwoLetterPct; // 0..100
  final double accuracyThreeLetterPct; // 0..100
  final double levenshteinTrend; // second-half mean minus first-half mean
  final int attemptCount; // >= 0

  const WeeklySummary({
    required this.weekId,
    this.avgResponseLatencyMs = 0,
    this.accuracyTwoLetterPct = 0,
    this.accuracyThreeLetterPct = 0,
    this.levenshteinTrend = 0,
    this.attemptCount = 0,
  });

  factory WeeklySummary.fromJson(Map<String, dynamic> json) => WeeklySummary(
        weekId: readString(json['weekId'], fallback: '', maxLength: 16),
        avgResponseLatencyMs: readDouble(json['avgResponseLatencyMs'],
            fallback: 0, min: 0),
        accuracyTwoLetterPct: readDouble(json['accuracyTwoLetterPct'],
            fallback: 0, min: 0, max: 100),
        accuracyThreeLetterPct: readDouble(json['accuracyThreeLetterPct'],
            fallback: 0, min: 0, max: 100),
        levenshteinTrend:
            readDouble(json['levenshteinTrend'], fallback: 0, min: -1, max: 1),
        attemptCount: readInt(json['attemptCount'], fallback: 0, min: 0),
      );

  Map<String, dynamic> toJson() => {
        'weekId': weekId,
        'avgResponseLatencyMs': avgResponseLatencyMs,
        'accuracyTwoLetterPct': accuracyTwoLetterPct,
        'accuracyThreeLetterPct': accuracyThreeLetterPct,
        'levenshteinTrend': levenshteinTrend,
        'attemptCount': attemptCount,
      };

  WeeklySummary copyWith({
    String? weekId,
    double? avgResponseLatencyMs,
    double? accuracyTwoLetterPct,
    double? accuracyThreeLetterPct,
    double? levenshteinTrend,
    int? attemptCount,
  }) =>
      WeeklySummary.fromJson({
        ...toJson(),
        if (weekId != null) 'weekId': weekId,
        if (avgResponseLatencyMs != null)
          'avgResponseLatencyMs': avgResponseLatencyMs,
        if (accuracyTwoLetterPct != null)
          'accuracyTwoLetterPct': accuracyTwoLetterPct,
        if (accuracyThreeLetterPct != null)
          'accuracyThreeLetterPct': accuracyThreeLetterPct,
        if (levenshteinTrend != null) 'levenshteinTrend': levenshteinTrend,
        if (attemptCount != null) 'attemptCount': attemptCount,
      });

  @override
  bool operator ==(Object other) =>
      other is WeeklySummary &&
      other.weekId == weekId &&
      other.avgResponseLatencyMs == avgResponseLatencyMs &&
      other.accuracyTwoLetterPct == accuracyTwoLetterPct &&
      other.accuracyThreeLetterPct == accuracyThreeLetterPct &&
      other.levenshteinTrend == levenshteinTrend &&
      other.attemptCount == attemptCount;

  @override
  int get hashCode => Object.hash(weekId, avgResponseLatencyMs,
      accuracyTwoLetterPct, accuracyThreeLetterPct, levenshteinTrend,
      attemptCount);

  @override
  String toString() => 'WeeklySummary(${toJson()})';
}

/// Pure, deterministic weekly summary computation.
class WeeklySummaryCalculator {
  const WeeklySummaryCalculator._();

  /// Uses only attempts with timestamp in (now - 7 days, now]. Input order
  /// does not matter. With no attempts in the window every number is 0.
  static WeeklySummary compute(List<DrillAttempt> attempts, DateTime now) {
    final nowUtc = now.toUtc();
    final start = nowUtc.subtract(const Duration(days: 7));
    final inWindow = attempts.where((a) {
      final t = a.timestamp.toUtc();
      return t.isAfter(start) && !t.isAfter(nowUtc);
    }).toList()
      ..sort((a, b) {
        final c = a.timestamp.compareTo(b.timestamp);
        if (c != 0) return c;
        final i = a.id.compareTo(b.id);
        if (i != 0) return i;
        // Tie-breakers keep the order total for identical (timestamp, id).
        final l = a.normalizedLevenshtein.compareTo(b.normalizedLevenshtein);
        if (l != 0) return l;
        final d = a.responseDurationMs.compareTo(b.responseDurationMs);
        if (d != 0) return d;
        return (a.isExactMatch ? 1 : 0).compareTo(b.isExactMatch ? 1 : 0);
      });

    final id = weekId(nowUtc);
    final n = inWindow.length;
    if (n == 0) return WeeklySummary(weekId: id);

    var latencySum = 0;
    for (final a in inWindow) {
      latencySum += a.responseDurationMs;
    }

    var trend = 0.0;
    if (n >= 2) {
      final half = n ~/ 2;
      trend = _mean(inWindow.sublist(half)) - _mean(inWindow.sublist(0, half));
    }

    return WeeklySummary(
      weekId: id,
      avgResponseLatencyMs: latencySum / n,
      accuracyTwoLetterPct: _accuracy(inWindow, 2),
      accuracyThreeLetterPct: _accuracy(inWindow, 3),
      levenshteinTrend: trend,
      attemptCount: n,
    );
  }

  static double _mean(List<DrillAttempt> list) {
    var sum = 0.0;
    for (final a in list) {
      sum += a.normalizedLevenshtein;
    }
    return sum / list.length;
  }

  static double _accuracy(List<DrillAttempt> list, int wordLength) {
    var total = 0;
    var correct = 0;
    for (final a in list) {
      if (a.wordLength != wordLength) continue;
      total++;
      if (a.isExactMatch) correct++;
    }
    if (total == 0) return 0;
    return correct * 100.0 / total;
  }

  /// ISO 8601 week id of [t] (UTC), e.g. '2025-W07'.
  static String weekId(DateTime t) {
    final d = t.toUtc();
    final date = DateTime.utc(d.year, d.month, d.day);
    // Thursday of the current ISO week decides the ISO year.
    final thursday = date.add(Duration(days: 4 - date.weekday));
    final jan1 = DateTime.utc(thursday.year, 1, 1);
    final week = (thursday.difference(jan1).inDays ~/ 7) + 1;
    final w = week.toString().padLeft(2, '0');
    return '${thursday.year}-W$w';
  }
}
