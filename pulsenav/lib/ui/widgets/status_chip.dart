import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../chip_style.dart';

/// Maps a [ChipFill] to a palette field.
Color chipFillColor(AppColorPalette p, ChipFill fill) => switch (fill) {
      ChipFill.mint => p.pastelMint,
      ChipFill.whiteOutlined => p.surface,
      ChipFill.periwinkle => p.pastelPeriwinkle,
      ChipFill.amber => p.pastelAmber,
      ChipFill.cream => p.calloutCream,
    };

/// Maps a [ChipIcon] to a Material icon.
IconData chipIconData(ChipIcon icon) => switch (icon) {
      ChipIcon.phone => Icons.smartphone,
      ChipIcon.cloud => Icons.cloud,
      ChipIcon.hourglass => Icons.hourglass_top,
      ChipIcon.offline => Icons.cloud_off,
      ChipIcon.check => Icons.check_circle,
      ChipIcon.info => Icons.info_outline,
      ChipIcon.warning => Icons.warning,
      ChipIcon.spell => Icons.spellcheck,
      ChipIcon.glance => Icons.auto_awesome,
    };

/// One flat chip: icon plus text on a fill, with a full-sentence Semantics
/// label. Color is never the only cue (requirement 10.16).
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.icon,
    required this.text,
    required this.semanticsLabel,
    this.fill = ChipFill.whiteOutlined,
    this.borderWidth,
  });

  /// Builds a chip from a pure [ChipStyle].
  StatusChip.fromStyle(ChipStyle style, {super.key})
      : icon = chipIconData(style.icon),
        text = style.label,
        semanticsLabel = style.semanticsLabel,
        fill = style.fill,
        borderWidth = style.borderWidth;

  final IconData icon;
  final String text;
  final String semanticsLabel;
  final ChipFill fill;
  final double? borderWidth;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final bg = chipFillColor(p, fill);
    final fg = p.onFill(bg);
    final width = borderWidth == null
        ? p.outlineWidth
        : (p.isHighContrast ? 2.0 : borderWidth!);
    return Semantics(
      container: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xxs,
        ),
        decoration: ShapeDecoration(
          color: bg,
          shape: StadiumBorder(
            side: BorderSide(color: p.outline, width: width),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: fg),
            const SizedBox(width: AppSpacing.xxs),
            Flexible(
              child: Text(
                text,
                style: AppTypography.pill.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
