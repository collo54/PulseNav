import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/tactile_category.dart';
import 'package:pulsenav/ui/keyboard_haptic_signatures.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

int _pulses(HapticWaveform w) => w.amplitudes.where((a) => a > 0).length;

// Same rule as the Main_Spec distinctness test (haptic_signatures_test.dart,
// requirement 2.39), where it is file-private: distinct when the pulse count
// differs, or some pulse or gap duration differs by 10 ms or more, or some
// amplitude by 40 or more.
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
  final keyboard = <String, HapticWaveform Function()>{
    'pageNumberReady': KeyboardHapticSignatures.pageNumberReady,
    'scrollTick': KeyboardHapticSignatures.scrollTick,
    'limitPulse': KeyboardHapticSignatures.limitPulse,
    'committed': KeyboardHapticSignatures.committed,
    'deleted': KeyboardHapticSignatures.deleted,
    'cleared': KeyboardHapticSignatures.cleared,
    'formattedReady': KeyboardHapticSignatures.formattedReady,
    'sentShown': KeyboardHapticSignatures.sentShown,
    'offlineFallback': KeyboardHapticSignatures.offlineFallback,
    'emptyBuffer': KeyboardHapticSignatures.emptyBuffer,
  };

  final expected = <String, (List<int>, List<int>)>{
    'pageNumberReady': ([200, 100, 80], [200, 0, 200]),
    'scrollTick': ([30], [120]),
    'limitPulse': ([400], [255]),
    'committed': ([25, 40, 25], [255, 0, 255]),
    'deleted': ([250], [100]),
    'cleared': ([80, 60, 80, 60, 80], [255, 0, 180, 0, 100]),
    'formattedReady': ([120, 80, 300], [150, 0, 255]),
    'sentShown': (
      [40, 40, 40, 40, 40, 40, 200],
      [200, 0, 200, 0, 200, 0, 255]
    ),
    'offlineFallback': ([120, 200, 120, 200, 120], [120, 0, 120, 0, 120]),
    'emptyBuffer': ([90], [60]),
  };

  final existing = <String, HapticWaveform>{
    for (var i = 1; i <= 4; i++)
      'activityStart($i)': MorseHapticSignatures.activityStart(i),
    'resetSwipeBuzz': MorseHapticSignatures.resetSwipeBuzz(),
    'tryDeepVerifyHint': MorseHapticSignatures.tryDeepVerifyHint(),
    // Not yet in MorseHapticSignatures; design value, as in the Main_Spec test.
    'uncertainPrefix (design value)': HapticWaveform(
      const [60, 80, 60, 80, 60],
      const [160, 0, 160, 0, 160],
    ),
    'pressConfirm': MorseHapticSignatures.pressConfirm(),
    'busyBuzz': MorseHapticSignatures.busyBuzz(),
    'readyPattern': MorseHapticSignatures.readyPattern(),
    for (final c in TactileCategory.values)
      if (MorseHapticSignatures.categoryPrefix(c).timings.isNotEmpty)
        'categoryPrefix(${c.name})': MorseHapticSignatures.categoryPrefix(c),
    // Native patterns (Kotlin constants).
    'alignment tick': HapticWaveform(const [20], const [60]),
    'lock snap': HapticWaveform(const [50], const [160]),
  };

  // Feature: tactile-keyboard, Property 10
  // **Validates: Requirements 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.8, 12.9, 12.10, 12.11, 12.15**
  group('Property 10: keyboard cue builders are exact and mutually distinct',
      () {
    test('exact values', () {
      for (final e in expected.entries) {
        final w = keyboard[e.key]!();
        expect(w.timings, e.value.$1, reason: e.key);
        expect(w.amplitudes, e.value.$2, reason: e.key);
      }
    });

    property('a second call returns an equal value', () {
      forAll(constantFrom(keyboard.keys.toList()), (n) {
        expect(keyboard[n]!(), keyboard[n]!());
      }, maxExamples: 30);
    });

    test('pulses are 1..255 and gaps are 0', () {
      for (final e in keyboard.entries) {
        final w = e.value();
        expect(w.timings.length, w.amplitudes.length, reason: e.key);
        for (var i = 0; i < w.amplitudes.length; i++) {
          if (i.isEven) {
            expect(w.amplitudes[i], inInclusiveRange(1, 255), reason: e.key);
          } else {
            expect(w.amplitudes[i], 0, reason: e.key);
          }
        }
      }
    });

    test('every keyboard cue is distinct from every other pattern', () {
      final all = <String, HapticWaveform>{
        ...existing,
        for (final e in keyboard.entries) e.key: e.value(),
      };
      final names = all.keys.toList();
      for (final k in keyboard.keys) {
        for (final other in names) {
          if (other == k) continue;
          expect(_distinct(all[k]!, all[other]!), isTrue,
              reason: '$k vs $other');
        }
      }
    });
  });
}
