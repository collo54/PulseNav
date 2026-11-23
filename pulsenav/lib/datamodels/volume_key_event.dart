enum VolumeKeyDirection { up, down }

/// One `"volumeKey"` event:
/// `{type, direction: "up"|"down", repeatCount?: int, otherKeyDown?: bool}`.
///
/// Native sends it on every consumed key-down. What a press means is decided
/// in Dart (`VolumeKeyAction.decide`).
class VolumeKeyEvent {
  const VolumeKeyEvent({
    required this.direction,
    this.repeatCount = 0,
    this.otherKeyDown = false,
  });

  final VolumeKeyDirection direction;

  /// Android `KeyEvent.repeatCount`: 0 for the first key-down, more for holds.
  final int repeatCount;

  /// True while the other volume key is also down.
  final bool otherKeyDown;

  /// Strict: null for anything that is not a well-formed volumeKey event.
  /// `repeatCount` and `otherKeyDown` are optional, but when present they must
  /// have the right type (a non-negative int and a bool). Never throws.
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
      final repeat = raw['repeatCount'];
      if (repeat != null && (repeat is! int || repeat < 0)) return null;
      final other = raw['otherKeyDown'];
      if (other != null && other is! bool) return null;
      return VolumeKeyEvent(
        direction: direction,
        repeatCount: (repeat as int?) ?? 0,
        otherKeyDown: (other as bool?) ?? false,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is VolumeKeyEvent &&
      other.direction == direction &&
      other.repeatCount == repeatCount &&
      other.otherKeyDown == otherKeyDown;

  @override
  int get hashCode => Object.hash(direction, repeatCount, otherKeyDown);

  @override
  String toString() =>
      'VolumeKeyEvent($direction, repeatCount: $repeatCount, otherKeyDown: $otherKeyDown)';
}
