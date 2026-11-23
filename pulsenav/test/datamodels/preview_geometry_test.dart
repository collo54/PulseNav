import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/datamodels/preview_geometry.dart';

void main() {
  group('PreviewGeometry.tryParse', () {
    test('parses a valid event and round-trips through toJson', () {
      final g = PreviewGeometry.tryParse(
          {'type': 'preview', 'width': 480, 'height': 640, 'rotationDegrees': 90});
      expect(g, const PreviewGeometry(width: 480, height: 640, rotationDegrees: 90));
      expect(PreviewGeometry.tryParse(g!.toJson()), g);
    });

    test('maps rotation to clockwise quarter turns', () {
      for (final r in [0, 90, 180, 270]) {
        final g = PreviewGeometry.tryParse(
            {'width': 4, 'height': 3, 'rotationDegrees': r})!;
        expect(g.quarterTurns, r ~/ 90);
      }
    });

    test('rejects malformed input', () {
      final bad = <Object?>[
        null,
        'x',
        <String, Object?>{},
        {'width': 0, 'height': 3, 'rotationDegrees': 0},
        {'width': 4, 'height': -3, 'rotationDegrees': 0},
        {'width': 4.0, 'height': 3, 'rotationDegrees': 0},
        {'width': 4, 'height': 3, 'rotationDegrees': 45},
        {'width': 4, 'height': 3, 'rotationDegrees': 360},
        {'width': 4, 'height': 3},
        {'type': 'frame', 'width': 4, 'height': 3, 'rotationDegrees': 0},
      ];
      for (final raw in bad) {
        expect(PreviewGeometry.tryParse(raw), isNull, reason: '$raw');
      }
    });
  });
}
