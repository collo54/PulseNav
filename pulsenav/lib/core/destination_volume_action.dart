import '../datamodels/volume_key_event.dart';

/// What one volume key press does in Destination_Mode (requirement 9.9).
enum DestinationVolumeActionKind { nextOption, previousOption, ignore }

/// Pure decision for a volume key press. No Flutter imports. The caller gates
/// it on the destination mode, as KeyboardVolumeAction is gated on Compose.
abstract final class DestinationVolumeAction {
  /// Checks in this order: repeat, other key, direction.
  static DestinationVolumeActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
  }) {
    if (repeatCount > 0) return DestinationVolumeActionKind.ignore;
    if (otherKeyDown) return DestinationVolumeActionKind.ignore;
    return switch (direction) {
      VolumeKeyDirection.down => DestinationVolumeActionKind.nextOption,
      VolumeKeyDirection.up => DestinationVolumeActionKind.previousOption,
    };
  }
}
