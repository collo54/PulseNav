import 'package:flutter_test/flutter_test.dart' show expect, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/destination_volume_action.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';

void main() {
  // Feature: incoming-message-reader, Property 7: Destination volume action
  // decision order.
  // **Validates: Requirements 9.9**
  property('decide follows repeat, other key, direction order', () {
    forAll(
      combine3(
        integer(min: 0, max: 5),
        boolean(),
        boolean(),
      ),
      (t) {
        final repeat = t.$1;
        final other = t.$2;
        final up = t.$3;
        final direction =
            up ? VolumeKeyDirection.up : VolumeKeyDirection.down;
        final actual = DestinationVolumeAction.decide(
          direction: direction,
          repeatCount: repeat,
          otherKeyDown: other,
        );
        final DestinationVolumeActionKind expected;
        if (repeat > 0 || other) {
          expected = DestinationVolumeActionKind.ignore;
        } else {
          expected = up
              ? DestinationVolumeActionKind.previousOption
              : DestinationVolumeActionKind.nextOption;
        }
        expect(actual, equals(expected));
        // Deterministic: same inputs, same result.
        expect(
          DestinationVolumeAction.decide(
            direction: direction,
            repeatCount: repeat,
            otherKeyDown: other,
          ),
          equals(actual),
        );
      },
      maxExamples: 200,
    );
  });
}
