import 'package:flutter_test/flutter_test.dart' show expect, equals;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/contact_volume_action.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';

void main() {
  // Feature: incoming-message-reader, Property 9: Contact volume action
  // decision order.
  // **Validates: Requirements 12.9**
  property('decide follows repeat, other key, mode, direction order', () {
    forAll(
      combine4(
        integer(min: 0, max: 5),
        boolean(),
        boolean(),
        boolean(),
      ),
      (t) {
        final repeat = t.$1;
        final other = t.$2;
        final inContact = t.$3;
        final up = t.$4;
        final direction =
            up ? VolumeKeyDirection.up : VolumeKeyDirection.down;
        final actual = ContactVolumeAction.decide(
          direction: direction,
          repeatCount: repeat,
          otherKeyDown: other,
          inContactPageMode: inContact,
        );
        final ContactVolumeActionKind expected;
        if (repeat > 0 || other || !inContact) {
          expected = ContactVolumeActionKind.ignore;
        } else {
          expected = up
              ? ContactVolumeActionKind.previousPage
              : ContactVolumeActionKind.nextPage;
        }
        expect(actual, equals(expected));
      },
      maxExamples: 200,
    );
  });
}
