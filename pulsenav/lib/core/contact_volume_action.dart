import '../datamodels/volume_key_event.dart';

/// What one volume key press does in Contact_Page_Mode (requirement 12.9).
enum ContactVolumeActionKind { nextPage, previousPage, ignore }

/// Pure decision for a volume key press. No Flutter imports.
abstract final class ContactVolumeAction {
  /// Checks in this order: repeat, other key, not in Contact_Page_Mode,
  /// direction.
  ///
  /// [inContactPageMode] is true when the keyboard mode is Contact_Page_Mode.
  /// Callers pass `state.mode == KeyboardMode.contactPage`.
  static ContactVolumeActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
    required bool inContactPageMode,
  }) {
    if (repeatCount > 0) return ContactVolumeActionKind.ignore;
    if (otherKeyDown) return ContactVolumeActionKind.ignore;
    if (!inContactPageMode) return ContactVolumeActionKind.ignore;
    return switch (direction) {
      VolumeKeyDirection.down => ContactVolumeActionKind.nextPage,
      VolumeKeyDirection.up => ContactVolumeActionKind.previousPage,
    };
  }
}
