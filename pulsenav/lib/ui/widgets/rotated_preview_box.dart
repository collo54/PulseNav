import 'package:flutter/widgets.dart';

import '../../datamodels/preview_geometry.dart';

/// Letterboxed camera preview box.
///
/// The box has the aspect ratio of the upright preview ([geometry], or 4:3
/// until it is known), is centered in the available space and never cropped.
/// [child] (the camera texture) is rotated clockwise by the geometry's quarter
/// turns. [overlay] sits in the same box without rotation, so coordinates
/// normalized to the upright frame line up with the picture.
class RotatedPreviewBox extends StatelessWidget {
  const RotatedPreviewBox({
    super.key,
    required this.geometry,
    required this.child,
    this.overlay,
  });

  static const double fallbackAspectRatio = 4 / 3;

  final PreviewGeometry? geometry;
  final Widget child;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final g = geometry;
    return Center(
      child: AspectRatio(
        aspectRatio: g?.aspectRatio ?? fallbackAspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RotatedBox(quarterTurns: g?.quarterTurns ?? 0, child: child),
            ?overlay,
          ],
        ),
      ),
    );
  }
}
