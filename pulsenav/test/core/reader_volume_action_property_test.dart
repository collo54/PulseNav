import 'package:flutter_test/flutter_test.dart' show expect, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/reader_volume_action.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';

void main() {
  // Feature: incoming-message-reader, Property 5: Reader volume action decision order.
  // **Validates: Requirements 6.12**
  property('decide follows repeat, other key, summarizing, direction order', () {
    forAll(
      combine4(
        integer(min: 0, max: 5),
        boolean(),
        integer(min: 0, max: ReaderMode.values.length - 1),
        boolean(),
      ),
      (t) {
        final repeat = t.$1;
        final other = t.$2;
        final mode = ReaderMode.values[t.$3];
        final up = t.$4;
        final direction =
            up ? VolumeKeyDirection.up : VolumeKeyDirection.down;
        final actual = ReaderVolumeAction.decide(
          direction: direction,
          repeatCount: repeat,
          otherKeyDown: other,
          mode: mode,
        );
        final ReaderVolumeActionKind expected;
        if (repeat > 0 || other || mode == ReaderMode.summarizing) {
          expected = ReaderVolumeActionKind.ignore;
        } else {
          expected =
              up ? ReaderVolumeActionKind.newer : ReaderVolumeActionKind.older;
        }
        expect(actual, equals(expected));
        // Deterministic: same inputs give the same result.
        expect(
          ReaderVolumeAction.decide(
            direction: direction,
            repeatCount: repeat,
            otherKeyDown: other,
            mode: mode,
          ),
          equals(actual),
        );
      },
      maxExamples: 200,
    );
  });
}
