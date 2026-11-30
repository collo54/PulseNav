import 'package:flutter_test/flutter_test.dart' show expect, equals, isFalse, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_character_list.dart';
import 'package:pulsenav/core/summary_sanitizer.dart';

void _check(String? out) {
  if (out == null) return;
  final allowed = {...KeyboardCharacterList.characters, ' '};
  expect(out.isNotEmpty, isTrue);
  expect(out.length <= 40, isTrue);
  expect(out.startsWith(' '), isFalse);
  expect(out.endsWith(' '), isFalse);
  expect(out.contains('  '), isFalse);
  expect(out.split(' ').length <= 5, isTrue);
  for (final rune in out.runes) {
    expect(allowed.contains(String.fromCharCode(rune)), isTrue);
  }
  expect(SummarySanitizer.sanitize(out), equals(out));
}

void main() {
  // Feature: incoming-message-reader, Property 1: Summary sanitizer invariant
  // and idempotence.
  // **Validates: Requirements 7.9, 7.11**
  property('arbitrary Unicode strings sanitize to a valid shape', () {
    forAll(
      string(maxLength: 300),
      (s) => _check(SummarySanitizer.sanitize(s)),
      maxExamples: 100,
    );
  });

  property('strings of supported characters and spaces sanitize validly', () {
    final chars = [...KeyboardCharacterList.characters, ' '];
    forAll(
      list(integer(min: 0, max: chars.length - 1), maxLength: 300),
      (idx) {
        final s = idx.map((i) => chars[i]).join();
        _check(SummarySanitizer.sanitize(s));
      },
      maxExamples: 100,
    );
  });
}
