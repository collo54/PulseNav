import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/layouts/mobile_reader_layout.dart';
import 'package:pulsenav/layouts/tablet_split_layout.dart';
import 'package:pulsenav/providers/app_startup_provider.dart';
import 'package:pulsenav/screens/calibration_screen.dart';
import 'package:pulsenav/screens/caregiver_decks_screen.dart';
import 'package:pulsenav/screens/learn_morse_screen.dart';
import 'package:pulsenav/screens/live_reader_screen.dart';
import 'package:pulsenav/ui/app_spacing.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/haptics/tactile_feedback.dart';
import 'package:pulsenav/ui/primary_navigation_shell.dart';
import 'package:pulsenav/ui/screens/initialization_screen.dart';
import 'package:pulsenav/ui/widgets/accessible_control.dart';

import '../support/fakes.dart';

class _FailedStartup extends AppStartupNotifier {
  @override
  StartupState build() => StartupState.bridgeUnavailable;
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  // Tall enough that lazy lists build every control.
  Size size = const Size(411, 4000),
  AppThemeMode mode = AppThemeMode.light,
  List<Override> extra = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [...fakeOverrides(), ...extra],
    child: MaterialApp(
      theme: AppTheme.build(mode),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2.0)),
        child: child!,
      ),
      home: screen,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Checks overflow, hit areas and semantics labels of every built control.
void _auditControls(WidgetTester tester, {int minControls = 1}) {
  expect(tester.takeException(), isNull, reason: 'overflow or build error');
  final finder = find.byType(AccessibleControl, skipOffstage: false);
  final controls = tester.widgetList<AccessibleControl>(finder).toList();
  expect(controls.length, greaterThanOrEqualTo(minControls));
  final screen = Offset.zero & tester.view.physicalSize;
  var i = 0;
  for (final c in controls) {
    final size = tester.getSize(finder.at(i));
    expect(size.width, greaterThanOrEqualTo(AppSpacing.touchMin),
        reason: '"${c.label}" width');
    final minH =
        c.edgeAction ? AppSpacing.edgeActionHeight : AppSpacing.touchMin;
    expect(size.height, greaterThanOrEqualTo(minH),
        reason: '"${c.label}" height');
    final rect = tester.getRect(finder.at(i));
    if (screen.overlaps(rect)) {
      final node = tester.getSemantics(finder.at(i));
      expect(node.label, contains(c.label), reason: 'semantics label');
    }
    i++;
  }
}

int _liveRegions(WidgetTester tester) => tester
    .widgetList<Semantics>(find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.liveRegion == true,
        skipOffstage: false))
    .length;

void main() {
  testWidgets('Initialization screen at 2.0x text', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const InitializationScreen(), extra: [
      appStartupProvider.overrideWith(_FailedStartup.new),
    ]);
    _auditControls(tester);
    expect(find.text('Retry'), findsOneWidget);
    expect(_liveRegions(tester), greaterThanOrEqualTo(1));
    handle.dispose();
  });

  testWidgets('Calibration at 2.0x text', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const CalibrationScreen());
    _auditControls(tester);
    expect(find.bySemanticsLabel(RegExp('Morse unit')), findsWidgets);
    handle.dispose();
  });

  testWidgets('Learn Morse menu at 2.0x text', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const LearnMorseScreen());
    _auditControls(tester, minControls: 4);
    expect(find.text('Continue block 1'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Caregiver Decks at 2.0x text', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const CaregiverDecksScreen());
    _auditControls(tester, minControls: 3);
    expect(find.text('Save deck'), findsOneWidget);
    handle.dispose();
  });

  for (final width in [599.0, 600.0]) {
    testWidgets('Live Reader at ${width.toInt()}dp and 2.0x text',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const LiveReaderScreen(), size: Size(width, 900));
      _auditControls(tester, minControls: 2);
      expect(find.byType(MobileReaderLayout),
          width < 600 ? findsOneWidget : findsNothing);
      expect(find.byType(TabletSplitLayout),
          width < 600 ? findsNothing : findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Camera view')), findsWidgets);
      handle.dispose();
    });
  }

  testWidgets('Navigation bar order matches PrimaryDestination order',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, const PrimaryNavigationShell());
    expect(tester.takeException(), isNull);
    final xs = <double>[];
    for (final d in PrimaryDestination.values) {
      final f = find.descendant(
          of: find.byType(NavigationBar), matching: find.text(d.label));
      expect(f, findsOneWidget, reason: d.label);
      xs.add(tester.getCenter(f).dx);
    }
    final sorted = [...xs]..sort();
    expect(xs, sorted);
    handle.dispose();
  });
}
