import 'package:material_ui/material_ui.dart';

import 'mobile_reader_layout.dart';
import 'tablet_split_layout.dart';

/// Chooses a layout from viewport width: below 600dp mobile, otherwise tablet.
/// The optional slots are passed to whichever layout is chosen.
class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({
    super.key,
    this.camera,
    this.oscilloscope,
    this.quickControls,
  });

  static const double tabletBreakpoint = 600;

  final Widget? camera;
  final Widget? oscilloscope;
  final Widget? quickControls;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return width >= tabletBreakpoint
            ? TabletSplitLayout(
                camera: camera,
                oscilloscope: oscilloscope,
                quickControls: quickControls,
              )
            : MobileReaderLayout(
                camera: camera,
                oscilloscope: oscilloscope,
                quickControls: quickControls,
              );
      },
    );
  }
}
