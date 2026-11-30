import 'package:flutter_test/flutter_test.dart' show expect, equals, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/clamped_index.dart';

void main() {
  // Feature: incoming-message-reader, Property 8: Destination option index
  // invariant.
  // **Validates: Requirements 9.20**
  property(
      'NextOption/PreviousOption sequences keep the index in range and '
      'unchanged at either end', () {
    forAll(
      combine2(
        integer(min: 1, max: 4),
        list(integer(min: 0, max: 1), maxLength: 80),
      ),
      (args) {
        final length = args.$1;
        final moves = args.$2; // 0 = NextOption (+1), 1 = PreviousOption (-1)
        var index = 0;
        for (final m in moves) {
          final delta = m == 0 ? 1 : -1;
          final next = ClampedIndex.step(index, length, delta)!;
          expect(next >= 0 && next <= length - 1, isTrue);
          final atEnd = (delta > 0 && index == length - 1) ||
              (delta < 0 && index == 0);
          expect(next, equals(atEnd ? index : index + delta));
          index = next;
        }
      },
      maxExamples: 100,
    );
  });
}
