import 'package:material_ui/material_ui.dart';

import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';

/// Labelled placeholder container used until the real widgets land.
class PlaceholderPanel extends StatelessWidget {
  const PlaceholderPanel({super.key, required this.label, this.minHeight = 96});

  final String label;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Semantics(
      container: true,
      label: label,
      child: Container(
        constraints: BoxConstraints(minHeight: minHeight),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: AppSpacing.borderRadiusLg,
          border: Border.all(color: palette.borderSubtle),
        ),
        child: Text(label, style: TextStyle(color: palette.textSecondary)),
      ),
    );
  }
}
