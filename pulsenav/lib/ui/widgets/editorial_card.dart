import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';

/// Flat card: surface fill, radius 14, 1 px hairline (2dp in High-Contrast),
/// no shadow (requirements 10.1 and 10.2).
class EditorialCard extends StatelessWidget {
  const EditorialCard({
    super.key,
    required this.child,
    this.fill,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.radius = AppSpacing.borderRadiusMd,
    this.borderColor,
    this.borderWidth,
  });

  final Widget child;

  /// Fill override; defaults to the surface color.
  final Color? fill;
  final EdgeInsetsGeometry padding;
  final BorderRadius radius;
  final Color? borderColor;
  final double? borderWidth;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: fill ?? p.surface,
        borderRadius: radius,
        border: Border.all(
          color: borderColor ?? (p.isHighContrast ? p.outline : p.hairline),
          width: borderWidth ?? (p.isHighContrast ? 2.0 : 1.0),
        ),
      ),
      child: child,
    );
  }
}
