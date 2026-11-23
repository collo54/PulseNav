import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/tactile_read_result.dart';
import 'package:pulsenav/ui/chip_style.dart';
import 'package:pulsenav/ui/plural.dart';

void main() {
  group('chipStyleFor', () {
    test('route fills', () {
      expect(chipStyleFor(InferenceSource.onDevice, 0.9, false).routeChip.fill,
          ChipFill.mint);
      expect(chipStyleFor(InferenceSource.inCloud, 0.9, false).routeChip.fill,
          ChipFill.whiteOutlined);
      expect(
          chipStyleFor(InferenceSource.deepVerifyCloud, 0.9, false)
              .routeChip
              .fill,
          ChipFill.periwinkle);
      expect(
          chipStyleFor(InferenceSource.deterministicFallback, 0.9, false)
              .routeChip
              .fill,
          ChipFill.amber);
    });

    test('confidence boundaries', () {
      ChipStyle? conf(double c) =>
          chipStyleFor(InferenceSource.onDevice, c, false).confidenceChip;
      expect(conf(0.80)!.fill, ChipFill.mint);
      expect(conf(0.79)!.fill, ChipFill.whiteOutlined);
      expect(conf(0.30)!.fill, ChipFill.whiteOutlined);
      expect(conf(0.29), isNull);
      expect(conf(0.85)!.label, '85%');
    });

    test('low confidence shows the callout and no confidence chip', () {
      final c = chipStyleFor(InferenceSource.onDevice, 0.95, true);
      expect(c.showLowConfidenceCallout, isTrue);
      expect(c.confidenceChip, isNull);
      expect(kLowConfidenceCalloutText, 'Could not read. Try Deep Verify');
    });

    test('NaN and out-of-range confidence are clamped', () {
      expect(clampConfidence(double.nan), 0.0);
      expect(clampConfidence(5), 1.0);
      expect(clampConfidence(-2), 0.0);
      expect(clampConfidence(double.infinity), 1.0);
      expect(clampConfidence(double.negativeInfinity), 0.0);
    });
  });

  group('promptCountLabel', () {
    test('singular and plural', () {
      expect(promptCountLabel(1), '1 prompt');
      expect(promptCountLabel(8), '8 prompts');
      expect(promptCountLabel(0), '0 prompts');
    });
  });

  // Feature: pulsenav-tactile-reader, Property 41: Chip style mapping is total and never color-only
  // **Validates: Requirements 10.16, 10.17**
  property('Property 41: chip style mapping is total and never color-only', () {
    forAll(
      combine3(
        integer(min: 0, max: InferenceSource.values.length - 1),
        float(min: -2.0, max: 3.0),
        boolean(),
      ),
      (v) {
        final (ri, confidence, low) = v;
        final route = InferenceSource.values[ri];
        final chips = chipStyleFor(route, confidence, low);

        expect(chips.routeChip.label, isNotEmpty);
        expect(chips.routeChip.semanticsLabel, isNotEmpty);
        expect(chips.routeChip.fill, switch (route) {
          InferenceSource.onDevice => ChipFill.mint,
          InferenceSource.inCloud => ChipFill.whiteOutlined,
          InferenceSource.deepVerifyCloud => ChipFill.periwinkle,
          InferenceSource.deterministicFallback => ChipFill.amber,
        });

        final c = clampConfidence(confidence);
        final callout = low || c < 0.30;
        expect(chips.showLowConfidenceCallout, callout);
        if (callout) {
          expect(chips.confidenceChip, isNull);
        } else {
          final chip = chips.confidenceChip!;
          expect(chip.label, isNotEmpty);
          expect(chip.semanticsLabel, isNotEmpty);
          expect(chip.fill,
              c >= 0.80 ? ChipFill.mint : ChipFill.whiteOutlined);
        }
      },
      maxExamples: 200,
    );
  });

  property('Property 41: NaN confidence never throws and shows the callout', () {
    forAll(
      combine2(integer(min: 0, max: 3), boolean()),
      (v) {
        final chips =
            chipStyleFor(InferenceSource.values[v.$1], double.nan, v.$2);
        expect(chips.showLowConfidenceCallout, isTrue);
      },
      maxExamples: 100,
    );
  });
}
