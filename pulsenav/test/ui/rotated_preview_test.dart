import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/datamodels/preview_geometry.dart';
import 'package:pulsenav/ui/widgets/rotated_preview_box.dart';

Widget _host(PreviewGeometry? g, {double w = 400, double h = 300}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          width: w,
          height: h,
          child: RotatedPreviewBox(
            geometry: g,
            overlay: const SizedBox.expand(key: Key('overlay')),
            child: const SizedBox.expand(key: Key('texture')),
          ),
        ),
      ),
    );

void main() {
  const upright = {
    0: PreviewGeometry(width: 640, height: 480, rotationDegrees: 0),
    90: PreviewGeometry(width: 480, height: 640, rotationDegrees: 90),
    180: PreviewGeometry(width: 640, height: 480, rotationDegrees: 180),
    270: PreviewGeometry(width: 480, height: 640, rotationDegrees: 270),
  };

  for (final entry in upright.entries) {
    testWidgets('rotation ${entry.key}: letterboxed upright box, overlay aligned',
        (tester) async {
      final g = entry.value;
      await tester.pumpWidget(_host(g));

      final overlay = tester.getRect(find.byKey(const Key('overlay')));
      final texture = tester.getRect(find.byKey(const Key('texture')));
      final host = tester.getRect(find.byType(SizedBox).first);

      // Box has the upright aspect ratio and stays inside the host (not cropped).
      expect(overlay.width / overlay.height, closeTo(g.width / g.height, 1e-6));
      expect(overlay.left, greaterThanOrEqualTo(host.left - 1e-6));
      expect(overlay.top, greaterThanOrEqualTo(host.top - 1e-6));
      expect(overlay.right, lessThanOrEqualTo(host.right + 1e-6));
      expect(overlay.bottom, lessThanOrEqualTo(host.bottom + 1e-6));
      expect(overlay.center.dx, closeTo(host.center.dx, 1e-6));
      expect(overlay.center.dy, closeTo(host.center.dy, 1e-6));
      // Fits one axis fully (letterbox).
      expect(overlay.width == host.width || overlay.height == host.height, isTrue);

      // The texture fills the same box (swapped extents are reversed by RotatedBox).
      expect(texture.left, closeTo(overlay.left, 1e-3));
      expect(texture.top, closeTo(overlay.top, 1e-3));
      expect(texture.width, closeTo(overlay.width, 1e-3));
      expect(texture.height, closeTo(overlay.height, 1e-3));

      // RotatedBox carries the quarter turns.
      final rb = tester.widget<RotatedBox>(find.byType(RotatedBox));
      expect(rb.quarterTurns, g.quarterTurns);
    });
  }

  testWidgets('falls back to 4:3 without geometry', (tester) async {
    await tester.pumpWidget(_host(null, w: 800, h: 800));
    final r = tester.getRect(find.byKey(const Key('overlay')));
    expect(r.width / r.height, closeTo(4 / 3, 1e-6));
    expect(tester.widget<RotatedBox>(find.byType(RotatedBox)).quarterTurns, 0);
  });
}
