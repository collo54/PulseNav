import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/volume_key_action.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';

void main() {
  // Feature: pulsenav-tactile-reader, Property 37
  // **Validates: Requirements 7.26, 7.27, 7.28, 7.29, 7.30**
  property('Property 37: volume key press decision', () {
    forAll(
      combine5(
        constantFrom(VolumeKeyDirection.values),
        integer(min: 0, max: 50),
        boolean(),
        boolean(),
        boolean(),
      ),
      (v) {
        final (direction, repeat, other, playing, busy) = v;
        final r = VolumeKeyAction.decide(
          direction: direction,
          repeatCount: repeat,
          otherKeyDown: other,
          playing: playing,
          busy: busy,
        );
        final VolumeKeyActionKind expected;
        if (repeat > 0) {
          expected = VolumeKeyActionKind.ignore;
        } else if (other) {
          expected = VolumeKeyActionKind.ignore;
        } else if (playing) {
          expected = VolumeKeyActionKind.stopPlayback;
        } else if (busy) {
          expected = VolumeKeyActionKind.busy;
        } else {
          expected = direction == VolumeKeyDirection.up
              ? VolumeKeyActionKind.smartGlance
              : VolumeKeyActionKind.deepVerify;
        }
        expect(r, expected);
        // Same inputs, same answer.
        expect(
          VolumeKeyAction.decide(
            direction: direction,
            repeatCount: repeat,
            otherKeyDown: other,
            playing: playing,
            busy: busy,
          ),
          r,
        );
        if (repeat > 0 || other || playing || busy) {
          expect(r, isNot(VolumeKeyActionKind.smartGlance));
          expect(r, isNot(VolumeKeyActionKind.deepVerify));
        }
      },
      maxExamples: 200,
    );
  });

  test('examples in the order of the table', () {
    VolumeKeyActionKind d(
      VolumeKeyDirection dir, {
      int repeat = 0,
      bool other = false,
      bool playing = false,
      bool busy = false,
    }) =>
        VolumeKeyAction.decide(
          direction: dir,
          repeatCount: repeat,
          otherKeyDown: other,
          playing: playing,
          busy: busy,
        );
    expect(d(VolumeKeyDirection.up), VolumeKeyActionKind.smartGlance);
    expect(d(VolumeKeyDirection.down), VolumeKeyActionKind.deepVerify);
    expect(d(VolumeKeyDirection.up, repeat: 1, playing: true),
        VolumeKeyActionKind.ignore);
    expect(d(VolumeKeyDirection.down, other: true, busy: true),
        VolumeKeyActionKind.ignore);
    expect(d(VolumeKeyDirection.up, playing: true, busy: true),
        VolumeKeyActionKind.stopPlayback);
    expect(d(VolumeKeyDirection.down, busy: true), VolumeKeyActionKind.busy);
  });
}
