import 'package:flutter_test/flutter_test.dart' show expect, equals, isNotNull;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_character_list.dart';
import 'package:pulsenav/core/keyboard_pager.dart';

void main() {
  // Feature: tactile-keyboard, Property 1: pager partition.
  // **Validates: Requirements 2.6, 2.7**
  property('11 pages hold all 41 characters exactly once; only page 11 has empty quadrants', () {
    final all = <String>[];
    for (var p = 1; p <= 11; p++) {
      final page = KeyboardPager.pageAt(p);
      expect(page, isNotNull);
      final hasEmpty = page!.quadrants.any((q) => q.isEmpty);
      expect(hasEmpty, equals(p == 11));
      all.addAll(page.quadrants.where((q) => q.isNotEmpty));
    }
    expect(all.length, equals(41));
    expect(all.toSet().length, equals(41));
    expect(all, equals(KeyboardCharacterList.characters));
  });

  property('every character appears on exactly one page for any chosen character', () {
    forAll(
      integer(min: 0, max: 40),
      (i) {
        final c = KeyboardCharacterList.characters[i];
        var count = 0;
        for (var p = 1; p <= 11; p++) {
          count += KeyboardPager.pageAt(p)!.quadrants.where((q) => q == c).length;
        }
        expect(count, equals(1));
      },
      maxExamples: 100,
    );
  });
}
