// Validates: Requirements 2.1, 2.4, 2.10, 2.11
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/message_disclosures.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/providers/message_consent_provider.dart';
import 'package:pulsenav/screens/calibration_screen.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/screens/message_reader_screen.dart';
import 'package:pulsenav/ui/screens/notification_setup_screen.dart';
import 'package:pulsenav/ui/widgets/accessible_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fakes.dart';

class _PushCounter extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

IncomingMessage _msg(String id, {bool unread = true}) => IncomingMessage(
      id: id,
      appPackage: 'pkg',
      appLabel: 'Chat',
      sender: 'Ann',
      arrivedAtMs: 0,
      unread: unread,
      canReply: true,
    );

Future<_PushCounter> _pump(
  WidgetTester tester,
  FakeNativeBridge bridge, {
  Map<String, Object> prefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final store = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(360, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final observer = _PushCounter();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...fakeOverrides(bridge: bridge),
      messageConsentPrefsProvider.overrideWithValue(Future.value(store)),
      keyboardClockProvider.overrideWithValue(() => DateTime(2024)),
    ],
    child: MaterialApp(
      theme: AppTheme.build(AppThemeMode.light),
      navigatorObservers: [observer],
      home: const CalibrationScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return observer;
}

AccessibleControl _openButton(WidgetTester tester) =>
    tester.widget<AccessibleControl>(
        find.widgetWithText(AccessibleControl, 'Open message reader'));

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

const _consentOn = {
  MessageConsentNotifier.consentKey: 'on',
};

void main() {
  testWidgets('Messages card sits directly below the Tactile keyboard card',
      (tester) async {
    await _pump(tester, FakeNativeBridge());
    final kb = tester.getTopLeft(find.text('Tactile keyboard')).dy;
    final messages = tester.getTopLeft(find.text('Messages')).dy;
    expect(kb, lessThan(messages));
    expect(find.text('Open message reader'), findsOneWidget);
    expect(tester.getSize(find.widgetWithText(AccessibleControl, 'Open message reader')).height,
        greaterThanOrEqualTo(56));
    await _drain(tester);
  });

  testWidgets('chip and unread count follow the bridge and refresh on resume',
      (tester) async {
    final bridge = FakeNativeBridge()
      ..accessStateReply =
          const NotificationAccessState(granted: false, connected: false);
    await _pump(tester, bridge);
    expect(find.text('Access off'), findsOneWidget);
    expect(find.text('Unread: 0'), findsOneWidget);

    bridge
      ..accessStateReply =
          const NotificationAccessState(granted: true, connected: true)
      ..listMessagesReply = [_msg('a'), _msg('b'), _msg('c', unread: false)];
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Access on'), findsOneWidget);
    expect(find.text('Unread: 2'), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('access off routes to the setup screen', (tester) async {
    final bridge = FakeNativeBridge()
      ..accessStateReply =
          const NotificationAccessState(granted: false, connected: false);
    await _pump(tester, bridge, prefs: _consentOn);
    _openButton(tester).onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(NotificationSetupScreen), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('access on with consent unanswered routes to the setup screen',
      (tester) async {
    await _pump(tester, FakeNativeBridge());
    _openButton(tester).onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(NotificationSetupScreen), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('access on with an answer routes to the reader', (tester) async {
    // The stored answer is only valid under the current disclosure version.
    final prefs = <String, Object>{
      ..._consentOn,
      MessageConsentNotifier.versionKey: _currentVersion,
    };
    await _pump(tester, FakeNativeBridge(), prefs: prefs);
    _openButton(tester).onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(MessageReaderScreen), findsOneWidget);
    expect(find.byType(NotificationSetupScreen), findsNothing);
    await _drain(tester);
  });

  testWidgets('two presses within 500 ms push one route', (tester) async {
    final observer = await _pump(tester, FakeNativeBridge());
    final before = observer.pushes;
    final button = _openButton(tester);
    button.onPressed!();
    button.onPressed!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(observer.pushes - before, 1);
    await _drain(tester);
  });
}

String get _currentVersion => ProminentDisclosure.version;

