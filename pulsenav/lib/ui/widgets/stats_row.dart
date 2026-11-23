import 'package:material_ui/material_ui.dart';

import '../../core/weekly_summary_calculator.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import 'editorial_card.dart';

/// Trend of the error score as a word: the Levenshtein trend is the second
/// half minus the first half, so a negative value means fewer errors.
String trendWord(double levenshteinTrend) => levenshteinTrend == 0
    ? 'Steady'
    : (levenshteinTrend < 0 ? 'Improving' : 'Slipping');

/// Single accuracy figure of the weekly summary: the mean of the 2-letter and
/// 3-letter accuracies that have a value (the summary stores no per-length
/// counts). Zero when there are no attempts.
int accuracyPercent(WeeklySummary s) {
  if (s.attemptCount == 0) return 0;
  final parts = [s.accuracyTwoLetterPct, s.accuracyThreeLetterPct]
      .where((v) => v > 0)
      .toList();
  if (parts.isEmpty) return 0;
  return (parts.reduce((a, b) => a + b) / parts.length).round();
}

/// Stats row of the Decks screen (requirement 10.24): large tabular numbers
/// over small labels for Attempts, Accuracy %, Avg ms and Trend. Built from
/// the weekly summary the screen already computes (the trailing 7 days).
class StatsRow extends StatelessWidget {
  const StatsRow({super.key, required this.summary});

  final WeeklySummary? summary;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final s = summary;
    final attempts = s?.attemptCount ?? 0;
    final accuracy = s == null ? 0 : accuracyPercent(s);
    final avg = s == null ? 0 : s.avgResponseLatencyMs.round();
    final trend = s == null || s.attemptCount == 0
        ? 'Steady'
        : trendWord(s.levenshteinTrend);
    final trendIcon = switch (trend) {
      'Improving' => Icons.trending_up,
      'Slipping' => Icons.trending_down,
      _ => Icons.trending_flat,
    };
    final label = 'Last 7 days. Attempts $attempts. Accuracy $accuracy percent. '
        'Average response $avg milliseconds. Trend $trend.';

    Widget cell(String caption, Widget value) => Expanded(
          child: Column(
            children: [
              value,
              const SizedBox(height: AppSpacing.xxs),
              Text(
                caption,
                textAlign: TextAlign.center,
                style: AppTypography.pill
                    .copyWith(color: p.inkSecondary, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        );

    Widget number(String text) => FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: AppTypography.bigNumber.copyWith(color: p.ink),
          ),
        );

    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: EditorialCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Last 7 days',
              style: AppTypography.pill.copyWith(color: p.inkSecondary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                cell('Attempts', number('$attempts')),
                cell('Accuracy %', number('$accuracy')),
                cell('Avg ms', number('$avg')),
                cell(
                  'Trend',
                  Column(
                    children: [
                      Icon(trendIcon, color: p.ink, size: 28),
                      Text(
                        trend,
                        textAlign: TextAlign.center,
                        style: AppTypography.pill.copyWith(color: p.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
