import '../datamodels/volume_key_event.dart';

/// What one volume key press does on the Message Reader (requirement 6.12).
enum ReaderVolumeActionKind { older, newer, ignore }

/// State of the Message Reader screen.
enum ReaderMode { idle, summarizing, playing }

/// Pure decision for a volume key press. No Flutter imports.
abstract final class ReaderVolumeAction {
  /// Checks in this order: repeat, other key, summarizing, direction.
  static ReaderVolumeActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
    required ReaderMode mode,
  }) {
    if (repeatCount > 0) return ReaderVolumeActionKind.ignore;
    if (otherKeyDown) return ReaderVolumeActionKind.ignore;
    if (mode == ReaderMode.summarizing) return ReaderVolumeActionKind.ignore;
    return switch (direction) {
      VolumeKeyDirection.down => ReaderVolumeActionKind.older,
      VolumeKeyDirection.up => ReaderVolumeActionKind.newer,
    };
  }
}
