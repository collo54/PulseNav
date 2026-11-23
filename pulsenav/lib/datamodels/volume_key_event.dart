enum VolumeKeyDirection { up, down }

/// One `"volumeKey"` event: `{type, direction: "up"|"down", morseUnitMs: int}`.
class VolumeKeyEvent {
  const VolumeKeyEvent({required this.direction, required this.morseUnitMs});

  final VolumeKeyDirection direction;
  final int morseUnitMs;

  /// Strict: null for anything that is not a well-formed volumeKey event.
  /// Never throws.
  static VolumeKeyEvent? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      if (raw['type'] != 'volumeKey') return null;
      final VolumeKeyDirection direction;
      switch (raw['direction']) {
        case 'up':
          direction = VolumeKeyDirection.up;
        case 'down':
          direction = VolumeKeyDirection.down;
        default:
          return null;
      }
      final unit = raw['morseUnitMs'];
      if (unit is! int || unit <= 0) return null;
      return VolumeKeyEvent(direction: direction, morseUnitMs: unit);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is VolumeKeyEvent &&
      other.direction == direction &&
      other.morseUnitMs == morseUnitMs;

  @override
  int get hashCode => Object.hash(direction, morseUnitMs);
}
