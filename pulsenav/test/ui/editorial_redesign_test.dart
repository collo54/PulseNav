import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/datamodels/tactile_read_result.dart';
import 'package:pulsenav/providers/ai_reader_provider.dart';
import 'package:pulsenav/providers/caregiver_decks_provider.dart';
import 'package:pulsenav/providers/learning_session_provider.dart';
import 'package:pulsenav/screens/calibration_screen.dart';
import 'package:pulsenav/screens/caregiver_decks_screen.dart';
import 'package:pulsenav/screens/learn_morse_screen.dart';
import 'package:pulsenav/screens/live_reader_screen.dart';
import 'package:pulsenav/screens/morse_cheat_sheet_screen.dart';
import 'package:pulsenav/screens/onboarding_screen.dart';
import 'package:pulsenav/ui/app_spacing.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/haptics/tactile_feedback.dart';
import 'package:pulsenav/ui/primary_navigation_shell.dart';
import 'package:pulsenav/ui/widgets/ai_distillation_card.dart';
import 'package:pulsenav/ui/widgets/pill_button.dart';
import 'package:pulsenav/ui/widgets/progress_track.dart';
import 'package:pulsenav/ui/widgets/three_zone_morse_keypad.dart';
import 'package:pulsenav/ui/widgets/week_track_row.dart';

import '../support/fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  Size size = const Size(360, 800),
  double textScale = 1.0,
  AppThemeMode mode = AppThemeMode.light,
  List<dynamic> extra = const [],
  FakeNativeBridge? bridge,
  bool disableAnimations = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [...fakeOverrides(bridge: bridge), ...extra.cast()],
    child: MaterialApp(
      theme: AppTheme.build(mode),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: child!,
      ),
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

class _TicketController extends CaregiverDecksController {
  @override
  CaregiverDecksState build() => const CaregiverDecksState(
        lastShareCode: 'ABC234',
        weekPracticed: [true, false, true, false, false, false, false],
      );
}

class _CloudBridge extends FakeNativeBridge {
  _CloudBridge(this.reply);
  final Map<String, dynamic> reply;

  @override
  Future<Map<String, dynamic>> runSmartGlance({
    required bool useCloudFallback,
    required int maxWords,
    bool deepVerify = false,
    String? cloudModel,
    String? inferenceMode,
    String? inferenceModeOverride,
  }) async =>
      reply;
}

/// Registers the bundled font so layout checks use real glyph widths instead
/// of the wide test font.
Future<void> _loadBundledFont() async {
  final loader = FontLoader('PlusJakartaSans');
  for (final w in ['Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    final bytes = File('assets/fonts/PlusJakartaSans-$w.ttf').readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    if (!Platform.environment.containsKey('PULSENAV_TEST_AHEM')) {
      await _loadBundledFont();
    }
  });

  group('NavigationBar', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('labels on one line at 360dp and ${scale}x font',
          (tester) async {
        final handle = tester.ensureSemantics();
        await _pump(tester, const PrimaryNavigationShell(), textScale: scale);
        expect(tester.takeException(), isNull);

        for (final d in PrimaryDestination.values) {
          final f = find.descendant(
              of: find.byType(NavigationBar), matching: find.text(d.shortLabel));
          expect(f, findsOneWidget, reason: d.shortLabel);
          final paragraph = tester.renderObject<RenderParagraph>(f);
          final painter = TextPainter(
            text: paragraph.text,
            textDirection: TextDirection.ltr,
            textScaler: paragraph.textScaler,
          )..layout(maxWidth: paragraph.size.width);
          expect(painter.computeLineMetrics().length, 1,
              reason: '${d.shortLabel} wraps');
          expect(paragraph.didExceedMaxLines, isFalse);
          // Full destination name is the Semantics label.
          expect(find.bySemanticsLabel(d.label), findsOneWidget,
              reason: d.label);
        }
        expect(tester.getSize(find.byType(NavigationBar)).height,
            greaterThanOrEqualTo(AppSpacing.edgeActionHeight));
        handle.dispose();
      });
    }

    testWidgets('short labels are Reader, Drill, Tune, Decks', (tester) async {
      expect(PrimaryDestination.values.map((d) => d.shortLabel),
          ['Reader', 'Drill', 'Tune', 'Decks']);
    });
  });

  group('PillButton states', () {
    Future<SemanticsNode> node(
      WidgetTester tester,
      PillButton pill,
    ) async {
      await _pump(tester, Scaffold(body: Center(child: pill)),
          size: const Size(411, 800));
      return tester.getSemantics(find.byType(PillButton));
    }

    testWidgets('enabled exposes its state word', (tester) async {
      final h = tester.ensureSemantics();
      final n = await node(
          tester, PillButton(label: 'Go', stateText: 'Ready', onPressed: () {}));
      expect(n.value, 'Ready');
      expect(find.byIcon(Icons.check), findsNothing);
      h.dispose();
    });

    testWidgets('selected exposes Active and shows a check icon',
        (tester) async {
      final h = tester.ensureSemantics();
      final n = await node(
          tester,
          PillButton(
              label: 'Spell mode',
              selected: true,
              stateText: 'Active',
              onPressed: () {}));
      expect(n.value, 'Active');
      expect(find.byIcon(Icons.check), findsOneWidget);
      h.dispose();
    });

    testWidgets('disabled exposes Off and keeps 56dp', (tester) async {
      final h = tester.ensureSemantics();
      final n = await node(tester, const PillButton(label: 'Go', onPressed: null));
      expect(n.value, 'Off');
      expect(tester.getSize(find.byType(PillButton)).height,
          greaterThanOrEqualTo(AppSpacing.touchMin));
      h.dispose();
    });

    testWidgets('playing exposes Playing; edge action is 72dp',
        (tester) async {
      final h = tester.ensureSemantics();
      final n = await node(
          tester,
          PillButton(
              label: 'Replay',
              edgeAction: true,
              selected: true,
              stateText: 'Playing',
              onPressed: () {}));
      expect(n.value, 'Playing');
      expect(tester.getSize(find.byType(PillButton)).height,
          greaterThanOrEqualTo(AppSpacing.edgeActionHeight));
      h.dispose();
    });

    testWidgets('old radio-circle state text is gone', (tester) async {
      await _pump(
          tester,
          Scaffold(
              body: Center(
                  child: PillButton(
                      label: 'Go', stateText: 'Ready', onPressed: () {}))));
      expect(find.text('Ready'), findsNothing);
      expect(find.byIcon(Icons.radio_button_unchecked), findsNothing);
    });
  });

  group('AI Distillation Card chips', () {
    Future<void> run(WidgetTester tester, Map<String, dynamic> reply) async {
      await _pump(
        tester,
        const Scaffold(body: SingleChildScrollView(child: AiDistillationCard())),
        bridge: _CloudBridge(reply),
      );
      final c = ProviderScope.containerOf(
          tester.element(find.byType(AiDistillationCard)));
      await tester
          .runAsync(() => c.read(aiReaderProvider.notifier).runSmartGlance());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('mint on-device result with icon plus text', (tester) async {
      await run(tester, {
        'distilledText': 'EXIT',
        'confidence': 0.9,
        'category': 'general',
        'inferenceSource': InferenceSource.onDevice.name,
      });
      expect(find.text('EXIT'), findsOneWidget);
      expect(find.text('ON-DEVICE'), findsOneWidget);
      expect(find.text('90%'), findsOneWidget);
      expect(find.byIcon(Icons.smartphone), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('outlined cloud result with icon plus text', (tester) async {
      await run(tester, {
        'distilledText': 'DOOR',
        'confidence': 0.5,
        'category': 'general',
        'inferenceSource': InferenceSource.inCloud.name,
      });
      expect(find.text('CLOUD'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.byIcon(Icons.cloud), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets('low confidence shows the cream callout and no confidence chip',
        (tester) async {
      await run(tester, {'distilledText': 'EXIT', 'confidence': 0.1});
      expect(find.text(kLowConfidenceMessage), findsOneWidget);
      expect(find.byIcon(Icons.warning), findsOneWidget);
      expect(find.text('10%'), findsNothing);
      expect(find.text('EXIT'), findsNothing);
      await tester.pump(const Duration(seconds: 10));
    });
  });

  group('Keypad', () {
    testWidgets('three full-height columns with hit areas of 56dp or more',
        (tester) async {
      final h = tester.ensureSemantics();
      await _pump(
        tester,
        Scaffold(
          body: SizedBox(
            height: 600,
            child: ThreeZoneMorseKeypad(
              onDot: () {},
              onDash: () {},
              onSubmit: () {},
              onWordSpace: () {},
              onClearInput: () {},
            ),
          ),
        ),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      for (final label in ['Dot', 'Submit letter or space', 'Dash']) {
        final r = tester.getSemantics(find.bySemanticsLabel(label)).rect;
        expect(r.height, 600, reason: label);
        expect(r.width, greaterThanOrEqualTo(AppSpacing.touchMin),
            reason: label);
      }
      h.dispose();
    });
  });

  group('Copy code', () {
    testWidgets('writes the code to the clipboard, confirms and announces',
        (tester) async {
      final h = tester.ensureSemantics();
      String? clipboard;
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String?;
        } else if (call.method == 'HapticFeedback.vibrate') {
          haptics.add('${call.arguments}');
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await _pump(
        tester,
        const CaregiverDecksScreen(),
        size: const Size(411, 4000),
        extra: [caregiverDecksControllerProvider.overrideWith(_TicketController.new)],
      );
      expect(find.text('ABC234'), findsOneWidget);
      haptics.clear();

      await tester.tap(find.text('Copy code'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(clipboard, 'ABC234');
      expect(haptics, contains('HapticFeedbackType.selectionClick'));
      final live = tester.getSemantics(find.bySemanticsLabel('Code copied'));
      expect(live.flagsCollection.isLiveRegion, isTrue);

      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Code copied'), findsNothing);
      h.dispose();
    });
  });

  group('Decks widgets', () {
    testWidgets('week track names each day and its state', (tester) async {
      final h = tester.ensureSemantics();
      await _pump(
        tester,
        const Scaffold(
          body: WeekTrackRow(
              practiced: [true, false, false, false, false, false, true]),
        ),
      );
      expect(
          find.bySemanticsLabel(RegExp(
              r'This week\. Monday practiced, Tuesday not practiced.*Sunday practiced')),
          findsOneWidget);
      expect(find.byIcon(Icons.check), findsNWidgets(2));
      h.dispose();
    });
  });

  group('Reduced motion', () {
    Future<void> pumpTrack(WidgetTester tester, bool reduced) => _pump(
          tester,
          const Scaffold(body: ProgressTrack(total: 4, currentIndex: 1)),
          disableAnimations: reduced,
        );

    testWidgets('segments animate by default', (tester) async {
      await pumpTrack(tester, false);
      expect(find.byType(AnimatedContainer), findsNWidgets(4));
    });

    testWidgets('segments do not animate when animations are disabled',
        (tester) async {
      await pumpTrack(tester, true);
      expect(find.byType(AnimatedContainer), findsNothing);
    });

    testWidgets('track label reads "Prompt 2 of 4"', (tester) async {
      final h = tester.ensureSemantics();
      await pumpTrack(tester, false);
      expect(find.bySemanticsLabel('Prompt 2 of 4'), findsOneWidget);
      h.dispose();
    });
  });

  group('No overflow at 360dp and 200 percent font', () {
    final screens = <String, Widget Function()>{
      'Live Reader': () => const LiveReaderScreen(),
      'Calibration': () => const CalibrationScreen(),
      'Learn Morse menu': () => const LearnMorseScreen(),
      'Decks': () => const CaregiverDecksScreen(),
      'Onboarding': () => const OnboardingScreen(),
      'Cheat sheet': () => const MorseCheatSheetScreen(),
    };
    for (final mode in AppThemeMode.values) {
      screens.forEach((name, build) {
        testWidgets('$name in ${mode.name}', (tester) async {
          await _pump(tester, build(), textScale: 2.0, mode: mode);
          expect(tester.takeException(), isNull);
        });
      });
    }

    testWidgets('Learn Morse drill session', (tester) async {
      await _pump(tester, const LearnMorseScreen(), textScale: 2.0);
      final c = ProviderScope.containerOf(
          tester.element(find.byType(LearnMorseScreen)));
      await tester
          .runAsync(() => c.read(learningSessionProvider.notifier).startQuickstart());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.byType(ProgressTrack), findsOneWidget);
      await tester.pump(const Duration(seconds: 20));
    });
  });
}
