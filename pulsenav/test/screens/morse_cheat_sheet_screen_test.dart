import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/morse_cheat_sheet.dart';
import 'package:pulsenav/datamodels/practice_deck.dart';
import 'package:pulsenav/providers/caregiver_decks_provider.dart';
import 'package:pulsenav/providers/learning_session_provider.dart';
import 'package:pulsenav/providers/preferences_provider.dart';
import 'package:pulsenav/providers/remote_config_provider.dart';
import 'package:pulsenav/screens/learn_morse_screen.dart';
import 'package:pulsenav/screens/morse_cheat_sheet_screen.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/core/ai_orchestrator.dart';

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
  Widget home,
  FakeNativeBridge bridge, {
  Size size = const Size(411, 4000),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: fakeOverrides(bridge: bridge),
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

Finder _tile(String label) => find.bySemanticsLabel(label);

void main() {
  setUpAll(() async {
    if (!Platform.environment.containsKey('PULSENAV_TEST_AHEM')) {
      await _loadBundledFont();
    }
  });

  testWidgets('opens from the Drill tab without replaying Activity-Start',
      (tester) async {
    final bridge = FakeNativeBridge();
    await _pump(tester, const LearnMorseScreen(), bridge);
    final rawBefore = bridge.rawWaveforms.length;

    await tester.tap(find.text('Cheat sheet'));
    await tester.pumpAndSettle();

    expect(find.byType(MorseCheatSheetScreen), findsOneWidget);
    expect(find.text('Search characters'), findsOneWidget);
    expect(bridge.rawWaveforms.length, rawBefore,
        reason: 'no Activity-Start on push');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(MorseCheatSheetScreen), findsNothing);
    expect(bridge.rawWaveforms.length, rawBefore,
        reason: 'no Activity-Start on pop');
  });

  testWidgets('every codec character is present, in three sections',
      (tester) async {
    final h = tester.ensureSemantics();
    await _pump(tester, const MorseCheatSheetScreen(), FakeNativeBridge());
    for (final e in MorseCheatSheet.entries()) {
      expect(_tile(MorseCheatSheet.semanticsLabel(e)), findsOneWidget,
          reason: e.char);
    }
    expect(find.text('Letters'), findsOneWidget);
    expect(find.text('Numbers'), findsOneWidget);
    expect(find.text('Symbols'), findsOneWidget);
    h.dispose();
  });

  testWidgets('Semantics label format', (tester) async {
    final h = tester.ensureSemantics();
    await _pump(tester, const MorseCheatSheetScreen(), FakeNativeBridge());
    expect(_tile('A, dot dash'), findsOneWidget);
    expect(_tile('Question mark, dot dot dash dash dot dot'), findsOneWidget);
    h.dispose();
  });

  testWidgets('search narrows the tiles and shows "No match"', (tester) async {
    final h = tester.ensureSemantics();
    await _pump(tester, const MorseCheatSheetScreen(), FakeNativeBridge());
    await tester.enterText(find.byType(TextField), 'question');
    await tester.pump();
    expect(_tile('Question mark, dot dot dash dash dot dot'), findsOneWidget);
    expect(_tile('A, dot dash'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pump();
    expect(find.text('No match'), findsOneWidget);
    h.dispose();
  });

  testWidgets('a tap pulses the character with the effective timing',
      (tester) async {
    final h = tester.ensureSemantics();
    final bridge = FakeNativeBridge();
    final c = await _pump(tester, const MorseCheatSheetScreen(), bridge);

    final rc = c.read(remoteConfigProvider);
    final prefs = c.read(preferencesProvider);
    final unit = RemoteConfigResolver.effectiveMorseUnitMs(
        rc, c.read(hasStoredPreferencesProvider) ? prefs : null);
    final gap = RemoteConfigResolver.effectiveInterLetterGap(rc, prefs);

    await tester.tap(_tile('A, dot dash'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(bridge.calls, contains('pulseMorse(A, $unit, $gap)'));
    // No AI call (and the fake Firestore would throw on any write).
    expect(bridge.calls.where((s) => s.startsWith('runSmartGlance')), isEmpty);
    expect(tester.takeException(), isNull);
    h.dispose();
  });

  testWidgets('a tap during playback stops it', (tester) async {
    final h = tester.ensureSemantics();
    final bridge = FakeNativeBridge()..morseGate = Completer<void>();
    await _pump(tester, const MorseCheatSheetScreen(), bridge);

    await tester.tap(_tile('E, dot'));
    await tester.pump();
    expect(bridge.calls.where((s) => s.startsWith('pulseMorse(E')).length, 1);
    expect(bridge.calls, isNot(contains('stopHaptics')));

    await tester.tap(_tile('T, dash'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(bridge.calls, contains('stopHaptics'));
    expect(bridge.calls.where((s) => s.startsWith('pulseMorse(T')), isEmpty);

    bridge.morseGate!.complete();
    await tester.pump();
    h.dispose();
  });

  testWidgets('leaving the screen stops playback', (tester) async {
    final h = tester.ensureSemantics();
    final bridge = FakeNativeBridge()..morseGate = Completer<void>();
    await _pump(tester, const LearnMorseScreen(), bridge);
    await tester.tap(find.text('Cheat sheet'));
    await tester.pumpAndSettle();

    await tester.tap(_tile('E, dot'));
    await tester.pump();
    expect(bridge.calls, isNot(contains('stopHaptics')));

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(bridge.calls, contains('stopHaptics'));

    bridge.morseGate!.complete();
    await tester.pump();
    h.dispose();
  });

  testWidgets('opening it during a drill session is not an answer',
      (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pump(tester, const LearnMorseScreen(), bridge);
    await tester.runAsync(
        () => c.read(learningSessionProvider.notifier).startQuickstart());
    await tester.pump();
    final before = c.read(learningSessionProvider);

    await tester.tap(find.text('Cheat sheet'));
    await tester.pumpAndSettle();
    expect(find.byType(MorseCheatSheetScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    final after = c.read(learningSessionProvider);
    expect(after.phase, before.phase);
    expect(after.promptIndex, before.promptIndex);
    expect(after.attempts, 0);
    expect(after.enteredText, before.enteredText);
    await tester.pump(const Duration(seconds: 20));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('no overflow at 360dp and ${scale}x font', (tester) async {
      await _pump(tester, const MorseCheatSheetScreen(), FakeNativeBridge(),
          size: const Size(360, 800), textScale: scale);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('600dp and wider uses six columns', (tester) async {
    await _pump(tester, const MorseCheatSheetScreen(), FakeNativeBridge(),
        size: const Size(700, 4000));
    final a = tester.getTopLeft(find.text('A').first);
    final f = tester.getTopLeft(find.text('F').first);
    // The first six letters share the first row.
    expect(f.dy, a.dy);
    final g = tester.getTopLeft(find.text('G').first);
    expect(g.dy, greaterThan(a.dy));
  });

  group('dedupeDecks', () {
    PracticeDeck deck(String id, {String? code, DeckSourceType? type}) =>
        PracticeDeck(
          id: id,
          title: 'Deck 01',
          sourceType: type ?? DeckSourceType.caregiverCurated,
          shareCode: code,
          updatedAt: DateTime.utc(2025),
        );

    test('a published deck and its imported copy show once', () {
      final shown = dedupeDecks([
        deck('shared_ABC234', code: 'ABC234'),
        deck('custom_1', code: 'ABC234'),
      ]);
      expect(shown.length, 1);
      expect(shown.single.id, 'custom_1');
    });

    test('decks without a share code and different codes are kept', () {
      final shown = dedupeDecks([
        deck('custom_1'),
        deck('custom_2'),
        deck('custom_3', code: 'AAAAAA'),
        deck('custom_4', code: 'BBBBBB'),
      ]);
      expect(shown.length, 4);
    });
  });
}
