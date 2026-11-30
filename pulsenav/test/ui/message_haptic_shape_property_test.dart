import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/ui/message_haptic_signatures.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

List<int> _kotlinArray(String src, String name, String fn) {
  final m = RegExp('val $name\\s*:[^=]*=\\s*$fn\\(([^)]*)\\)').firstMatch(src);
  if (m == null) fail('$name not found in HapticPatterns.kt');
  return m
      .group(1)!
      .split(',')
      .map((s) => int.parse(s.trim().replaceAll(RegExp(r'[Ll]$'), '')))
      .toList();
}

void main() {
  final cues = <String, HapticWaveform Function()>{
    'messageReady': MessageHapticSignatures.messageReady,
    'destinationOpened': MessageHapticSignatures.destinationOpened,
    'replySent': MessageHapticSignatures.replySent,
    'handoffLaunched': MessageHapticSignatures.handoffLaunched,
    'handoffReturned': MessageHapticSignatures.handoffReturned,
    'actionFailed': MessageHapticSignatures.actionFailed,
  };

  final expected = <String, (List<int>, List<int>)>{
    'messageReady': ([60, 50, 60, 50, 350], [255, 0, 255, 0, 160]),
    'destinationOpened': ([150, 60, 150], [200, 0, 200]),
    'replySent': ([300, 100, 300], [255, 0, 255]),
    'handoffLaunched': ([500, 120, 100], [160, 0, 255]),
    'handoffReturned': ([100, 100, 500], [255, 0, 120]),
    'actionFailed': ([500, 100, 500, 100, 500], [255, 0, 255, 0, 255]),
  };

  // Feature: incoming-message-reader, Property 18
  // **Validates: Requirements 8.8**
  group('Property 18: message cue shape invariant', () {
    test('six exact values', () {
      for (final e in expected.entries) {
        final w = cues[e.key]!();
        expect(w.timings, e.value.$1, reason: e.key);
        expect(w.amplitudes, e.value.$2, reason: e.key);
      }
    });

    property('shape holds and a second call returns an equal waveform', () {
      forAll(constantFrom(cues.keys.toList()), (n) {
        final w = cues[n]!();
        expect(w.timings.length, w.amplitudes.length, reason: n);
        expect(w.timings.length.isOdd, isTrue, reason: n);
        for (final t in w.timings) {
          expect(t, greaterThan(0), reason: n);
        }
        for (var i = 0; i < w.amplitudes.length; i++) {
          if (i.isOdd) {
            expect(w.amplitudes[i], 0, reason: n);
          } else {
            expect(w.amplitudes[i], inInclusiveRange(1, 255), reason: n);
          }
        }
        expect(cues[n]!(), w, reason: n);
      }, maxExamples: 30);
    });

    test('messageReady arrays match Kotlin HapticPatterns.MESSAGE_READY_*', () {
      final file = File(
          'android/app/src/main/kotlin/com/pulsenav/app/haptics/HapticPatterns.kt');
      final src = file.readAsStringSync();
      final w = MessageHapticSignatures.messageReady();
      expect(_kotlinArray(src, 'MESSAGE_READY_TIMINGS', 'longArrayOf'),
          w.timings);
      expect(_kotlinArray(src, 'MESSAGE_READY_AMPLITUDES', 'intArrayOf'),
          w.amplitudes);
    });
  });
}
