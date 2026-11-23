import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/progress_segments.dart';

void main() {
  test('examples', () {
    expect(progressSegments(3, 0), [
      SegmentState.current,
      SegmentState.upcoming,
      SegmentState.upcoming,
    ]);
    expect(progressSegments(3, 3), everyElement(SegmentState.done));
    expect(progressSegments(0, 0), isEmpty);
    expect(progressSegments(-4, 2), isEmpty);
    expect(progressSegments(2, -5), [SegmentState.current, SegmentState.upcoming]);
    expect(progressSegments(1, 1), [SegmentState.done]);
  });

  // Feature: pulsenav-tactile-reader, Property 42: Progress segments partition the block
  // **Validates: Requirements 10.19, 10.20**
  property('Property 42: progress segments partition the block', () {
    forAll(
      combine2(integer(min: 1, max: 40), integer(min: 0, max: 39)),
      (v) {
        final n = v.$1;
        final i = v.$2 % n;
        final s = progressSegments(n, i);
        expect(s.length, n);
        expect(s.where((e) => e == SegmentState.done).length, i);
        expect(s.where((e) => e == SegmentState.current).length, 1);
        expect(s.where((e) => e == SegmentState.upcoming).length, n - 1 - i);
        expect(s.take(i), everyElement(SegmentState.done));
        expect(s[i], SegmentState.current);
        expect(s.skip(i + 1), everyElement(SegmentState.upcoming));
      },
      maxExamples: 200,
    );
  });
}
