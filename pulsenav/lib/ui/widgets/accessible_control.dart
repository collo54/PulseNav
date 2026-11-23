import 'package:material_ui/material_ui.dart';

import 'pill_button.dart';

/// Shared accessible control wrapper. Painting is delegated to [PillButton].
///
/// Guarantees a hit area of at least 56x56dp (72dp tall when [edgeAction]),
/// a complete Semantics label, and a state word in the Semantics value with
/// a check icon and border weight as non-color cues.
class AccessibleControl extends StatelessWidget {
  const AccessibleControl({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.stateText,
    this.selected = false,
    this.edgeAction = false,
    this.fullWidth = false,
    this.fill,
    this.visibleLabel,
    this.onPressedHaptic,
  });

  /// Shorter visible text when it differs from the spoken [label].
  final String? visibleLabel;

  /// Spoken and visible label.
  final String label;

  /// Press handler. Null renders the control disabled.
  final VoidCallback? onPressed;

  /// Optional leading icon.
  final IconData? icon;

  /// State word, e.g. "On" or "Off". Defaults to On/Off from [selected].
  final String? stateText;

  final bool selected;

  /// Primary edge-anchored action: minimum height 72dp.
  final bool edgeAction;

  final bool fullWidth;

  final Color? fill;

  /// Hook for the tactile confirmation helper. Invoked once per press,
  /// immediately before [onPressed].
  final VoidCallback? onPressedHaptic;

  @override
  Widget build(BuildContext context) {
    return PillButton(
      label: label,
      onPressed: onPressed,
      icon: icon,
      stateText: stateText,
      selected: selected,
      edgeAction: edgeAction,
      fullWidth: fullWidth,
      fill: fill,
      visibleLabel: visibleLabel,
      onPressedHaptic: onPressedHaptic,
    );
  }
}
