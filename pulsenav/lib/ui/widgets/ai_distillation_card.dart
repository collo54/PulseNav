import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../datamodels/tactile_category.dart';
import '../../datamodels/tactile_read_result.dart';
import '../../providers/ai_reader_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../chip_style.dart';
import 'accessible_control.dart';
import 'editorial_card.dart';
import 'status_chip.dart';

/// Shown instead of the distilled text for a low-confidence result (2.29).
const String kLowConfidenceMessage = kLowConfidenceCalloutText;

/// AI Distillation Card (requirements 2.6, 2.7, 2.21, 2.23, 6.33, 10.15,
/// 10.17).
///
/// A white card: the distilled text as the hero readout, the category as an
/// icon plus text chip, the Morse preview in monospace, the route and
/// confidence chips from [chipStyleFor] and a 72dp Replay pill. A
/// low-confidence result shows the cream callout with a warning icon and a
/// 1.5 px amber border instead of the text and the confidence chip. The text
/// and category form a live region so TalkBack and Braille displays read each
/// new result once. Reads providers only.
class AiDistillationCard extends ConsumerWidget {
  const AiDistillationCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppColorPalette.of(context);
    final reader = ref.watch(aiReaderProvider);
    final result = reader.lastResult;

    return EditorialCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'AI Distillation Card',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          if (result == null)
            Semantics(
              container: true,
              liveRegion: true,
              label: 'No reading yet',
              excludeSemantics: true,
              child: Text(
                'No reading yet',
                style: AppTypography.body
                    .copyWith(color: palette.inkSecondary, fontSize: 18),
              ),
            )
          else
            _ResultBody(result: result, lowConfidence: reader.lowConfidence),
          const SizedBox(height: AppSpacing.sm),
          AccessibleControl(
            label: 'Replay',
            icon: Icons.replay,
            edgeAction: true,
            fullWidth: true,
            selected: reader.playing,
            stateText: reader.playing ? 'Playing' : 'Ready',
            onPressed: result == null
                ? null
                : () => ref.read(aiReaderProvider.notifier).replayLast(),
          ),
        ],
      ),
    );
  }
}

class _ResultBody extends StatelessWidget {
  const _ResultBody({required this.result, required this.lowConfidence});

  final TactileReadResult result;
  final bool lowConfidence;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final (IconData catIcon, String catText) = _category(result.category);
    final chips =
        chipStyleFor(result.inferenceSource, result.confidence, lowConfidence);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (chips.showLowConfidenceCallout)
          Semantics(
            container: true,
            liveRegion: true,
            label: kLowConfidenceMessage,
            excludeSemantics: true,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: palette.calloutCream,
                borderRadius: AppSpacing.borderRadiusMd,
                border: Border.all(
                  color: palette.isHighContrast
                      ? palette.outline
                      : palette.pastelAmber,
                  width: palette.outlineStrongWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning, size: 28, color: palette.ink),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      kLowConfidenceMessage,
                      style: AppTypography.cardTitle.copyWith(
                        color: palette.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Semantics(
            container: true,
            liveRegion: true,
            label: '${result.distilledText}, category $catText',
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.distilledText,
                  style:
                      AppTypography.heroReadout.copyWith(color: palette.ink),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Wrap(
                  spacing: AppSpacing.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(catIcon, size: 20, color: palette.ink),
                    Text(
                      catText,
                      style: AppTypography.pill.copyWith(color: palette.ink),
                    ),
                  ],
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        Semantics(
          container: true,
          label: 'Morse preview: ${result.morsePreview}',
          excludeSemantics: true,
          child: Text(
            result.morsePreview.isEmpty ? '-' : result.morsePreview,
            style: AppTypography.morse
                .copyWith(color: palette.inkSecondary, fontSize: 18),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            StatusChip.fromStyle(chips.routeChip),
            if (chips.confidenceChip != null)
              StatusChip.fromStyle(chips.confidenceChip!),
          ],
        ),
      ],
    );
  }

  static (IconData, String) _category(TactileCategory c) => switch (c) {
        TactileCategory.label => (Icons.label, 'LABEL'),
        TactileCategory.price => (Icons.sell, 'PRICE'),
        TactileCategory.dosage => (Icons.medication, 'DOSAGE'),
        TactileCategory.room => (Icons.meeting_room, 'ROOM'),
        TactileCategory.hazard => (Icons.warning, 'HAZARD'),
        TactileCategory.general => (Icons.notes, 'GENERAL'),
      };
}
