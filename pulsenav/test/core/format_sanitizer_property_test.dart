import 'package:flutter_test/flutter_test.dart' show expect, equals, isFalse, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/format_sanitizer.dart';
import 'package:pulsenav/core/keyboard_character_list.dart';

void _check(String? out) {
  if (out == null) return;
  final allowed = {...KeyboardCharacterList.characters, ' '};
  expect(out.isNotEmpty, isTrue);
  expect(out.length <= 120, isTrue);
  expect(out.startsWith(' '), isFalse);
  expect(out.endsWith(' '), isFalse);
  expect(out.contains('  '), isFalse);
  for (final rune in out.runes) {
    expect(allowed.contains(String.fromCharCode(rune)), isTrue);
  }
  expect(FormatSanitizer.sanitize(out), equals(out));
}

void main() {
  // Feature: tactile-keyboard, Property 9: Format sanitizer invariant and
  // idempotence.
  // **Validates: Requirements 9.6, 9.7, 9.8**
  property('arbitrary Unicode strings sanitize to a valid shape', () {
    forAll(
      string(maxLength: 300),
      (s) => _check(FormatSanitizer.sanitize(s)),
      maxExamples: 100,
    );
  });

  property('strings of supported characters and spaces sanitize validly', () {
    final chars = [...KeyboardCharacterList.characters, ' '];
    forAll(
      list(integer(min: 0, max: chars.length - 1), maxLength: 300),
      (idx) {
        final s = idx.map((i) => chars[i]).join();
        _check(FormatSanitizer.sanitize(s));
      },
      maxExamples: 100,
    );
  });
}
