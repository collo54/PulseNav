import '../datamodels/volume_key_event.dart';

/// What one volume key press does (requirements 7.26 to 7.30).
enum VolumeKeyActionKind { smartGlance, deepVerify, stopPlayback, busy, ignore }

/// Pure decision for a volume key press. No Flutter imports.
abstract final class VolumeKeyAction {
  /// Checks in this order: repeat, both keys, playing, busy, direction.
  static VolumeKeyActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
    required bool playing,
    required bool busy,
  }) {
    if (repeatCount > 0) return VolumeKeyActionKind.ignore;
    if (otherKeyDown) return VolumeKeyActionKind.ignore;
    if (playing) return VolumeKeyActionKind.stopPlayback;
    if (busy) return VolumeKeyActionKind.busy;
    return direction == VolumeKeyDirection.up
        ? VolumeKeyActionKind.smartGlance
        : VolumeKeyActionKind.deepVerify;
  }
}
