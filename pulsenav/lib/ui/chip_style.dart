import '../datamodels/tactile_read_result.dart';

/// Pure chip mapping (requirements 10.16 and 10.17). No Flutter imports and
/// no colors: widgets map [ChipFill] and [ChipIcon] to palette fields and
/// icons. Every chip has an icon and a non-empty label, so color never
/// carries meaning alone.
enum ChipFill { mint, whiteOutlined, periwinkle, amber, cream }

enum ChipIcon {
  phone,
  cloud,
  hourglass,
  offline,
  check,
  info,
  warning,
  spell,
  glance,
}

/// Low-confidence callout text (requirement 2.29).
const String kLowConfidenceCalloutText = 'Could not read. Try Deep Verify';

class ChipStyle {
  const ChipStyle({
    required this.fill,
    required this.borderWidth,
    required this.icon,
    required this.label,
    required this.semanticsLabel,
  });

  final ChipFill fill;

  /// Border width in dp (0 for none).
  final double borderWidth;
  final ChipIcon icon;
  final String label;
  final String semanticsLabel;

  @override
  bool operator ==(Object other) =>
      other is ChipStyle &&
      other.fill == fill &&
      other.borderWidth == borderWidth &&
      other.icon == icon &&
      other.label == label &&
      other.semanticsLabel == semanticsLabel;

  @override
  int get hashCode =>
      Object.hash(fill, borderWidth, icon, label, semanticsLabel);

  @override
  String toString() => 'ChipStyle($fill, $icon, "$label")';
}

class ReaderChips {
  const ReaderChips({
    required this.routeChip,
    required this.confidenceChip,
    required this.showLowConfidenceCallout,
  });

  final ChipStyle routeChip;

  /// Null when [showLowConfidenceCallout] is true.
  final ChipStyle? confidenceChip;
  final bool showLowConfidenceCallout;
}

/// Confidence clamped to 0..1; NaN counts as 0.
double clampConfidence(double confidence) {
  if (confidence.isNaN) return 0.0;
  if (confidence < 0.0) return 0.0;
  if (confidence > 1.0) return 1.0;
  return confidence;
}

/// Style of the route chip.
ChipStyle routeChipStyle(InferenceSource route) => switch (route) {
      InferenceSource.onDevice => const ChipStyle(
          fill: ChipFill.mint,
          borderWidth: 1.2,
          icon: ChipIcon.phone,
          label: 'ON-DEVICE',
          semanticsLabel: 'Route: on-device',
        ),
      InferenceSource.inCloud => const ChipStyle(
          fill: ChipFill.whiteOutlined,
          borderWidth: 1.2,
          icon: ChipIcon.cloud,
          label: 'CLOUD',
          semanticsLabel: 'Route: cloud',
        ),
      InferenceSource.deepVerifyCloud => const ChipStyle(
          fill: ChipFill.periwinkle,
          borderWidth: 1.2,
          icon: ChipIcon.hourglass,
          label: 'DEEP VERIFY',
          semanticsLabel: 'Route: deep verify in the cloud',
        ),
      InferenceSource.deterministicFallback => const ChipStyle(
          fill: ChipFill.amber,
          borderWidth: 1.2,
          icon: ChipIcon.offline,
          label: 'OFFLINE FALLBACK',
          semanticsLabel: 'Route: offline fallback',
        ),
    };

/// Style of the confidence chip for an already clamped [confidence] of 0.30
/// or more.
ChipStyle confidenceChipStyle(double confidence) {
  final c = clampConfidence(confidence);
  final percent = (c * 100).round();
  final high = c >= 0.80;
  return ChipStyle(
    fill: high ? ChipFill.mint : ChipFill.whiteOutlined,
    borderWidth: 1.2,
    icon: high ? ChipIcon.check : ChipIcon.info,
    label: '$percent%',
    semanticsLabel: 'Confidence $percent percent',
  );
}

/// Maps a result to its chips. Total over every route, every double and both
/// flags; never throws.
ReaderChips chipStyleFor(
  InferenceSource route,
  double confidence,
  bool lowConfidence,
) {
  final c = clampConfidence(confidence);
  final low = lowConfidence || c < 0.30;
  return ReaderChips(
    routeChip: routeChipStyle(route),
    confidenceChip: low ? null : confidenceChipStyle(c),
    showLowConfidenceCallout: low,
  );
}

/// Status pill styles of the camera card (requirement 10.18).
abstract final class StatusChips {
  static const ChipStyle offline = ChipStyle(
    fill: ChipFill.amber,
    borderWidth: 1.2,
    icon: ChipIcon.offline,
    label: 'OFFLINE',
    semanticsLabel: 'Offline',
  );

  static const ChipStyle spell = ChipStyle(
    fill: ChipFill.whiteOutlined,
    borderWidth: 1.2,
    icon: ChipIcon.spell,
    label: 'SPELL',
    semanticsLabel: 'Mode: spell',
  );

  static const ChipStyle smartGlance = ChipStyle(
    fill: ChipFill.whiteOutlined,
    borderWidth: 1.2,
    icon: ChipIcon.glance,
    label: 'SMART GLANCE',
    semanticsLabel: 'Mode: smart glance',
  );
}
