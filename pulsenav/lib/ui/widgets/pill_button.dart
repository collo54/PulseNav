import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';

/// The shared flat pill control (requirements 10.9 to 10.11).
///
/// - enabled: surface fill, 1.2 px ink border (2dp in High-Contrast).
/// - selected: periwinkle fill, 1.5 px ink border and a leading check icon.
/// - disabled: disabledFill, no border (2dp in High-Contrast), muted text.
///
/// The state word ("Ready", "Active", "Playing", "Off"...) is exposed as the
/// Semantics value, so TalkBack announces it without the old radio-circle
/// text. The check icon and the border weight are the non-color cues.
/// Minimum height 56dp, 72dp for [edgeAction]; the hit area is the whole pill.
class PillButton extends StatelessWidget {
  const PillButton({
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

  /// Spoken label (the Semantics label). Also the visible text unless
  /// [visibleLabel] is set.
  final String label;

  /// Shorter visible text, when it differs from the spoken [label].
  final String? visibleLabel;

  /// Press handler. Null renders the control disabled.
  final VoidCallback? onPressed;

  /// Optional leading icon (after the check icon when selected).
  final IconData? icon;

  /// State word for the Semantics value. Defaults to "On" or "Off".
  final String? stateText;

  final bool selected;

  /// Primary edge-anchored action: minimum height 72dp.
  final bool edgeAction;

  /// Expands to the available width.
  final bool fullWidth;

  /// Fill override for an enabled, unselected pill (for example mint).
  final Color? fill;

  /// Tactile confirmation hook, invoked once per press before [onPressed].
  final VoidCallback? onPressedHaptic;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final enabled = onPressed != null;
    final state = stateText ?? (selected ? 'On' : 'Off');

    final Color bg;
    final BorderSide side;
    final Color fg;
    if (!enabled) {
      bg = p.disabledFill;
      fg = p.inkMuted;
      side = p.isHighContrast
          ? BorderSide(color: p.outline, width: p.outlineWidth)
          : BorderSide.none;
    } else if (selected) {
      bg = p.pastelPeriwinkle;
      fg = p.onFill(bg);
      side = BorderSide(color: p.outline, width: p.outlineStrongWidth);
    } else {
      bg = fill ?? p.surface;
      fg = p.onFill(bg);
      side = BorderSide(color: p.outline, width: p.outlineWidth);
    }

    final labelStyle = AppTypography.pill.copyWith(color: fg);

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
        child: SizedBox(
          width: fullWidth ? double.infinity : null,
          child: Material(
            color: bg,
            elevation: 0,
            shape: StadiumBorder(side: side),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: enabled ? _handleTap : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (selected && enabled) ...[
                      Icon(Icons.check, color: fg, size: 20),
                      const SizedBox(width: AppSpacing.xxs),
                    ],
                    if (icon != null) ...[
                      Icon(icon, color: fg, size: 22),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                    Flexible(
                      child: Text(
                        visibleLabel ?? label,
                        textAlign: TextAlign.center,
                        style: labelStyle,
                      ),
                    ),
                  ],
                ),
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
