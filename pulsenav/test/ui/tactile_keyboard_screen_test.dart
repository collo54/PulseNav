import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/core/keyboard_volume_action.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/screens/tactile_keyboard_screen.dart';

import '../support/fakes.dart';

/// Widget tests for the Tactile_Keyboard_Screen (tactile-keyboard 3.9, 4.3,
/// 4.10, 4.13, 13.2, 13.3, 13.14, 14.2).
Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeNativeBridge bridge, {
  Size size = const Size(360, 740),
  double textScale = 1.0,
  AppThemeMode theme = AppThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: fakeOverrides(bridge: bridge),
    child: MaterialApp(
      theme: AppTheme.build(theme),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: const TactileKeyboardScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

/// Lets page debounce and Morse timers finish.
Future<void> _drain(WidgetTester tester) =>
    tester.pump(const Duration(seconds: 10));

void main() {
  testWidgets('quadrant semantics: labels, button flag, tap and Explore action',
      (tester) async {
    final handle = tester.ensureSemantics();
    final bridge = FakeNativeBridge();
    final c = await _pump(tester, bridge);

    final labels = {
      'A, dot dash, top left',
      'B, dash dot dot dot, top right',
      'C, dash dot dash dot, bottom left',
      'D, dash dot dot, bottom right',
    };
    for (final l in labels) {
      expect(find.bySemanticsLabel(l), findsOneWidget, reason: l);
    }
    final node = tester.getSemantics(find.bySemanticsLabel('A, dot dash, top left'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    // Activate commits the character.
    tester.semantics.tap(find.semantics.byLabel('A, dot dash, top left'));
    await tester.pump();
    expect(c.read(keyboardProvider).buffer.text, 'A');

    // The Explore custom action is offered and does not commit.
    final data = node.getSemanticsData();
    expect(data.customSemanticsActionIds, isNotNull);
    final explore = data.customSemanticsActionIds!
        .map(CustomSemanticsAction.getAction)
        .whereType<CustomSemanticsAction>()
        .map((a) => a.label);
    expect(explore, ['Explore']);
    tester.semantics.performAction(
      find.semantics.byLabel('B, dash dot dot dot, top right'),
      SemanticsAction.customAction,
      args: CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Explore'),
      ),
    );
    await tester.pump();
    expect(c.read(keyboardProvider).buffer.text, 'A');

    await _drain(tester);
    handle.dispose();
  });

  testWidgets('empty quadrants on the last page are labelled and not buttons',
      (tester) async {
    final handle = tester.ensureSemantics();
    final c = await _pump(tester, FakeNativeBridge());
    for (var i = 0; i < 10; i++) {
      c.read(keyboardProvider.notifier)
          .onVolumeKeyAccepted(KeyboardVolumeActionKind.pageNext);
    }
    await _drain(tester);
    expect(find.bySemanticsLabel('Empty, top right'), findsOneWidget);
    final node = tester.getSemantics(find.bySemanticsLabel('Empty, top right'));
    expect(node.flagsCollection.isButton, isFalse);
    handle.dispose();
  });

  testWidgets('mode node offers the five custom actions', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, FakeNativeBridge());
    final data = tester.getSemantics(find.bySemanticsLabel('Compose')).getSemanticsData();
    final labels = data.customSemanticsActionIds!
        .map(CustomSemanticsAction.getAction)
        .whereType<CustomSemanticsAction>()
        .map((a) => a.label)
        .toSet();
    expect(labels, {
      'Format and send',
      'Delete last character',
      'Clear message',
      'Next page',
      'Previous page',
    });
    handle.dispose();
  });

  testWidgets('focus order: back, status, then quadrants in reading order',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, FakeNativeBridge());
    final order = tester.semantics
        .simulatedAccessibilityTraversal()
        .map((n) => n.label)
        .toList();
    int at(bool Function(String) test) => order.indexWhere(test);
    final back = at((l) => l.contains('Back'));
    final mode = at((l) => l == 'Compose');
    final q = [
      at((l) => l.endsWith('top left')),
      at((l) => l.endsWith('top right')),
      at((l) => l.endsWith('bottom left')),
      at((l) => l.endsWith('bottom right')),
    ];
    expect(back, greaterThanOrEqualTo(0), reason: '$order');
    expect(mode, greaterThan(back));
    expect(q[0], greaterThan(mode));
    expect(q[1], greaterThan(q[0]));
    expect(q[2], greaterThan(q[1]));
    expect(q[3], greaterThan(q[2]));
    handle.dispose();
  });

  testWidgets('announcements go through a live region', (tester) async {
    final handle = tester.ensureSemantics();
    final c = await _pump(tester, FakeNativeBridge());
    c.read(keyboardProvider.notifier).onCommitTap(0);
    await tester.pump();
    final node = tester.getSemantics(find.bySemanticsLabel('Added A'));
    expect(node.flagsCollection.isLiveRegion, isTrue);

    c.read(keyboardProvider.notifier).onClearTwoFingerTap();
    await tester.pump();
    expect(find.bySemanticsLabel('Message cleared'), findsOneWidget);
    expect(find.bySemanticsLabel('Added A'), findsNothing);
    await _drain(tester);
    handle.dispose();
  });

  testWidgets('open sets volume keys and keep-screen-on; close releases them',
      (tester) async {
    final bridge = FakeNativeBridge();
    await _pump(tester, bridge);
    expect(bridge.calls, contains('setVolumeKeysActive(true)'));
    expect(bridge.calls, contains('setKeepScreenOn(true)'));

    bridge.calls.clear();
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(bridge.calls, contains('setVolumeKeysActive(false)'));
    expect(bridge.calls, contains('setKeepScreenOn(false)'));
    expect(bridge.calls, contains('stopHaptics'));
    await _drain(tester);
  });

  testWidgets('volume keys page and never run Smart Glance', (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pump(tester, bridge);
    bridge.calls.clear();

    bridge.volumeController
        .add(const VolumeKeyEvent(direction: VolumeKeyDirection.down));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(keyboardProvider).page, 2);
    bridge.volumeController
        .add(const VolumeKeyEvent(direction: VolumeKeyDirection.up));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(keyboardProvider).page, 1);
    await _drain(tester);

    expect(bridge.calls.where((s) => s.startsWith('runSmartGlance')), isEmpty);
  });

  testWidgets('a held volume key repeat is ignored and never runs Smart Glance',
      (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pump(tester, bridge);
    expect(c.read(keyboardProvider).mode, KeyboardMode.compose);
    bridge.calls.clear();
    bridge.volumeController
        .add(const VolumeKeyEvent(
            direction: VolumeKeyDirection.up, repeatCount: 3));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(keyboardProvider).page, 1);
    expect(bridge.calls.where((s) => s.startsWith('runSmartGlance')), isEmpty);
    await _drain(tester);
  });

  group('layout without overflow', () {
    final sizes = {
      'portrait': const Size(360, 740),
      'landscape': const Size(740, 360),
    };
    for (final theme in AppThemeMode.values) {
      for (final e in sizes.entries) {
        testWidgets('${theme.name} ${e.key} at 200% font', (tester) async {
          final c = await _pump(tester, FakeNativeBridge(),
              size: e.value, textScale: 2.0, theme: theme);
          final n = c.read(keyboardProvider.notifier);
          for (var i = 0; i < 4; i++) {
            n.onCommitTap(i);
          }
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
          expect(find.byType(TactileKeyboardScreen), findsOneWidget);
          await _drain(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
