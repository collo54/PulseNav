import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/tactile_category.dart';
import 'package:pulsenav/ui/keyboard_haptic_signatures.dart';
import 'package:pulsenav/ui/message_haptic_signatures.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

// Timing-only rule of Property 17 (amplitudes ignored): distinct when the
// timings lists differ in length, or an entry at the same index differs by
// 10 ms or more. Extends the helper of
// keyboard_haptic_signatures_property_test.dart, where it is file-private.
bool _distinctByTiming(HapticWaveform a, HapticWaveform b) {
  if (a.timings.length != b.timings.length) return true;
  for (var i = 0; i < a.timings.length; i++) {
    if ((a.timings[i] - b.timings[i]).abs() >= 10) return true;
  }
  return false;
}

void main() {
  final message = <String, HapticWaveform>{
    'messageReady': MessageHapticSignatures.messageReady(),
    'destinationOpened': MessageHapticSignatures.destinationOpened(),
    'replySent': MessageHapticSignatures.replySent(),
    'handoffLaunched': MessageHapticSignatures.handoffLaunched(),
    'handoffReturned': MessageHapticSignatures.handoffReturned(),
    'actionFailed': MessageHapticSignatures.actionFailed(),
  };

  final keyboard = <String, HapticWaveform>{
    'pageNumberReady': KeyboardHapticSignatures.pageNumberReady(),
    'scrollTick': KeyboardHapticSignatures.scrollTick(),
    'limitPulse': KeyboardHapticSignatures.limitPulse(),
    'committed': KeyboardHapticSignatures.committed(),
    'deleted': KeyboardHapticSignatures.deleted(),
    'cleared': KeyboardHapticSignatures.cleared(),
    'formattedReady': KeyboardHapticSignatures.formattedReady(),
    'sentShown': KeyboardHapticSignatures.sentShown(),
    'offlineFallback': KeyboardHapticSignatures.offlineFallback(),
    'emptyBuffer': KeyboardHapticSignatures.emptyBuffer(),
  };

  // The haptic error pattern is three HapticFeedback.heavyImpact() calls, not
  // a waveform, so it has no timings to compare (as in haptic_signatures_test).
  final existing = <String, HapticWaveform>{
    for (var i = 1; i <= 4; i++)
      'activityStart($i)': MorseHapticSignatures.activityStart(i),
    'resetSwipeBuzz': MorseHapticSignatures.resetSwipeBuzz(),
    'tryDeepVerifyHint': MorseHapticSignatures.tryDeepVerifyHint(),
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
    'alignment tick': HapticWaveform(const [20], const [60]),
    'lock snap': HapticWaveform(const [50], const [160]),
  };

  final sixteen = <String, HapticWaveform>{...keyboard, ...message};

  // Feature: incoming-message-reader, Property 17
  // **Validates: Requirements 8.7**
  group('Property 17: message cue distinctness by timing alone', () {
    test('there are sixteen cues', () {
      expect(sixteen.length, 16);
    });

    property('any two different cues among the sixteen differ in timing', () {
      final names = sixteen.keys.toList();
      forAll(
        combine2(constantFrom(names), constantFrom(names)),
        (pair) {
          final (a, b) = pair;
          if (a == b) return;
          expect(_distinctByTiming(sixteen[a]!, sixteen[b]!), isTrue,
              reason: '$a vs $b');
        },
        maxExamples: 200,
      );
    });

    property('a message cue differs in timing from every existing pattern', () {
      forAll(
        combine2(
          constantFrom(message.keys.toList()),
          constantFrom(existing.keys.toList()),
        ),
        (pair) {
          final (m, e) = pair;
          expect(_distinctByTiming(message[m]!, existing[e]!), isTrue,
              reason: '$m vs $e');
        },
        maxExamples: 200,
      );
    });

    test('exhaustive: all pairs', () {
      final names = sixteen.keys.toList();
      for (var i = 0; i < names.length; i++) {
        for (var j = i + 1; j < names.length; j++) {
          expect(_distinctByTiming(sixteen[names[i]]!, sixteen[names[j]]!),
              isTrue,
              reason: '${names[i]} vs ${names[j]}');
        }
      }
      for (final m in message.keys) {
        for (final e in existing.keys) {
          expect(_distinctByTiming(message[m]!, existing[e]!), isTrue,
              reason: '$m vs $e');
        }
      }
    });
  });
}
