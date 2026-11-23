/// One `"preview"` event: `{type, width, height, rotationDegrees}`.
///
/// [width] and [height] are the size of the UPRIGHT preview (after the
/// rotation is applied). [rotationDegrees] is the clockwise rotation to apply
/// to the camera texture to show it upright (0, 90, 180 or 270).
class PreviewGeometry {
  const PreviewGeometry({
    required this.width,
    required this.height,
    required this.rotationDegrees,
  });

  final int width;
  final int height;
  final int rotationDegrees;

  /// Clockwise quarter turns for `RotatedBox`.
  int get quarterTurns => rotationDegrees ~/ 90;

  /// Width divided by height of the upright preview.
  double get aspectRatio => width / height;

  /// Strict: null unless sizes are positive ints and the rotation is
  /// 0, 90, 180 or 270. The `type` key, when present, must be `"preview"`.
  /// Never throws.
  static PreviewGeometry? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final type = raw['type'];
      if (type != null && type != 'preview') return null;
      final w = raw['width'];
      final h = raw['height'];
      final r = raw['rotationDegrees'];
      if (w is! int || h is! int || r is! int) return null;
      if (w <= 0 || h <= 0) return null;
      if (r != 0 && r != 90 && r != 180 && r != 270) return null;
      return PreviewGeometry(width: w, height: h, rotationDegrees: r);
    } catch (_) {
      return null;
    }
  }

  Map<String, Object> toJson() => {
        'type': 'preview',
        'width': width,
        'height': height,
        'rotationDegrees': rotationDegrees,
      };

  @override
  bool operator ==(Object other) =>
      other is PreviewGeometry &&
      other.width == width &&
      other.height == height &&
      other.rotationDegrees == rotationDegrees;

  @override
  int get hashCode => Object.hash(width, height, rotationDegrees);

  @override
  String toString() =>
      'PreviewGeometry(${width}x$height, rotation $rotationDegrees)';
}
