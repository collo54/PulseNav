import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/low_confidence.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

void main() {
  group('LowConfidence', () {
    test('confidence boundaries', () {
      expect(LowConfidence.isLowConfidence('EXIT', 0.29), isTrue);
      expect(LowConfidence.isLowConfidence('EXIT', 0.3), isFalse);
      expect(LowConfidence.isLowConfidence('EXIT', 0.0), isTrue);
      expect(LowConfidence.isLowConfidence('EXIT', 1.0), isFalse);
    });

    test('placeholders in any case, empty and whitespace', () {
      for (final t in [
        'UNKNOWN', 'unknown', 'Unknown', 'BLANK', 'blank', 'NO TEXT',
        'no text', 'No Text', '', '   ', '  unknown \n'
      ]) {
        expect(LowConfidence.isLowConfidence(t, 0.99), isTrue, reason: t);
      }
      expect(LowConfidence.isLowConfidence('NO TEXTS', 0.99), isFalse);
    });
  });

  group('tryDeepVerifyHint', () {
    test('values', () {
      final h = MorseHapticSignatures.tryDeepVerifyHint();
      expect(h.timings, [300, 150, 300]);
      expect(h.amplitudes, [200, 0, 200]);
    });

    test('distinct from other patterns and deterministic', () {
      final h = MorseHapticSignatures.tryDeepVerifyHint();
      for (var i = 1; i <= 4; i++) {
        expect(h, isNot(MorseHapticSignatures.activityStart(i)));
      }
      expect(h, isNot(MorseHapticSignatures.resetSwipeBuzz()));
      expect(h, MorseHapticSignatures.tryDeepVerifyHint());
    });
  });

  // Feature: pulsenav-tactile-reader, Property 32 (classification part)
  // **Validates: Requirements 2.29**
  property('Property 32: isLowConfidence matches its definition', () {
    forAll(
      combine2(
        string(maxLength: 12),
        float(min: 0.0, max: 1.0, nan: false, infinity: false),
      ),
      (v) {
        final (text, c) = v;
        final t = text.trim().toUpperCase();
        final expected =
            c < 0.3 || t == '' || t == 'UNKNOWN' || t == 'BLANK' || t == 'NO TEXT';
        expect(LowConfidence.isLowConfidence(text, c), expected);
      },
    );
  });
}
