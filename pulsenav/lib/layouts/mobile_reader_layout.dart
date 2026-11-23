import 'package:material_ui/material_ui.dart';

import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/widgets/ai_distillation_card.dart';
import '../ui/widgets/hybrid_routing_inspector.dart';
import 'placeholder_panel.dart';

/// Single-pane layout used below 600dp.
///
/// Slots default to placeholders until the real widgets are supplied.
class MobileReaderLayout extends StatelessWidget {
  const MobileReaderLayout({
    super.key,
    this.camera,
    this.oscilloscope,
    this.quickControls,
  });

  final Widget? camera;
  final Widget? oscilloscope;
  final Widget? quickControls;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return ColoredBox(
      color: palette.canvas,
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          camera ??
              const PlaceholderPanel(
                  label: 'Camera and ROI overlay', minHeight: 240),
          const SizedBox(height: AppSpacing.md),
          oscilloscope ??
              const PlaceholderPanel(label: 'Live Morse Oscilloscope'),
          const SizedBox(height: AppSpacing.md),
          const AiDistillationCard(),
          const SizedBox(height: AppSpacing.md),
          quickControls ?? const PlaceholderPanel(label: 'Quick Controls'),
          const SizedBox(height: AppSpacing.md),
          const HybridRoutingInspector(compact: true),
        ],
      ),
    );
  }
}
