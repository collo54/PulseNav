import 'package:material_ui/material_ui.dart';

import '../haptics/tactile_feedback.dart';

/// App bar title: the short name is shown, the full destination name is the
/// header Semantics label (requirement 10.13), so no title truncates.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle(this.destination, {super.key});

  final PrimaryDestination destination;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      label: destination.label,
      excludeSemantics: true,
      child: Text(destination.shortLabel),
    );
  }
}
