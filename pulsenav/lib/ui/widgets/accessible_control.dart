import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';

/// Shared accessible control wrapper.
///
/// Guarantees a hit area of at least 56x56dp (72dp tall when [edgeAction]),
/// a complete [Semantics] label, and a state indicator that does not rely on
/// color alone: [stateText] and a check/unchecked icon are always drawn.
class AccessibleControl extends StatelessWidget {
  const AccessibleControl({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.stateText,
    this.selected = false,
    this.edgeAction = false,
    this.onPressedHaptic,
  });

  /// Spoken and visible label.
  final String label;

  /// Press handler. Null renders the control disabled.
  final VoidCallback? onPressed;

  /// Optional leading icon.
  final IconData? icon;

  /// Text state indicator, e.g. "On" or "Off". Defaults to On/Off when
  /// [selected] is the only state available.
  final String? stateText;

  final bool selected;

  /// Primary edge-anchored action: minimum height 72dp.
  final bool edgeAction;

  /// Hook for the tactile confirmation helper (task 1.16). Invoked once per
  /// press, immediately before [onPressed]. Not implemented here.
  final VoidCallback? onPressedHaptic;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final enabled = onPressed != null;
    final state = stateText ?? (selected ? 'On' : 'Off');
    final fg = selected ? palette.onPrimary : palette.textPrimary;
    final bg = selected ? palette.primary : palette.surfaceElevated;

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected: selected,
      label: label,
      value: state,
      excludeSemantics: true,
      onTap: enabled ? _handleTap : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: AppSpacing.touchMin,
          minHeight:
              edgeAction ? AppSpacing.edgeActionHeight : AppSpacing.touchMin,
        ),
        child: Material(
          color: bg,
          shape: RoundedRectangleBorder(
            borderRadius: AppSpacing.borderRadiusMd,
            side: BorderSide(
              color: selected ? palette.borderStrong : palette.borderSubtle,
              width: selected ? 2 : 1,
            ),
          ),
          child: InkWell(
            borderRadius: AppSpacing.borderRadiusMd,
            onTap: enabled ? _handleTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, color: fg),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(color: fg, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    selected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: fg,
                    size: 20,
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  Flexible(child: Text(state, style: TextStyle(color: fg))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _handleTap() {
    onPressedHaptic?.call();
    onPressed?.call();
  }
}
