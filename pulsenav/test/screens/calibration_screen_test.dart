import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/screens/calibration_screen.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/widgets/accessible_control.dart';

import '../support/fakes.dart';

/// Widget tests for the Tune tab card layout (tactile-keyboard 1.1, 1.3, 1.4,
/// 1.8).
class _PushCounter extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

Future<_PushCounter> _pump(
  WidgetTester tester, {
  AppThemeMode mode = AppThemeMode.light,
  double textScale = 1.0,
  DateTime Function()? clock,
}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final observer = _PushCounter();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...fakeOverrides(),
      if (clock != null) keyboardClockProvider.overrideWithValue(clock),
    ],
    child: MaterialApp(
      theme: AppTheme.build(mode),
      navigatorObservers: [observer],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const CalibrationScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return observer;
}

void main() {
  testWidgets('cards are ordered Morse unit, Inter-letter gap, Tactile keyboard',
      (tester) async {
    await _pump(tester);
    final unit = tester.getTopLeft(find.text('Morse unit')).dy;
    final gap = tester.getTopLeft(find.text('Inter-letter gap')).dy;
    final kb = tester.getTopLeft(find.text('Tactile keyboard')).dy;
    expect(unit, lessThan(gap));
    expect(gap, lessThan(kb));
    expect(find.textContaining('Account'), findsNothing);
  });

  testWidgets('a second press within 500 ms pushes only one route',
      (tester) async {
    final now = DateTime(2024);
    final observer = await _pump(tester, clock: () => now);
    final before = observer.pushes;
    final button = tester.widget<AccessibleControl>(
        find.widgetWithText(AccessibleControl, 'Open tactile keyboard').first);
    button.onPressed!();
    button.onPressed!();
    await tester.pump(const Duration(milliseconds: 100));
    expect(observer.pushes - before, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  for (final mode in AppThemeMode.values) {
    testWidgets('no overflow at 360 dp and 200% font scale ($mode)',
        (tester) async {
      await _pump(tester, mode: mode, textScale: 2.0);
      expect(tester.takeException(), isNull);
      expect(find.text('Morse unit'), findsOneWidget);
    });
  }
}
