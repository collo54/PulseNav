import 'package:flutter_test/flutter_test.dart' show expect, isNotNull, isNull, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_pager.dart';

void main() {
  // Feature: tactile-keyboard, Property 2: pager bounds and limit result.
  // **Validates: Requirements 2.8, 4.11**
  property('page stays in 1..11 and limit is reported at the ends', () {
    forAll(
      combine2(
        integer(min: 1, max: 11),
        list(boolean(), maxLength: 60),
      ),
      (pair) {
        var page = pair.$1;
        for (final forward in pair.$2) {
          final (n, r) = forward ? KeyboardPager.next(page) : KeyboardPager.previous(page);
          expect(n >= 1 && n <= 11, equals(true));
          if (forward && page == 11) {
            expect(n, equals(11));
            expect(r, equals(PageStepResult.limit));
          } else if (!forward && page == 1) {
            expect(n, equals(1));
            expect(r, equals(PageStepResult.limit));
          } else {
            expect(r, equals(PageStepResult.changed));
            expect(n, equals(forward ? page + 1 : page - 1));
          }
          expect(KeyboardPager.pageAt(n), isNotNull);
          page = n;
        }
      },
      maxExamples: 100,
    );
  });

  property('pageAt returns null outside 1..11', () {
    forAll(
      integer(min: -1000, max: 1000),
      (p) {
        final inRange = p >= 1 && p <= 11;
        if (inRange) {
          expect(KeyboardPager.pageAt(p), isNotNull);
        } else {
          expect(KeyboardPager.pageAt(p), isNull);
        }
      },
      maxExamples: 100,
    );
  });
}
