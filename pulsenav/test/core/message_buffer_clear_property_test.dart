import 'package:flutter_test/flutter_test.dart' show expect, isTrue, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/message_buffer.dart';

void main() {
  // Feature: tactile-keyboard, Property 7: clear idempotence.
  // **Validates: Requirements 7.9**
  property('clear leaves the buffer empty and is idempotent', () {
    forAll(
      list(integer(min: 0, max: 25), maxLength: 30),
      (codes) {
        var buffer = const MessageBuffer.empty();
        for (final c in codes) {
          buffer = buffer.commit(String.fromCharCode(65 + c));
        }

        final once = buffer.clear();
        expect(once.isEmpty, isTrue);
        expect(once.text, '');
        expect(once.length, 0);
        expect(once, equals(const MessageBuffer.empty()));

        final twice = once.clear();
        expect(twice.isEmpty, isTrue);
        expect(twice.text, '');
        expect(twice.length, 0);
        expect(twice, equals(once));
      },
      maxExamples: 100,
    );
  });
}
