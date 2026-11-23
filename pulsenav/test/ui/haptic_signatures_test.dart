import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/tactile_category.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

int _pulses(HapticWaveform w) => w.amplitudes.where((a) => a > 0).length;

/// Requirement 2.39: distinct when the pulse count differs, or some pulse or
/// gap duration differs by 10 ms or more, or some amplitude by 40 or more.
bool _distinct(HapticWaveform a, HapticWaveform b) {
  if (_pulses(a) != _pulses(b)) return true;
  if (a.timings.length != b.timings.length) return true;
  for (var i = 0; i < a.timings.length; i++) {
    if ((a.timings[i] - b.timings[i]).abs() >= 10) return true;
    if ((a.amplitudes[i] - b.amplitudes[i]).abs() >= 40) return true;
  }
  return false;
}

void main() {
  // The error pattern is three platform `HapticFeedback.heavyImpact()` calls
  // (`TactileFeedback.playStartupErrorPattern`), not a waveform, so it has no
  // timings and amplitudes to compare and is left out of the pairs.
  // `uncertainPrefix()` is added by task 9.17; its design value is used here.
  // The alignment tick and lock snap are native patterns (Kotlin constants).
  final others = <String, HapticWaveform>{
    for (var i = 1; i <= 4; i++) 'activityStart($i)': MorseHapticSignatures.activityStart(i),
    'resetSwipeBuzz': MorseHapticSignatures.resetSwipeBuzz(),
    for (final c in TactileCategory.values)
      if (MorseHapticSignatures.categoryPrefix(c).timings.isNotEmpty)
        'categoryPrefix(${c.name})': MorseHapticSignatures.categoryPrefix(c),
    'tryDeepVerifyHint': MorseHapticSignatures.tryDeepVerifyHint(),
    'uncertainPrefix (design value)': HapticWaveform(
      const [60, 80, 60, 80, 60],
      const [160, 0, 160, 0, 160],
    ),
    'alignment tick': HapticWaveform(const [20], const [60]),
    'lock snap': HapticWaveform(const [50], const [160]),
  };
  final newOnes = <String, HapticWaveform>{
    'pressConfirm': MorseHapticSignatures.pressConfirm(),
    'busyBuzz': MorseHapticSignatures.busyBuzz(),
    'readyPattern': MorseHapticSignatures.readyPattern(),
  };
  final all = <String, HapticWaveform>{...others, ...newOnes};

  // Feature: pulsenav-tactile-reader, Property 38
  // **Validates: Requirements 2.35, 2.36, 2.37, 2.38, 2.39**
  group('Property 38: new haptic builders are exact and distinct', () {
    test('exact values', () {
      final press = MorseHapticSignatures.pressConfirm();
      expect(press.timings, [40]);
      expect(press.amplitudes, [255]);
      final busy = MorseHapticSignatures.busyBuzz();
      expect(busy.timings, [150]);
      expect(busy.amplitudes, [150]);
      final ready = MorseHapticSignatures.readyPattern();
      expect(ready.timings, [60, 80, 250]);
      expect(ready.amplitudes, [180, 0, 255]);
    });

    property('a second call returns an equal value', () {
      forAll(constantFrom(['pressConfirm', 'busyBuzz', 'readyPattern']), (n) {
        HapticWaveform call() => switch (n) {
              'pressConfirm' => MorseHapticSignatures.pressConfirm(),
              'busyBuzz' => MorseHapticSignatures.busyBuzz(),
              _ => MorseHapticSignatures.readyPattern(),
            };
        expect(call(), call());
      }, maxExamples: 30);
    });

    test('every pair with a new pattern is distinct', () {
      final names = all.keys.toList();
      for (final n in newOnes.keys) {
        for (final other in names) {
          if (other == n) continue;
          expect(_distinct(newOnes[n]!, all[other]!), isTrue,
              reason: '$n vs $other');
        }
      }
    });

    test('the three new patterns are distinct from each other', () {
      final a = newOnes.values.toList();
      for (var i = 0; i < a.length; i++) {
        for (var j = i + 1; j < a.length; j++) {
          expect(_distinct(a[i], a[j]), isTrue);
        }
      }
    });
  });
}
