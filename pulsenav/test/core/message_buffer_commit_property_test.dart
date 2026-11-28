import 'package:flutter_test/flutter_test.dart' show expect, equals, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/message_buffer.dart';

void main() {
  // Feature: tactile-keyboard, Property 5: Message buffer commit invariant.
  // **Validates: Requirements 6.6, 6.8**
  property('buffer text equals committed chars in order, length at most 100',
      () {
    forAll(
      list(integer(min: 0, max: 35), minLength: 0, maxLength: 150),
      (codes) {
        const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
        final chars = codes.map((c) => alphabet[c]).toList();
        var buffer = const MessageBuffer.empty();
        for (var i = 0; i < chars.length; i++) {
          final before = buffer;
          final next = before.commit(chars[i]);
          if (before.isFull) {
            // Committing onto a full buffer leaves it unchanged.
            expect(identical(next, before), isTrue);
            expect(next, equals(before));
          } else {
            // Immutability (6.8): the previous value is untouched.
            expect(before.length, i);
            expect(next.length, i + 1);
          }
          buffer = next;
          expect(buffer.length <= MessageBuffer.maxLength, isTrue);
        }
        final expected =
            chars.take(MessageBuffer.maxLength).join();
        expect(buffer.text, expected);
        expect(buffer.length, expected.length);
      },
      maxExamples: 100,
    );
  });
}
