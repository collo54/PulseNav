import 'package:flutter_test/flutter_test.dart' show expect, isTrue, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/message_buffer.dart';

void main() {
  // Feature: tactile-keyboard, Property 6: delete and clear on an empty
  // buffer are no-ops.
  property('delete and clear on an empty buffer are no-ops', () {
    forAll(
      list(integer(min: 0, max: 1), minLength: 1, maxLength: 20),
      (ops) {
        const empty = MessageBuffer.empty();
        var buffer = empty;
        for (final op in ops) {
          buffer = op == 0 ? buffer.deleteLast() : buffer.clear();
          expect(identical(buffer, empty), isTrue);
          expect(buffer, equals(empty));
          expect(buffer.text, '');
          expect(buffer.length, 0);
        }
      },
      maxExamples: 100,
    );
  });
}
