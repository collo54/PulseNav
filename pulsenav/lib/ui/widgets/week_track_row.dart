import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import 'editorial_card.dart';

/// Seven circles Monday to Sunday (requirement 10.25). A practiced day is
/// pastelAmber with a check icon, any other day is disabledFill. [practiced]
/// is the Monday-first result of `WeekTrack.practicedDays`. The Semantics
/// label names each day and its state.
class WeekTrackRow extends StatelessWidget {
  const WeekTrackRow({super.key, required this.practiced});

  final List<bool> practiced;

  static const List<String> dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static const List<String> dayInitials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    bool did(int i) => i < practiced.length && practiced[i];
    final label = 'This week. ${[
      for (var i = 0; i < 7; i++)
        '${dayNames[i]} ${did(i) ? 'practiced' : 'not practiced'}',
    ].join(', ')}.';

    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: EditorialCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'This week',
              style: AppTypography.pill.copyWith(color: p.inkSecondary),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Column(
                      children: [
                        _Dot(done: did(i), palette: p),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          dayInitials[i],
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

class _Dot extends StatelessWidget {
  const _Dot({required this.done, required this.palette});

  final bool done;
  final AppColorPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final fill = done ? p.pastelAmber : p.disabledFill;
    return Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(
          color: done || p.isHighContrast ? p.outline : p.hairline,
          width: done ? p.outlineWidth : (p.isHighContrast ? 2 : 1),
        ),
      ),
      child: done ? Icon(Icons.check, size: 18, color: p.onFill(fill)) : null,
    );
  }
}
