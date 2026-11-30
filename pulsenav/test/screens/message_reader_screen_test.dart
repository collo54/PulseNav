// Validates: Requirements 6.4, 6.5, 6.9, 6.13, 17.1
import 'dart:ui' show Tristate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/message_consent_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:pulsenav/ui/screens/message_reader_screen.dart';
import 'package:pulsenav/ui/screens/tactile_keyboard_screen.dart';

import '../support/fakes.dart';

IncomingMessage _msg(String id, String sender, {bool unread = true}) =>
    IncomingMessage(
      id: id,
      appPackage: 'pkg',
      appLabel: 'Chat',
      sender: sender,
      arrivedAtMs: DateTime.now().millisecondsSinceEpoch,
      unread: unread,
      canReply: true,
    );

FakeNativeBridge _bridge() => FakeNativeBridge()
  ..listMessagesReply = [_msg('m1', 'Ann'), _msg('m2', 'Bob', unread: false)]
  ..getMessageTextReply = {'m1': 'see you at 5', 'm2': 'second text'};

Future<void> _pump(
  WidgetTester tester,
  FakeNativeBridge bridge, {
  Size size = const Size(360, 1200),
  double textScale = 1.0,
  AppThemeMode theme = AppThemeMode.light,
}) async {
  SharedPreferences.setMockInitialValues({});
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
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const MessageReaderScreen()),
          ),
          child: const Text('go'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('go'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Lets the summary start timer, Morse playback and cues finish, then pops
/// back to the first route so the reader closes while its provider is alive.
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 30));
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((r) => r.isFirst);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('renders rows, unread count and the selected message',
      (tester) async {
    final handle = tester.ensureSemantics();
    final bridge = _bridge();
    await _pump(tester, bridge);

    expect(find.text('Unread: 1'), findsOneWidget);
    expect(find.text('Ann'), findsOneWidget);
    expect(find.text('Bob'), findsOneWidget);
    expect(find.text('see you at 5'), findsOneWidget);
    expect(find.text('Selected'), findsOneWidget);
    expect(bridge.calls, contains('setVolumeKeysActive(true)'));
    expect(bridge.calls, contains('setKeepScreenOn(true)'));
    expect(bridge.rawWaveforms, isNotEmpty); // readyPattern on open

    final row = tester.getSemantics(find.bySemanticsLabel(
        RegExp(r'^Ann, Chat, (\d\d:\d\d|\d\d \w{3} \d\d:\d\d), unread$')));
    expect(row.flagsCollection.isSelected, Tristate.isTrue);
    expect(
        find.bySemanticsLabel(RegExp(r'^Bob, Chat, .*, read$')), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Back')).flagsCollection.isButton,
        isTrue);

    handle.dispose();
    await _drain(tester);
  });

  testWidgets('empty store shows "No messages yet"', (tester) async {
    await _pump(tester, FakeNativeBridge());
    expect(find.text('No messages yet'), findsWidgets);
    expect(find.text('Unread: 0'), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('volume key moves the selection and the debounce starts the summary',
      (tester) async {
    final bridge = _bridge();
    await _pump(tester, bridge);

    bridge.volumeController
        .add(const VolumeKeyEvent(direction: VolumeKeyDirection.down));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('second text'), findsOneWidget);

    // Before the Quick_Scroll_Debounce (350 to 450 ms) nothing is requested.
    await tester.pump(const Duration(milliseconds: 200));
    expect(bridge.summarizeMessageCalls, isEmpty);

    await tester.pump(const Duration(milliseconds: 300));
    expect(bridge.summarizeMessageCalls, ['m2']);

    // A second key press at the end of the list does not move the selection.
    await tester.pump(const Duration(seconds: 10));
    bridge.volumeController
        .add(const VolumeKeyEvent(direction: VolumeKeyDirection.down));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('second text'), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('double tap opens the keyboard with the Reply_Target',
      (tester) async {
    final bridge = _bridge();
    await _pump(tester, bridge);

    final area = find.text('see you at 5');
    await tester.tap(area);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(area);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final keyboard =
        tester.widget<TactileKeyboardScreen>(find.byType(TactileKeyboardScreen));
    expect(keyboard.replyTarget?.id, 'm1');
    await _drain(tester);
  });

  testWidgets('"Clear messages" clears the store and the list', (tester) async {
    final bridge = _bridge();
    await _pump(tester, bridge);

    await tester.tap(find.text('Clear messages'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(bridge.clearMessagesCalls, 1);
    expect(find.text('Ann'), findsNothing);
    expect(find.text('No messages yet'), findsWidgets);
    await _drain(tester);
  });

  testWidgets('arrival is announced in a live region without the body',
      (tester) async {
    final handle = tester.ensureSemantics();
    final bridge = _bridge();
    await _pump(tester, bridge);

    bridge.listMessagesReply = [
      _msg('m3', 'Cy'),
      ...bridge.listMessagesReply,
    ];
    bridge.messageEventController
        .add(const MessagePosted(
            id: 'm3', appPackage: 'pkg', canReply: true, arrivedAtMs: 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 700));

    final node =
        tester.getSemantics(find.bySemanticsLabel('New message from Cy'));
    expect(node.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
    await _drain(tester);
  });

  testWidgets('Reply and Clear messages fill the bottom as two large halves',
      (tester) async {
    final bridge = _bridge();
    await _pump(tester, bridge, size: const Size(360, 740));
    Rect box(String label) => tester.getRect(find.ancestor(
        of: find.text(label), matching: find.byType(InkWell)).first);
    final reply = box('Reply');
    final clear = box('Clear messages');
    for (final r in [reply, clear]) {
      expect(r.height, greaterThanOrEqualTo(120));
      expect(r.width, greaterThan(150));
      expect(r.bottom, greaterThan(740 - 40)); // anchored at the bottom
    }
    expect(reply.right, lessThanOrEqualTo(clear.left));
    expect(reply.top, clear.top);

    await tester.tap(find.text('Clear messages'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(bridge.clearMessagesCalls, 1);
    await _drain(tester);
  });

  for (final mode in AppThemeMode.values) {
    for (final size in const [Size(360, 740), Size(740, 360)]) {
      testWidgets('no overflow at 200% font, $size ($mode)', (tester) async {
        await _pump(tester, _bridge(),
            size: size, textScale: 2.0, theme: mode);
        expect(tester.takeException(), isNull);
        expect(find.text('Clear messages'), findsOneWidget);
        await _drain(tester);
      });
    }
  }
}

