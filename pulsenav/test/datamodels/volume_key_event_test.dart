import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';

// Requirement 1.26: strict, non-throwing parsing.
void main() {
  test('valid event without optional fields uses the defaults', () {
    final e = VolumeKeyEvent.tryParse({'type': 'volumeKey', 'direction': 'up'});
    expect(e, const VolumeKeyEvent(direction: VolumeKeyDirection.up));
    expect(e!.repeatCount, 0);
    expect(e.otherKeyDown, isFalse);
  });

  test('valid event with all fields', () {
    final e = VolumeKeyEvent.tryParse({
      'type': 'volumeKey',
      'direction': 'down',
      'repeatCount': 2,
      'otherKeyDown': true,
    });
    expect(
      e,
      const VolumeKeyEvent(
        direction: VolumeKeyDirection.down,
        repeatCount: 2,
        otherKeyDown: true,
      ),
    );
  });

  test('an old morseUnitMs field is ignored, never required', () {
    final e = VolumeKeyEvent.tryParse(
        {'type': 'volumeKey', 'direction': 'up', 'morseUnitMs': 90});
    expect(e, const VolumeKeyEvent(direction: VolumeKeyDirection.up));
  });

  test('malformed events return null', () {
    const bad = <Object?>[
      null,
      'volumeKey',
      42,
      <String, Object?>{},
      {'type': 'frame', 'direction': 'up'},
      {'type': 'volumeKey'},
      {'type': 'volumeKey', 'direction': 'left'},
      {'type': 'volumeKey', 'direction': 7},
      {'type': 'volumeKey', 'direction': 'up', 'repeatCount': '1'},
      {'type': 'volumeKey', 'direction': 'up', 'repeatCount': 1.5},
      {'type': 'volumeKey', 'direction': 'up', 'repeatCount': -1},
      {'type': 'volumeKey', 'direction': 'up', 'otherKeyDown': 1},
      {'type': 'volumeKey', 'direction': 'up', 'otherKeyDown': 'true'},
    ];
    for (final raw in bad) {
      expect(VolumeKeyEvent.tryParse(raw), isNull, reason: '$raw');
    }
  });
}
