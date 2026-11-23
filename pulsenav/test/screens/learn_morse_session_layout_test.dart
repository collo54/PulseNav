import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/datamodels/route_event.dart';
import 'package:pulsenav/providers/learning_session_provider.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';
import 'package:pulsenav/screens/learn_morse_screen.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/widgets/telemetry_badges.dart';

import '../support/fakes.dart';

Future<void> _loadBundledFont() async {
  final loader = FontLoader('PlusJakartaSans');
  for (final w in ['Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/PlusJakartaSans-$w.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget home, {
  required Size size,
  double textScale = 1.0,
  List<Override> extra = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [...fakeOverrides(bridge: FakeNativeBridge()), ...extra],
    child: MaterialApp(
      theme: AppTheme.build(AppThemeMode.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

void main() {
  setUpAll(() async {
    if (!Platform.environment.containsKey('PULSENAV_TEST_AHEM')) {
      await _loadBundledFont();
    }
  });

  for (final size in const [Size(411, 914), Size(360, 780)]) {
    for (final scale in const [1.0, 2.0]) {
      for (final phase in const ['introduce', 'input']) {
        testWidgets('session top panel reachable: $phase ${size.width}dp '
            '${scale}x', (tester) async {
          final c = await _pump(tester, const LearnMorseScreen(),
              size: size, textScale: scale);
          final n = c.read(learningSessionProvider.notifier);
          await tester.runAsync(() =>
              phase == 'introduce' ? n.startCurrentBlock() : n.startQuickstart());
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 100));
          expect(c.read(learningSessionProvider).phase,
              phase == 'introduce' ? SessionPhase.introduce : isNot(SessionPhase.idle));

          for (final label in ['Cheat sheet', 'Play Suffix Only', 'End session']) {
            final f = find.text(label);
            expect(f, findsOneWidget, reason: label);
            await tester.ensureVisible(f);
            await tester.pump();
            final r = tester.getRect(f);
            expect(r.top, greaterThanOrEqualTo(0), reason: label);
            expect(r.bottom, lessThanOrEqualTo(size.height), reason: label);
          }
          expect(tester.takeException(), isNull);
          await tester.pump(const Duration(seconds: 20));
        });
      }
    }
  }

  testWidgets('empty entry shows "You entered" label and placeholder tile',
      (tester) async {
    final h = tester.ensureSemantics();
    final c = await _pump(tester, const LearnMorseScreen(),
        size: const Size(411, 914));
    await tester.runAsync(
        () => c.read(learningSessionProvider.notifier).startQuickstart());
    await tester.pump();
    expect(find.text('You entered'), findsOneWidget);
    expect(find.textContaining('(nothing)'), findsNothing);
    expect(find.bySemanticsLabel('You entered: nothing'), findsOneWidget);
    await tester.pump(const Duration(seconds: 20));
    h.dispose();
  });

  group('route pill before any request', () {
    Future<void> pumpPill(WidgetTester tester, OnDeviceStatus? status) =>
        _pump(tester, const Scaffold(body: TelemetryBadges()),
            size: const Size(411, 914),
            extra: [
              onDeviceModelProvider.overrideWith((ref) => status == null
                  ? const Stream<OnDeviceModelEvent>.empty()
                  : Stream.value(OnDeviceModelEvent(status: status))),
            ]);

    testWidgets('UNAVAILABLE shows CLOUD, not ON-DEVICE', (tester) async {
      final h = tester.ensureSemantics();
      await pumpPill(tester, OnDeviceStatus.UNAVAILABLE);
      expect(find.text('CLOUD'), findsOneWidget);
      expect(find.text('ON-DEVICE'), findsNothing);
      expect(find.bySemanticsLabel('Cloud, on-device model unavailable'),
          findsOneWidget);
      h.dispose();
    });

    testWidgets('AVAILABLE shows ON-DEVICE', (tester) async {
      await pumpPill(tester, OnDeviceStatus.AVAILABLE);
      expect(find.text('ON-DEVICE'), findsOneWidget);
      expect(find.text('CLOUD'), findsNothing);
    });
  });
}
