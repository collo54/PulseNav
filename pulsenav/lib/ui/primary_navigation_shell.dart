import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../screens/calibration_screen.dart';
import '../screens/caregiver_decks_screen.dart';
import '../screens/learn_morse_screen.dart';
import '../screens/live_reader_screen.dart';
import 'haptics/tactile_feedback.dart';

/// The currently selected primary destination. The Live Reader is the default.
class SelectedDestinationNotifier extends Notifier<PrimaryDestination> {
  @override
  PrimaryDestination build() => PrimaryDestination.liveTactileReader;

  void select(PrimaryDestination destination) => state = destination;
}

final selectedDestinationProvider =
    NotifierProvider<SelectedDestinationNotifier, PrimaryDestination>(
        SelectedDestinationNotifier.new);

/// Bottom-navigation shell. Only the selected screen is built; switching
/// disposes the previous one (stopping the camera and releasing volume keys).
/// Each screen emits its own Activity-Start signature in initState, so the
/// shell does not emit one.
class PrimaryNavigationShell extends ConsumerWidget {
  const PrimaryNavigationShell({super.key});

  static const _icons = <PrimaryDestination, IconData>{
    PrimaryDestination.liveTactileReader: Icons.sensors,
    PrimaryDestination.learnMorseDrill: Icons.school,
    PrimaryDestination.calibrationSensitivity: Icons.tune,
    PrimaryDestination.practiceDecksCaregiverSync: Icons.style,
  };

  Widget _screenFor(PrimaryDestination d) => switch (d) {
        PrimaryDestination.liveTactileReader => const LiveReaderScreen(),
        PrimaryDestination.learnMorseDrill => const LearnMorseScreen(),
        PrimaryDestination.calibrationSensitivity => const CalibrationScreen(),
        PrimaryDestination.practiceDecksCaregiverSync =>
          const CaregiverDecksScreen(),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(selectedDestinationProvider);
    return Scaffold(
      body: KeyedSubtree(
        key: ValueKey<PrimaryDestination>(selected),
        child: _screenFor(selected),
      ),
      bottomNavigationBar: Semantics(
        container: true,
        explicitChildNodes: true,
        label: 'Primary navigation',
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: NavigationBar(
            selectedIndex: selected.index,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) => ref
                .read(selectedDestinationProvider.notifier)
                .select(PrimaryDestination.values[i]),
            destinations: [
              for (final d in PrimaryDestination.values)
                _destination(ref, d, selected),
            ],
          ),
        ),
      ),
    );
  }

  Widget _destination(
    WidgetRef ref,
    PrimaryDestination d,
    PrimaryDestination selected,
  ) {
    return Semantics(
      container: true,
      button: true,
      selected: d == selected,
      label: d.label,
      excludeSemantics: true,
      onTap: () => ref.read(selectedDestinationProvider.notifier).select(d),
      child: NavigationDestination(
        icon: Icon(_icons[d]),
        label: d.shortLabel,
        tooltip: '',
      ),
    );
  }
}
