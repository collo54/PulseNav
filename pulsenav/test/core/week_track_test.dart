import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/week_track.dart';

/// Local Monday 00:00 of the week that contains [t].
DateTime _monday(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day - (l.weekday - DateTime.monday));
}

void main() {
  test('Wednesday attempts mark only Wednesday', () {
    // 2025-01-15 is a Wednesday.
    final now = DateTime(2025, 1, 15, 12);
    final days = WeekTrack.practicedDays([DateTime(2025, 1, 15, 8)], now);
    expect(days, [false, false, true, false, false, false, false]);
  });

  test('attempts outside the current week change nothing', () {
    final now = DateTime(2025, 1, 15, 12);
    final days = WeekTrack.practicedDays([
      DateTime(2025, 1, 12, 23, 59), // previous Sunday
      DateTime(2025, 1, 20, 0, 0), // next Monday
    ], now);
    expect(days, everyElement(isFalse));
  });

  test('Monday 00:00 and Sunday 23:59 belong to the week', () {
    final now = DateTime(2025, 1, 15, 12);
    final days = WeekTrack.practicedDays([
      DateTime(2025, 1, 13),
      DateTime(2025, 1, 19, 23, 59),
    ], now);
    expect(days, [true, false, false, false, false, false, true]);
  });

  // Feature: pulsenav-tactile-reader, Property 43: Week track equals the distinct local weekdays of the current week
  // **Validates: Requirements 10.25, 10.26**
  property('Property 43: week track equals the distinct local weekdays', () {
    final base = DateTime(2025, 1, 1, 12);
    forAll(
      combine2(
        integer(min: 0, max: 60 * 24 * 21), // now: minutes after base
        list(integer(min: -60 * 24 * 30, max: 60 * 24 * 45), maxLength: 12),
      ),
      (v) {
        final now = base.add(Duration(minutes: v.$1));
        final times = [
          for (final m in v.$2) base.add(Duration(minutes: m)),
        ];
        final days = WeekTrack.practicedDays(times, now);
        expect(days.length, 7);

        final monday = _monday(now);
        final nextMonday =
            DateTime(monday.year, monday.month, monday.day + 7);
        final expected = List<bool>.filled(7, false);
        for (final t in times) {
          final l = t.toLocal();
          if (!l.isBefore(monday) && l.isBefore(nextMonday)) {
            expected[l.weekday - 1] = true;
          }
        }
        expect(days, expected);
        // Same inputs, same result.
        expect(WeekTrack.practicedDays(times, now), days);
        // Timestamps outside the week change nothing.
        final outside = [
          ...times,
          monday.subtract(const Duration(minutes: 1)),
          nextMonday,
        ];
        expect(WeekTrack.practicedDays(outside, now), days);
      },
      maxExamples: 200,
    );
  });
}
