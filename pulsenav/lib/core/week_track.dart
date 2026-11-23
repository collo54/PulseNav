/// Read-only derivation of the Week_Track (requirements 10.25 and 10.26).
abstract final class WeekTrack {
  /// Seven flags, Monday first. A day is true when at least one of
  /// [attemptTimes], converted to local time, falls in the local calendar week
  /// (Monday 00:00 to the next Monday 00:00) that contains [now] and has that
  /// weekday. This is not the trailing 7-day window of the weekly summary.
  static List<bool> practicedDays(
    Iterable<DateTime> attemptTimes,
    DateTime now,
  ) {
    final localNow = now.toLocal();
    final monday = DateTime(localNow.year, localNow.month,
        localNow.day - (localNow.weekday - DateTime.monday));
    // Calendar arithmetic avoids a 23 or 25 hour day at a DST change.
    final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
    final days = List<bool>.filled(7, false);
    for (final t in attemptTimes) {
      final local = t.toLocal();
      if (local.isBefore(monday) || !local.isBefore(nextMonday)) continue;
      days[local.weekday - DateTime.monday] = true;
    }
    return days;
  }
}
