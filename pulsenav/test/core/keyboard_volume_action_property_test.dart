import 'package:flutter_test/flutter_test.dart' show expect, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/core/keyboard_volume_action.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';

void main() {
  // Feature: tactile-keyboard, Property 3: Volume action decision order.
  // **Validates: Requirements 4.4**
  property('decide follows repeat, other key, mode, direction order', () {
    forAll(
      combine4(
        integer(min: 0, max: 5),
        boolean(),
        integer(min: 0, max: KeyboardMode.values.length - 1),
        boolean(),
      ),
      (t) {
        final repeat = t.$1;
        final other = t.$2;
        final mode = KeyboardMode.values[t.$3];
        final up = t.$4;
        final direction =
            up ? VolumeKeyDirection.up : VolumeKeyDirection.down;
        final actual = KeyboardVolumeAction.decide(
          direction: direction,
          repeatCount: repeat,
          otherKeyDown: other,
          mode: mode,
        );
        final KeyboardVolumeActionKind expected;
        if (repeat > 0 || other || mode != KeyboardMode.compose) {
          expected = KeyboardVolumeActionKind.ignore;
        } else {
          expected = up
              ? KeyboardVolumeActionKind.pagePrevious
              : KeyboardVolumeActionKind.pageNext;
        }
        expect(actual, equals(expected));
      },
      maxExamples: 200,
    );
  });
}
