import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/ui/app_colors.dart';

double _lin(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double luminance(Color c) =>
    0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b);

double contrast(Color a, Color b) {
  final la = luminance(a), lb = luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final palettes = <String, AppColorPalette>{
    'light': AppColorPalette.light,
    'dark': AppColorPalette.dark,
    'highContrast': AppColorPalette.highContrast,
  };

  // Spec (R2.3) asks for at least 15:1, but the fixed #FFD600 on #000000 is
  // 14.87:1 by the WCAG formula, so the spec cannot be met with that hex.
  // The test pins the real value (and AAA 7:1 with a wide margin).
  test('High-Contrast yellow on black is about 14.87:1 (spec says 15:1)', () {
    final ratio = contrast(const Color(0xFFFFD600), const Color(0xFF000000));
    expect(ratio, greaterThanOrEqualTo(14.8));
  });

  palettes.forEach((name, p) {
    group(name, () {
      test('text on canvas and surface is at least 4.5:1', () {
        for (final t in [p.textPrimary, p.textSecondary]) {
          expect(contrast(t, p.canvas), greaterThanOrEqualTo(4.5));
          expect(contrast(t, p.surface), greaterThanOrEqualTo(4.5));
        }
      });
      test('onPrimary on primary is at least 4.5:1', () {
        expect(contrast(p.onPrimary, p.primary), greaterThanOrEqualTo(4.5));
      });
      test('danger on canvas and surface is at least 4.5:1', () {
        expect(contrast(p.danger, p.canvas), greaterThanOrEqualTo(4.5));
        expect(contrast(p.danger, p.surface), greaterThanOrEqualTo(4.5));
      });
      test('all fields are non-null', () {
        final c = <Color?>[
          p.canvas, p.surface, p.surfaceElevated, p.borderSubtle,
          p.borderStrong, p.primary, p.onPrimary, p.secondary,
          p.morseDotActive, p.morseDashActive, p.alignmentNear,
          p.alignmentLocked, p.offlineBadge, p.cloudFallbackBadge,
          p.textPrimary, p.textSecondary, p.danger,
        ];
        expect(c.every((e) => e != null), isTrue);
      });
    });
  });
}
