// Validates: Requirements 3.7, 3.14, 15.9, 17.1
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/message_disclosures.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
import 'package:pulsenav/providers/message_consent_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/haptics/tactile_control.dart';
import 'package:pulsenav/ui/screens/message_reader_screen.dart';
import 'package:pulsenav/ui/screens/notification_setup_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

/// Widget tests for the Notification_Setup_Screen.
Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeNativeBridge bridge, {
  Size size = const Size(360, 4000),
  double textScale = 1.0,
  AppThemeMode theme = AppThemeMode.light,
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final store = await SharedPreferences.getInstance();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...fakeOverrides(bridge: bridge),
      messageConsentPrefsProvider.overrideWithValue(Future.value(store)),
    ],
    child: MaterialApp(
      theme: AppTheme.build(theme),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => NotificationSetupScreen(
                    readerBuilder: (_) => const MessageReaderScreen(),
                  ),
                ),
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('go'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

/// Bridge whose contact permission request throws a typed exception.
class _ThrowingContactsBridge extends FakeNativeBridge {
  _ThrowingContactsBridge() {
    getContactPermissionStateReply =
        const ContactPermissionState(granted: false, blocked: false);
  }

  @override
  Future<ContactPermissionResult> requestContactPermission() async {
    requestContactPermissionCalls++;
    throw StateError('boom');
  }
}

/// Pops back to the first route so a pushed reader closes while its provider
/// is alive.
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 30));
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((r) => r.isFirst);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('disclosure equals docs/play-data-disclosure.md', (tester) async {
    final file = [
      File('../docs/play-data-disclosure.md'),
      File('docs/play-data-disclosure.md'),
    ].firstWhere((f) => f.existsSync());
    final lines = file.readAsLinesSync();
    final at = lines.indexWhere((l) => l.trim() == '## Prominent_Disclosure');
    expect(at, isNonNegative);
    final doc = lines.skip(at + 1).firstWhere((l) => l.trim().isNotEmpty);
    expect(ProminentDisclosure.text, doc);

    final bridge = FakeNativeBridge()
      ..accessStateReply =
          const NotificationAccessState(granted: false, connected: false);
    await _pump(tester, bridge);
    final shown = tester.widget<Text>(find.text(ProminentDisclosure.text));
    expect(shown.data, doc);
    await _drain(tester);
  });

  testWidgets('no preselection, no focus, no switch, no Done control',
      (tester) async {
    final bridge = FakeNativeBridge()
      ..accessStateReply =
          const NotificationAccessState(granted: false, connected: false);
    await _pump(tester, bridge);

    for (final label in ['Use AI summaries', 'Keep messages on this phone']) {
      final c = tester.widget<TactileControl>(
          find.widgetWithText(TactileControl, label));
      expect(c.selected, isFalse, reason: label);
    }
    expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('openSettings'));
    expect(find.byType(Switch), findsNothing);
    expect(find.text('AI summaries'), findsNothing);
    expect(find.textContaining('Done'), findsNothing);
    await _drain(tester);
  });

  testWidgets('Back records no answer', (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pump(tester, bridge);
    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(find.byType(NotificationSetupScreen), findsNothing);
    expect(c.read(messageConsentProvider).summaryConsent,
        AiSummaryConsent.unanswered);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(MessageConsentNotifier.consentKey), isNull);
    await _drain(tester);
  });

  for (final entry in {
    'Use AI summaries': AiSummaryConsent.on,
    'Keep messages on this phone': AiSummaryConsent.off,
  }.entries) {
    testWidgets('"${entry.key}" with access on opens the reader',
        (tester) async {
      final bridge = FakeNativeBridge(); // access granted by default
      final c = await _pump(tester, bridge);
      await tester.tap(find.widgetWithText(TactileControl, entry.key));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(NotificationSetupScreen), findsNothing);
      expect(find.byType(MessageReaderScreen), findsOneWidget);
      expect(c.read(messageConsentProvider).summaryConsent, entry.value);
      await _drain(tester);
    });

    testWidgets(
        '"${entry.key}" with access off stays and focuses "Open settings"',
        (tester) async {
      final bridge = FakeNativeBridge()
        ..accessStateReply =
            const NotificationAccessState(granted: false, connected: false);
      final c = await _pump(tester, bridge);
      expect(find.byType(Switch), findsNothing);

      await tester.tap(find.widgetWithText(TactileControl, entry.key));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(NotificationSetupScreen), findsOneWidget);
      expect(find.byType(MessageReaderScreen), findsNothing);
      expect(c.read(messageConsentProvider).summaryConsent, entry.value);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'openSettings');
      expect(
          find.text(NotificationSetupTexts.aiAnswer(
              entry.value == AiSummaryConsent.on)),
          findsOneWidget);
      // The switch appears only after an answer.
      expect(find.byType(Switch), findsOneWidget);
      await _drain(tester);
    });
  }

  group('Contacts section', () {
    FakeNativeBridge bridgeWith({
      bool granted = false,
      bool blocked = false,
    }) =>
        FakeNativeBridge()
          ..getContactPermissionStateReply =
              ContactPermissionState(granted: granted, blocked: blocked);

    Finder allow() => find.widgetWithText(
        TactileControl, NotificationSetupTexts.allowContacts);

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets(
        'disclosure sits directly above "Allow contacts"; nothing requests '
        'the permission except that button', (tester) async {
      final bridge = bridgeWith()
        ..accessStateReply =
            const NotificationAccessState(granted: false, connected: false);
      await _pump(tester, bridge);

      final disclosureFinder = find.text(ContactsDisclosure.text);
      expect(disclosureFinder, findsOneWidget);
      final title = tester.getTopLeft(find.text('Contacts')).dy;
      final top = tester.getTopLeft(disclosureFinder).dy;
      final bottom = tester.getBottomLeft(disclosureFinder).dy;
      final button = tester.getTopLeft(allow()).dy;
      expect(title, lessThan(top));
      expect(bottom, lessThanOrEqualTo(button));
      expect(tester.widget<Text>(disclosureFinder).style?.fontSize,
          greaterThanOrEqualTo(16));

      for (final e in find.byType(TactileControl).evaluate()) {
        final c = e.widget as TactileControl;
        final y = tester.getTopLeft(find.byWidget(c)).dy;
        expect(y > bottom && y < button, isFalse, reason: c.label);
      }
      expect(tester.getSize(allow()).height, greaterThanOrEqualTo(56));

      await tester.tap(find.widgetWithText(TactileControl, 'Open settings'));
      await settle(tester);
      await tester.tap(
          find.widgetWithText(TactileControl, 'Keep messages on this phone'));
      await settle(tester);
      expect(bridge.requestContactPermissionCalls, 0);
      expect(find.text(NotificationSetupTexts.contactsOff), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('disclosure is a focusable semantics node', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, bridgeWith());
      expect(
        tester.getSemantics(find.text(ContactsDisclosure.text)),
        isSemantics(isFocusable: true, label: ContactsDisclosure.text),
      );
      expect(tester.getSemantics(allow()).label,
          contains(NotificationSetupTexts.allowContacts));
      handle.dispose();
      await _drain(tester);
    });

    testWidgets('granted at start: button hidden, allowed text, App info',
        (tester) async {
      final bridge = bridgeWith(granted: true);
      await _pump(tester, bridge);
      expect(allow(), findsNothing);
      expect(find.text(NotificationSetupTexts.contactsAllowed), findsOneWidget);
      expect(find.text(NotificationSetupTexts.contactsTurnOff), findsOneWidget);
      expect(bridge.requestContactPermissionCalls, 0);
      await tester.tap(find.widgetWithText(TactileControl, 'Open App info'));
      await settle(tester);
      expect(bridge.openAppInfoSettingsCalls, 1);
      await _drain(tester);
    });

    testWidgets('press requests once; granted result switches the state',
        (tester) async {
      final bridge = bridgeWith()
        ..requestContactPermissionReply = ContactPermissionResult.granted;
      await _pump(tester, bridge);
      await tester.tap(allow());
      await settle(tester);
      expect(bridge.requestContactPermissionCalls, 1);
      expect(allow(), findsNothing);
      expect(find.text(NotificationSetupTexts.contactsAllowed), findsOneWidget);
      expect(find.text(NotificationSetupTexts.contactsTurnOff), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('denied: off text, explanation, button stays enabled',
        (tester) async {
      final bridge = bridgeWith()
        ..requestContactPermissionReply = ContactPermissionResult.denied;
      await _pump(tester, bridge);
      await tester.tap(allow());
      await settle(tester);
      expect(find.text(NotificationSetupTexts.contactsOff), findsOneWidget);
      expect(find.text(NotificationSetupTexts.contactsDenied), findsOneWidget);
      expect(allow(), findsOneWidget);
      // The press lock runs on wall-clock time.
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 550)));
      await tester.tap(allow());
      await settle(tester);
      expect(bridge.requestContactPermissionCalls, 2);
      await _drain(tester);
    });

    testWidgets('blocked reply: button hidden, help text, App info',
        (tester) async {
      final bridge = bridgeWith()
        ..requestContactPermissionReply = ContactPermissionResult.blocked;
      await _pump(tester, bridge);
      await tester.tap(allow());
      await settle(tester);
      expect(allow(), findsNothing);
      expect(find.text(NotificationSetupTexts.contactsBlocked), findsOneWidget);
      expect(find.text(NotificationSetupTexts.contactsOff), findsOneWidget);
      expect(find.widgetWithText(TactileControl, 'Open App info'),
          findsOneWidget);
      await _drain(tester);
    });

    testWidgets('blocked state at start hides the button without a request',
        (tester) async {
      final bridge = bridgeWith(blocked: true);
      await _pump(tester, bridge);
      expect(allow(), findsNothing);
      expect(find.text(NotificationSetupTexts.contactsBlocked), findsOneWidget);
      expect(bridge.requestContactPermissionCalls, 0);
      await _drain(tester);
    });

    testWidgets('failed request names the failure and keeps the button',
        (tester) async {
      await _pump(tester, _ThrowingContactsBridge());
      await tester.tap(allow());
      await settle(tester);
      expect(find.text(NotificationSetupTexts.contactsRequestFailed),
          findsOneWidget);
      expect(find.text(NotificationSetupTexts.contactsOff), findsOneWidget);
      expect(allow(), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('failed state read shows "Contacts: off" and the button',
        (tester) async {
      final bridge = bridgeWith()..getContactPermissionStateReply = null;
      await _pump(tester, bridge);
      expect(find.text(NotificationSetupTexts.contactsOff), findsOneWidget);
      expect(allow(), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('the Contacts answer does not change the AI consent',
        (tester) async {
      final c = await _pump(tester, bridgeWith());
      await tester.tap(allow());
      await settle(tester);
      expect(c.read(messageConsentProvider).summaryConsent,
          AiSummaryConsent.unanswered);
      await _drain(tester);
    });

    testWidgets('state is read again on resume without a request',
        (tester) async {
      final bridge = bridgeWith();
      await _pump(tester, bridge);
      expect(allow(), findsOneWidget);
      bridge.getContactPermissionStateReply =
          const ContactPermissionState(granted: true, blocked: false);
      tester.binding
          .handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(allow(), findsNothing);
      expect(find.text(NotificationSetupTexts.contactsAllowed), findsOneWidget);
      expect(bridge.requestContactPermissionCalls, 0);
      await _drain(tester);
    });

    testWidgets('no overflow at 360 dp and 200% font', (tester) async {
      await _pump(tester, bridgeWith(),
          size: const Size(360, 740), textScale: 2.0);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(allow(), 200,
          scrollable: find.byType(Scrollable).first);
      expect(allow(), findsOneWidget);
      await _drain(tester);
    });
  });

  for (final mode in AppThemeMode.values) {
    testWidgets('no overflow at 360 dp and 200% font ($mode)', (tester) async {
      final bridge = FakeNativeBridge()
        ..accessStateReply =
            const NotificationAccessState(granted: false, connected: false);
      await _pump(tester, bridge,
          size: const Size(360, 740), textScale: 2.0, theme: mode);
      expect(tester.takeException(), isNull);
      await _drain(tester);
    });
  }
}
