import 'package:material_ui/material_ui.dart';

import '../../core/progress_segments.dart';
import '../app_colors.dart';
import '../app_spacing.dart';

/// Segmented progress track of the current drill block (requirement 10.19).
///
/// One rounded segment per prompt: mint when done, amber with a 1.5 px ink
/// ring when current, disabledFill when upcoming. The Semantics label is
/// "Prompt 2 of 6". Segment fill animates for at most 200 ms and not at all
/// while `MediaQuery.disableAnimations` is true.
class ProgressTrack extends StatelessWidget {
  const ProgressTrack({
    super.key,
    required this.total,
    required this.currentIndex,
  });

  /// Prompts in the block.
  final int total;

  /// Zero-based index of the current prompt. Equal to [total] means every
  /// segment is done.
  final int currentIndex;

  @override
  Widget build(BuildContext context) {
    final segments = progressSegments(total, currentIndex);
    if (segments.isEmpty) return const SizedBox.shrink();
    final p = AppColorPalette.of(context);
    final animate = !MediaQuery.disableAnimationsOf(context);
    final shown = (currentIndex + 1).clamp(1, total);
    return Semantics(
      container: true,
      label: 'Prompt $shown of $total',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.xxs),
            Expanded(child: _Segment(state: segments[i], palette: p, animate: animate)),
          ],
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.state,
    required this.palette,
    required this.animate,
  });

  final SegmentState state;
  final AppColorPalette palette;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final (Color fill, Color border, double width) = switch (state) {
      SegmentState.done => (p.pastelMint, p.outline, p.outlineWidth),
      SegmentState.current => (p.pastelAmber, p.outline, p.outlineStrongWidth),
      SegmentState.upcoming => (
          p.disabledFill,
          p.isHighContrast ? p.outline : p.hairline,
          p.isHighContrast ? 2.0 : 1.0,
        ),
    };
    final decoration = BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: border, width: width),
    );
    const height = 14.0;
    return animate
        ? AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: height,
            decoration: decoration,
          )
        : Container(height: height, decoration: decoration);
  }
}
