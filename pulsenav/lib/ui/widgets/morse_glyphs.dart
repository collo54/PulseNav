import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';

/// A row of dot and dash glyph tiles for a pattern of '.' and '-'
/// (requirements 10.21 and 10.40). Radius radiusSegment, periwinkle fill by
/// default, a filled circle for a dot and a bar for a dash. Other characters
/// in [pattern] are ignored. Excluded from the semantics tree: the owner
/// supplies the spoken label.
class MorseGlyphTiles extends StatelessWidget {
  const MorseGlyphTiles({
    super.key,
    required this.pattern,
    this.fill,
    this.size = 28,
  });

  final String pattern;

  /// Tile fill. Defaults to pastelPeriwinkle.
  final Color? fill;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final bg = fill ?? p.pastelPeriwinkle;
    final fg = p.onFill(bg);
    final symbols = pattern.split('').where((c) => c == '.' || c == '-');
    return ExcludeSemantics(
      child: Wrap(
        spacing: AppSpacing.xxs,
        runSpacing: AppSpacing.xxs,
        children: [
          for (final c in symbols)
            Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: AppSpacing.borderRadiusSegment,
                border: Border.all(color: p.outline, width: p.outlineWidth),
              ),
              child: c == '.'
                  ? Container(
                      width: size * 0.3,
                      height: size * 0.3,
                      decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                    )
                  : Container(
                      width: size * 0.6,
                      height: size * 0.18,
                      decoration: BoxDecoration(
                        color: fg,
                        borderRadius: BorderRadius.circular(size * 0.09),
                      ),
                    ),
            ),
        ],
      ),
    );
  }
}

/// The entered Morse of the current letter: glyph tiles inside a 1.5 px ink
/// outer ring, or an empty placeholder tile when nothing is entered
/// (requirement 10.21).
class EnteredMorseRing extends StatelessWidget {
  const EnteredMorseRing({super.key, required this.symbols});

  /// Dots and dashes entered so far, for example `.-`.
  final String symbols;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.xs),
        decoration: BoxDecoration(
          borderRadius: AppSpacing.borderRadiusTile,
          border: Border.all(color: p.outline, width: p.outlineStrongWidth),
        ),
        child: symbols.isEmpty
            ? Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.disabledFill,
                  borderRadius: AppSpacing.borderRadiusSegment,
                  border: Border.all(
                    color: p.isHighContrast ? p.outline : p.hairline,
                    width: p.isHighContrast ? 2 : 1,
                  ),
                ),
                child: Text(
                  '·',
                  style: AppTypography.morse.copyWith(color: p.inkMuted),
                ),
              )
            : MorseGlyphTiles(pattern: symbols),
      ),
    );
  }
}
