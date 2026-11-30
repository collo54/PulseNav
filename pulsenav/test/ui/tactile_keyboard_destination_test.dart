import 'dart:ui' show Tristate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/destination_option.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/screens/tactile_keyboard_screen.dart';
import 'package:pulsenav/ui/widgets/tactile_keyboard_surface.dart';

import '../support/fakes.dart';

/// Widget tests for Destination_Mode on the Tactile_Keyboard_Screen
/// (incoming-message-reader 9.1, 9.2, 9.9, 9.12, 9.13, 9.16, 9.18, 9.21).
const _ann = IncomingMessage(
  id: 'm1',
  appPackage: 'pkg',
  appLabel: 'Chat',
  sender: 'Ann',
  arrivedAtMs: 0,
  unread: true,
  canReply: true,
);

const _down = VolumeKeyEvent(direction: VolumeKeyDirection.down);
const _up = VolumeKeyEvent(direction: VolumeKeyDirection.up);

Future<ProviderContainer> _pumpReview(
  WidgetTester tester,
  FakeNativeBridge bridge, {
  IncomingMessage? replyTarget = _ann,
}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: fakeOverrides(bridge: bridge),
    child: MaterialApp(
      theme: AppTheme.build(AppThemeMode.light),
      home: TactileKeyboardScreen(replyTarget: replyTarget),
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
  expect(c.read(keyboardProvider).mode, KeyboardMode.review);
  return c;
}

Offset _center(WidgetTester tester) =>
    tester.getCenter(find.byType(TactileKeyboardSurface));

Future<void> _longPress(WidgetTester tester) async {
  final g = await tester.startGesture(_center(tester));
  await tester.pump(const Duration(milliseconds: 850));
  await g.up();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _doubleTap(WidgetTester tester) async {
  await tester.tapAt(_center(tester));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(_center(tester));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _swipeLeft(WidgetTester tester) async {
  final g = await tester.startGesture(_center(tester));
  await tester.pump(const Duration(milliseconds: 50));
  await g.moveBy(const Offset(-100, 0));
  await g.up();
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _drain(WidgetTester tester) =>
    tester.pump(const Duration(seconds: 10));

void main() {
  testWidgets('Review shows its instruction text', (tester) async {
    await _pumpReview(tester, FakeNativeBridge());
    expect(find.text(TactileKeyboardTexts.reviewInstruction), findsOneWidget);
    expect(find.text('Double tap to show. Hold to send. Swipe left to edit.'),
        findsOneWidget);
    await _drain(tester);
  });

  testWidgets('long press in Review opens Destination_Mode with its panel',
      (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pumpReview(tester, bridge);
    await _longPress(tester);
    final s = c.read(keyboardProvider);
    expect(s.mode, KeyboardMode.destination);
    expect(find.text(TactileKeyboardTexts.destinationInstruction),
        findsOneWidget);
    expect(find.text('Reply to Ann'), findsOneWidget);
    expect(find.text('Message Ann'), findsOneWidget);
    expect(find.text('Choose contact'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text(TactileKeyboardTexts.reviewInstruction), findsNothing);
    expect(bridge.sendReplyCalls, isEmpty);
    await _drain(tester);
  });

  testWidgets('double tap selects the current option', (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pumpReview(tester, bridge);
    await _longPress(tester);
    await _doubleTap(tester);
    expect(bridge.sendReplyCalls.single.id, 'm1');
    expect(bridge.sendReplyCalls.single.confirmationId, 1);
    expect(c.read(keyboardProvider).mode, KeyboardMode.compose);
    await _drain(tester);
  });

  testWidgets('swipe left returns to Review', (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pumpReview(tester, bridge);
    await _longPress(tester);
    await _swipeLeft(tester);
    expect(c.read(keyboardProvider).mode, KeyboardMode.review);
    expect(find.text(TactileKeyboardTexts.reviewInstruction), findsOneWidget);
    expect(bridge.sendReplyCalls, isEmpty);
    await _drain(tester);
  });

  testWidgets('options with a Reply_Target offer Reply, Message, Contact, Share',
      (tester) async {
    final c = await _pumpReview(tester, FakeNativeBridge());
    await _longPress(tester);
    expect(c.read(keyboardProvider).destinationOptions.map((o) => o.kind), [
      DestinationOptionKind.reply,
      DestinationOptionKind.messageSender,
      DestinationOptionKind.contact,
      DestinationOptionKind.share,
    ]);
    await _drain(tester);
  });

  testWidgets('without a target or replyable message only Contact and Share',
      (tester) async {
    final c = await _pumpReview(tester, FakeNativeBridge(), replyTarget: null);
    await _longPress(tester);
    expect(c.read(keyboardProvider).mode, KeyboardMode.destination);
    expect(c.read(keyboardProvider).destinationOptions.map((o) => o.kind), [
      DestinationOptionKind.contact,
      DestinationOptionKind.share,
    ]);
    expect(find.text('Reply to Ann'), findsNothing);
    await _drain(tester);
  });

  testWidgets('without a target the newest replyable message is used',
      (tester) async {
    final bridge = FakeNativeBridge()..listMessagesReply = [_ann];
    final c = await _pumpReview(tester, bridge, replyTarget: null);
    await _longPress(tester);
    expect(c.read(keyboardProvider).destinationOptions.first.kind,
        DestinationOptionKind.reply);
    expect(find.text('Reply to Ann'), findsOneWidget);
    await _drain(tester);
  });

  testWidgets('volume keys step options and never wrap', (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pumpReview(tester, bridge);
    await _longPress(tester);
    expect(c.read(keyboardProvider).currentOptionIndex, 0);

    bridge.volumeController.add(_up);
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(keyboardProvider).currentOptionIndex, 0);

    bridge.volumeController.add(_down);
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(keyboardProvider).currentOptionIndex, 1);

    for (var i = 0; i < 5; i++) {
      bridge.volumeController.add(_down);
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(c.read(keyboardProvider).currentOptionIndex, 3);
    expect(c.read(keyboardProvider).currentOption?.kind,
        DestinationOptionKind.share);
    await _drain(tester);
  });

  testWidgets('semantics labels name each option and mark the current one',
      (tester) async {
    final handle = tester.ensureSemantics();
    final c = await _pumpReview(tester, FakeNativeBridge());
    await _longPress(tester);
    for (final label in [
      'Reply to Ann',
      'Message Ann',
      'Choose contact',
      'Share',
    ]) {
      expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
    }
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Reply to Ann'))
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(
      tester
          .getSemantics(find.bySemanticsLabel('Share'))
          .flagsCollection
          .isSelected,
      isNot(Tristate.isTrue),
    );
    expect(c.read(keyboardProvider).mode, KeyboardMode.destination);
    await _drain(tester);
    handle.dispose();
  });

  testWidgets('two-finger tap and volume keys are ignored in Review',
      (tester) async {
    final bridge = FakeNativeBridge();
    final c = await _pumpReview(tester, bridge);
    final before = c.read(keyboardProvider);

    final centre = _center(tester);
    final a = await tester.startGesture(centre - const Offset(40, 0), pointer: 1);
    await tester.pump(const Duration(milliseconds: 50));
    final b = await tester.startGesture(centre + const Offset(40, 0), pointer: 2);
    await tester.pump(const Duration(milliseconds: 50));
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 500));

    bridge.volumeController.add(_down);
    await tester.pump(const Duration(milliseconds: 50));
    bridge.volumeController.add(_up);
    await tester.pump(const Duration(milliseconds: 50));

    final after = c.read(keyboardProvider);
    expect(after.mode, KeyboardMode.review);
    expect(after.buffer, before.buffer);
    expect(after.page, before.page);
    expect(after.formattedMessage, before.formattedMessage);
    expect(bridge.sendReplyCalls, isEmpty);
    await _drain(tester);
  });
}
