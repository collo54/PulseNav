import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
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

  // Feature: pulsenav-tactile-reader, Property 40: Declared color pairs meet their contrast minimum
  // **Validates: Requirements 2.3, 2.8, 2.9, 2.24, 10.3, 10.4, 10.5**
  property('Property 40: declared color pairs meet their contrast minimum', () {
    final all = palettes.values.toList();
    forAll(
      combine2(integer(min: 0, max: 2), integer(min: 0, max: 999)),
      (v) {
        final (pi, qi) = v;
        final p = all[pi];
        final pairs = p.declaredPairs.entries.toList();
        final e = pairs[qi % pairs.length];
        final ratio = contrast(e.value.$1, e.value.$2);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: e.key);
      },
      maxExamples: 300,
    );
  });

  test('every declared pair of every palette is checked', () {
    palettes.forEach((name, p) {
      for (final e in p.declaredPairs.entries) {
        expect(contrast(e.value.$1, e.value.$2), greaterThanOrEqualTo(4.5),
            reason: '$name ${e.key}');
      }
    });
  });

  test('High-Contrast keeps #FFD600 on #000000 and has no pastel color', () {
    final p = AppColorPalette.highContrast;
    expect(contrast(p.primary, p.canvas), greaterThanOrEqualTo(14.8));
    final allowed = {Color(0xFFFFD600), Color(0xFF000000), Color(0xFFFFFFFF)};
    for (final c in [
      p.pastelPeriwinkle, p.pastelSky, p.pastelCyan, p.pastelMint,
      p.pastelLime, p.pastelAmber,
    ]) {
      expect(allowed.contains(c), isTrue);
    }
  });

  test('Light palette uses the editorial values', () {
    const l = AppColorPalette.light;
    expect(l.canvas, const Color(0xFFF8F9FC));
    expect(l.ink, const Color(0xFF1D2226));
    expect(l.pastelPeriwinkle, const Color(0xFF9299F8));
    expect(l.primary, l.pastelPeriwinkle);
    expect(l.morseDotActive, l.pastelSky);
    expect(l.morseDashActive, l.pastelAmber);
    expect(l.alignmentLocked, l.pastelMint);
    expect(l.alignmentNear, l.pastelLime);
    expect(l.offlineBadge, l.pastelAmber);
    expect(l.danger, const Color(0xFFB42318));
  });

  test('all 29 fields are non-null in every palette (copyWith and lerp too)', () {
    palettes.forEach((name, p) {
      final colors = <Color?>[
        p.canvas, p.surface, p.surfaceElevated, p.borderSubtle, p.borderStrong,
        p.primary, p.onPrimary, p.secondary, p.morseDotActive,
        p.morseDashActive, p.alignmentNear, p.alignmentLocked, p.offlineBadge,
        p.cloudFallbackBadge, p.textPrimary, p.textSecondary, p.danger,
        p.ink, p.inkSecondary, p.inkMuted, p.disabledFill, p.hairline,
        p.calloutCream, p.pastelPeriwinkle, p.pastelSky, p.pastelCyan,
        p.pastelMint, p.pastelLime, p.pastelAmber,
      ];
      expect(colors.length, 29);
      expect(colors.every((c) => c != null), isTrue, reason: name);
      expect(p.copyWith().pastelAmber, p.pastelAmber);
      expect(p.lerp(AppColorPalette.light, 0.5).ink, isNotNull);
    });
  });
}
