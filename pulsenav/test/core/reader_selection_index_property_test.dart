import 'package:flutter_test/flutter_test.dart' show expect, equals, isNull, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/clamped_index.dart';

void main() {
  // Feature: incoming-message-reader, Property 6: Reader selection index
  // invariant.
  // **Validates: Requirements 6.15**
  property('Older/Newer sequences keep the index in range with no wraparound',
      () {
    forAll(
      combine2(
        integer(min: 0, max: 20),
        list(integer(min: 0, max: 1), maxLength: 80),
      ),
      (args) {
        final length = args.$1;
        final moves = args.$2; // 0 = Older (+1), 1 = Newer (-1)
        int? index = length == 0 ? null : 0;
        for (final m in moves) {
          final delta = m == 0 ? 1 : -1;
          final next = ClampedIndex.step(index ?? 0, length, delta);
          if (length == 0) {
            expect(next, isNull);
            index = null;
            continue;
          }
          expect(next != null && next >= 0 && next <= length - 1, isTrue);
          final atEnd = (delta > 0 && index == length - 1) ||
              (delta < 0 && index == 0);
          if (atEnd) {
            expect(next, equals(index));
          } else {
            expect(next, equals(index! + delta));
          }
          index = next;
        }
      },
      maxExamples: 100,
    );
  });
}
