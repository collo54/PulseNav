import 'package:flutter_test/flutter_test.dart' show expect, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/message_buffer.dart';

void main() {
  // Feature: tactile-keyboard, Property 8: commit-then-delete round trip.
  // Validates: Requirements 7.10
  const alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789 .,?!';

  property('commit(c).deleteLast() equals b for buffers under 100 chars', () {
    forAll(
      combine2(
        list(integer(min: 0, max: alphabet.length - 1), maxLength: 99),
        integer(min: 0, max: alphabet.length - 1),
      ),
      (pair) {
        final (prefix, cIndex) = pair;
        var b = const MessageBuffer.empty();
        for (final i in prefix) {
          b = b.commit(alphabet[i]);
        }
        expect(b.length < MessageBuffer.maxLength, equals(true));

        final result = b.commit(alphabet[cIndex]).deleteLast();

        expect(result, equals(b));
        expect(result.text, b.text);
        expect(result.length, b.length);
      },
      maxExamples: 100,
    );
  });
}
