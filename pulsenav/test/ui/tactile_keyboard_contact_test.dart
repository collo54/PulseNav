// Validates: Requirements 12.7, 12.8, 12.13, 12.15, 12.16, 12.18, 12.20,
// 12.21, 12.23, 17.13
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/contact_entry.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/screens/tactile_keyboard_screen.dart';
import 'package:pulsenav/ui/widgets/tactile_keyboard_surface.dart';

import '../support/fakes.dart';

/// Widget tests for Contact_Page_Mode on the Tactile_Keyboard_Screen.
const _down = VolumeKeyEvent(direction: VolumeKeyDirection.down);

ContactEntry _e(String name, String label) =>
    ContactEntry(token: 't$name', displayName: name, label: label);

ContactPage _page(List<ContactEntry> entries) => ContactPage(
      status: ContactPageStatus.ok,
      total: 6,
      pageCount: 2,
      entries: entries,
    );

FakeNativeBridge _bridge() => FakeNativeBridge()
  ..listContactPageReply = {
    1: _page([
      _e('Anna Maria Longname-Fitzgerald', 'ANNA MARIA LONGNAME'),
      _e('Ben', 'BEN'),
      _e('', '4915112345678'),
      _e('Dan', 'DAN'),
    ]),
    2: _page([_e('Eve', 'EVE'), _e('Finn', 'FINN')]),
  };

/// Opens the screen, writes one letter, goes through Review and
/// Destination_Mode and double-taps the Contact option.
Future<ProviderContainer> _pumpContacts(
  WidgetTester tester,
  FakeNativeBridge bridge, {
  double textScale = 1.0,
  bool enter = true,
}) async {
  tester.view.physicalSize = const Size(360, 740);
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
      // No Reply_Target: the options are Contact, Share.
      home: const TactileKeyboardScreen(replyTarget: null),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  final n = c.read(keyboardProvider.notifier);
  n.onCommitTap(0);
  n.onLongPressAccepted();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  n.onDestinationLongPress();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  expect(c.read(keyboardProvider).mode, KeyboardMode.destination);
  if (enter) {
    await _doubleTapAt(tester, _surfaceCenter(tester));
    await tester.pump(const Duration(milliseconds: 100));
  }
  return c;
}

Offset _surfaceCenter(WidgetTester tester) =>
    tester.getCenter(find.byType(TactileKeyboardSurface));

Future<void> _doubleTapAt(WidgetTester tester, Offset at) async {
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _drain(WidgetTester tester) =>
    tester.pump(const Duration(seconds: 10));

String? _announced(ProviderContainer c) =>
    c.read(keyboardAnnouncementProvider)?.text;

void main() {
  testWidgets('shows names, page text, instructions and the mode text',
      (tester) async {
    final bridge = _bridge();
    final c = await _pumpContacts(tester, bridge);
    expect(c.read(keyboardProvider).mode, KeyboardMode.contactPage);
    expect(find.text('Contacts'), findsWidgets);
    expect(find.text('Page 1 of 2'), findsOneWidget);
    expect(find.text(TactileKeyboardTexts.contactInstruction), findsOneWidget);
    expect(find.text(TactileKeyboardTexts.contactHandOffNote), findsOneWidget);
    expect(find.text('Ben'), findsOneWidget);
    expect(find.text('Dan'), findsOneWidget);
    // An empty name shows the label digits, never another number.
    expect(find.text('4915112345678'), findsOneWidget);
    expect(_announced(c), 'Contacts, page 1 of 2');
    expect(bridge.pickContactCalls, 0);
    await _drain(tester);
  });

  testWidgets('quadrants carry "<name>, contact <n> of <total>" and "Empty"',
      (tester) async {
    final handle = tester.ensureSemantics();
    final bridge = _bridge();
    final c = await _pumpContacts(tester, bridge);
    expect(
        find.bySemanticsLabel('Anna Maria Longname-Fitzgerald, contact 1 of 6'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Ben, contact 2 of 6'), findsOneWidget);
    expect(find.bySemanticsLabel('4915112345678, contact 3 of 6'),
        findsOneWidget);
    expect(find.bySemanticsLabel('Dan, contact 4 of 6'), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Ben, contact 2 of 6')),
      isSemantics(
        isButton: true,
        hasTapAction: true,
        customActions: const [CustomSemanticsAction(label: 'Hear name')],
      ),
    );

    // Page 2: positions continue and the unused quadrants are "Empty".
    bridge.volumeController.add(_down);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(keyboardProvider).contactPage, 2);
    expect(_announced(c), 'Page 2 of 2');
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Eve, contact 5 of 6'), findsOneWidget);
    expect(find.bySemanticsLabel('Finn, contact 6 of 6'), findsOneWidget);
    expect(find.bySemanticsLabel('Empty'), findsNWidgets(2));
    handle.dispose();
    await _drain(tester);
  });

  testWidgets('semantics activate on a quadrant sends to that contact',
      (tester) async {
    final handle = tester.ensureSemantics();
    final bridge = _bridge();
    await _pumpContacts(tester, bridge);
    tester.semantics.tap(find.semantics.byLabel('Dan, contact 4 of 6'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    final call = bridge.launchSmsComposeCalls.single;
    expect(call.recipient.kind, SmsRecipientKind.contactEntry);
    expect(call.recipient.value, 'tDan');
    handle.dispose();
    await _drain(tester);
  });

  testWidgets('single tap plays the label, double tap sends to that entry',
      (tester) async {
    final bridge = _bridge();
    await _pumpContacts(tester, bridge);
    await tester.pump(const Duration(seconds: 2)); // page Morse done
    bridge.calls.clear();

    await tester.tapAt(tester.getCenter(find.text('Ben')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(bridge.calls.where((c) => c.contains('BEN')), isNotEmpty);
    await tester.pump(const Duration(seconds: 3));

    await _doubleTapAt(tester, tester.getCenter(find.text('Ben')));
    await tester.pump(const Duration(seconds: 2));
    final call = bridge.launchSmsComposeCalls.single;
    expect(call.recipient.kind, SmsRecipientKind.contactEntry);
    expect(call.recipient.value, 'tBen');
    await _drain(tester);
  });

  testWidgets('swipe left returns to Destination and announces the end',
      (tester) async {
    final bridge = _bridge();
    final c = await _pumpContacts(tester, bridge);
    final g = await tester.startGesture(_surfaceCenter(tester));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(-120, 0));
    await g.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.read(keyboardProvider).mode, KeyboardMode.destination);
    expect(c.read(keyboardProvider).contactEntries, isEmpty);
    expect(find.text(TactileKeyboardTexts.contactInstruction), findsNothing);
    expect(find.text(TactileKeyboardTexts.destinationInstruction),
        findsOneWidget);
    expect(_announced(c), TactileKeyboardTexts.contactsClosed);
    expect(bridge.clearContactListCalls, 1);
    await _drain(tester);
  });

  testWidgets('"Contacts could not be read" keeps Destination_Mode',
      (tester) async {
    final bridge = _bridge()..listContactPageReply = {};
    final c = await _pumpContacts(tester, bridge);
    expect(c.read(keyboardProvider).mode, KeyboardMode.destination);
    expect(find.text('Contacts could not be read'), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('"No contacts with phone numbers" keeps Destination_Mode',
      (tester) async {
    final bridge = _bridge()
      ..listContactPageReply = {
        1: const ContactPage(
            status: ContactPageStatus.ok, total: 0, pageCount: 0, entries: []),
      };
    final c = await _pumpContacts(tester, bridge);
    expect(c.read(keyboardProvider).mode, KeyboardMode.destination);
    expect(find.text('No contacts with phone numbers'), findsOneWidget);
    await _drain(tester);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('no overflow at 360 dp and ${(scale * 100).round()}% font',
        (tester) async {
      final bridge = _bridge();
      await _pumpContacts(tester, bridge, textScale: scale);
      expect(tester.takeException(), isNull);
      final surface = tester.getRect(find.byType(TactileKeyboardSurface));
      for (final name in ['Ben', 'Dan', '4915112345678']) {
        final r = tester.getRect(find.text(name));
        expect(surface.contains(r.center), isTrue, reason: name);
      }
      // Quadrant order: top-left, top-right, bottom-left, bottom-right.
      final ben = tester.getCenter(find.text('Ben'));
      final digits = tester.getCenter(find.text('4915112345678'));
      final dan = tester.getCenter(find.text('Dan'));
      expect(ben.dy, lessThan(digits.dy));
      expect(digits.dx, lessThan(dan.dx));
      expect(ben.dx, greaterThan(digits.dx));
      await _drain(tester);
    });
  }
}
