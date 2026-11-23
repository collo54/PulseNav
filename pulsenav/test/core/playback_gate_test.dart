import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/playback_gate.dart';

/// Fake clock: time only moves when the test says so.
class _FakeClock {
  _FakeClock(this._now);
  DateTime _now;
  DateTime now() => _now;
  void advance(Duration d) => _now = _now.add(d);
}

void main() {
  // Feature: pulsenav-tactile-reader, Property 39
  // **Validates: Requirements 7.35**
  property('Property 39: playback gate delay', () {
    forAll(
      combine2(
        integer(min: -2000, max: 5000), // elapsed ms (negative: clock skew)
        integer(min: 0, max: 3000), // minGapMs
      ),
      (v) {
        final (elapsed, minGap) = v;
        final clock = _FakeClock(DateTime.utc(2026, 1, 1, 12));
        final pressAt = clock.now();
        clock.advance(Duration(milliseconds: elapsed));
        final resultAt = clock.now();
        final delay = PlaybackGate.delayBeforePlayback(
          pressAt,
          resultAt,
          minGapMs: minGap,
        );
        expect(delay.isNegative, isFalse);
        if (elapsed >= minGap) {
          expect(delay, Duration.zero);
        } else {
          expect(delay, Duration(milliseconds: minGap - elapsed));
        }
        // Playback never starts before pressAt + minGapMs.
        expect(
          resultAt.add(delay).isBefore(pressAt.add(Duration(milliseconds: minGap))),
          isFalse,
        );
      },
      maxExamples: 200,
    );
  });

  test('default 500 ms examples', () {
    final press = DateTime.utc(2026, 1, 1);
    Duration at(int ms) => PlaybackGate.delayBeforePlayback(
        press, press.add(Duration(milliseconds: ms)));
    expect(at(0), const Duration(milliseconds: 500));
    expect(at(200), const Duration(milliseconds: 300));
    expect(at(499), const Duration(milliseconds: 1));
    expect(at(500), Duration.zero);
    expect(at(2000), Duration.zero);
  });
}
