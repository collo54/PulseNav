import 'package:flutter_test/flutter_test.dart' show expect, equals, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_character_list.dart';
import 'package:pulsenav/core/summary_sanitizer.dart';

void _check(String body) {
  final allowed = {...KeyboardCharacterList.characters, ' '};
  final first = SummaryFallback.fallback(body);
  final second = SummaryFallback.fallback(body);
  expect(first, equals(second));
  for (final rune in first.runes) {
    expect(allowed.contains(String.fromCharCode(rune)), isTrue);
  }
  final sanitized = SummarySanitizer.sanitize(body);
  if (sanitized == null) {
    expect(first, equals('NEW MESSAGE'));
  } else {
    expect(first, equals(sanitized));
    expect(first == 'NEW MESSAGE' && sanitized != 'NEW MESSAGE', equals(false));
  }
}

void main() {
  // Feature: incoming-message-reader, Property 2: Summary fallback determinism
  // **Validates: Requirements 7.12, 7.13**
  property('arbitrary Unicode bodies give a deterministic supported fallback',
      () {
    forAll(
      string(maxLength: 300),
      _check,
      maxExamples: 100,
    );
  });

  property('bodies of supported characters, spaces and marks', () {
    final chars = [
      ...KeyboardCharacterList.characters,
      ' ',
      '\u0301',
      'é',
      '日',
    ];
    forAll(
      list(integer(min: 0, max: chars.length - 1), maxLength: 300),
      (idx) => _check(idx.map((i) => chars[i]).join()),
      maxExamples: 100,
    );
  });
}
