import '../datamodels/volume_key_event.dart';
import 'keyboard_mode.dart';

/// What one volume key press does on the Tactile Keyboard (requirement 4.4).
enum KeyboardVolumeActionKind { pageNext, pagePrevious, ignore }

/// Pure decision for a volume key press. No Flutter imports.
abstract final class KeyboardVolumeAction {
  /// Checks in this order: repeat, other key, mode, direction.
  static KeyboardVolumeActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
    required KeyboardMode mode,
  }) {
    if (repeatCount > 0) return KeyboardVolumeActionKind.ignore;
    if (otherKeyDown) return KeyboardVolumeActionKind.ignore;
    if (mode != KeyboardMode.compose) return KeyboardVolumeActionKind.ignore;
    return switch (direction) {
      VolumeKeyDirection.down => KeyboardVolumeActionKind.pageNext,
      VolumeKeyDirection.up => KeyboardVolumeActionKind.pagePrevious,
    };
  }
}
