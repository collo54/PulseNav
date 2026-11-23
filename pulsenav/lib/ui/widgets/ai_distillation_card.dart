import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../datamodels/tactile_category.dart';
import '../../datamodels/tactile_read_result.dart';
import '../../providers/ai_reader_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import 'accessible_control.dart';
import 'telemetry_badges.dart';

/// Shown instead of the distilled text for a low-confidence result (2.29).
const String kLowConfidenceMessage = 'Could not read. Try Deep Verify';

/// AI Distillation Card (requirements 2.6, 2.7, 2.21, 2.23, 6.33).
///
/// Shows the last distilled result: large text, category (icon plus text),
/// Morse preview, route label, confidence and a 72dp Replay control. The text
/// and category form a live region so TalkBack and Braille displays read each
/// new result once. Reads providers only.
class AiDistillationCard extends ConsumerWidget {
  const AiDistillationCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppColorPalette.of(context);
    final reader = ref.watch(aiReaderProvider);
    final result = reader.lastResult;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(color: palette.borderSubtle),
      ),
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
                style: TextStyle(color: palette.textSecondary, fontSize: 20),
              ),
            )
          else if (reader.lowConfidence)
            Semantics(
              container: true,
              liveRegion: true,
              label: kLowConfidenceMessage,
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning, size: 28, color: palette.textPrimary),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      kLowConfidenceMessage,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            _ResultBody(result: result),
          const SizedBox(height: AppSpacing.sm),
          AccessibleControl(
            label: 'Replay',
            icon: Icons.replay,
            edgeAction: true,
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
  const _ResultBody({required this.result});

  final TactileReadResult result;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final (IconData catIcon, String catText) = _category(result.category);
    final percent = (result.confidence * 100).round();
    final (IconData routeIcon, String routeText, String routeSpoken) =
        switch (result.inferenceSource) {
      InferenceSource.onDevice => (Icons.smartphone, 'ON-DEVICE', 'on-device'),
      InferenceSource.inCloud => (Icons.cloud, 'CLOUD', 'cloud'),
      InferenceSource.deepVerifyCloud => (
          Icons.manage_search,
          'DEEP VERIFY',
          'deep verify in the cloud'
        ),
      InferenceSource.deterministicFallback => (
          Icons.cloud_off,
          'OFFLINE FALLBACK',
          'offline fallback'
        ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(catIcon, size: 20, color: palette.textPrimary),
                  const SizedBox(width: AppSpacing.xxs),
                  Text(
                    catText,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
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
            style: AppTypography.tabular(
              TextStyle(color: palette.textSecondary, fontSize: 18),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            StatusPill(
              icon: routeIcon,
              text: routeText,
              semanticsLabel: 'Route: $routeSpoken',
              accent: result.inferenceSource == InferenceSource.onDevice
                  ? palette.offlineBadge
                  : palette.cloudFallbackBadge,
            ),
            StatusPill(
              icon: Icons.percent,
              text: '$percent%',
              semanticsLabel: 'Confidence $percent percent',
            ),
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
