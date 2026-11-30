import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/destination_option.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';

import '../support/fakes.dart';

const _target = IncomingMessage(
  id: 'm1',
  appPackage: 'pkg',
  appLabel: 'Chat',
  sender: 'Ann',
  arrivedAtMs: 0,
  unread: true,
  canReply: true,
);

const _down = VolumeKeyEvent(direction: VolumeKeyDirection.down);

class _Fixture {
  _Fixture(FakeAsync async) : bridge = FakeNativeBridge() {
    container = ProviderContainer(overrides: [
      ...fakeOverrides(bridge: bridge)..removeLast(),
      connectivityCheckProvider.overrideWithValue(
          () async => <ConnectivityResult>[ConnectivityResult.wifi]),
    ]);
    notifier = container.read(keyboardProvider.notifier);
    notifier.open(replyTarget: _target);
    notifier.onCommitTap(0);
    notifier.onLongPressAccepted();
    async.flushMicrotasks();
    notifier.onDestinationLongPress();
    async.flushMicrotasks();
  }

  final FakeNativeBridge bridge;
  late final ProviderContainer container;
  late final KeyboardNotifier notifier;

  KeyboardState get state => container.read(keyboardProvider);
}

void main() {
  test('opens with the preset Reply_Target and says who is replied to', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.notifier.replyTargetText, 'Replying to Ann');
      f.notifier.open();
      expect(f.notifier.replyTargetText, 'No message to reply to');
      f.container.dispose();
    });
  }); // Requirement 2.12

  test('reply handed returns to Compose with a cleared buffer', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.notifier.onDestinationDoubleTap();
      async.flushMicrotasks();
      expect(f.bridge.sendReplyCalls.single.id, 'm1');
      expect(f.bridge.sendReplyCalls.single.confirmationId, 1);
      expect(f.state.mode, KeyboardMode.compose);
      expect(f.state.buffer.isEmpty, isTrue);
      expect(f.state.page, 1);
      expect(f.state.formattedMessage, isNull);
      f.container.dispose();
    });
  }); // Requirement 10.3

  test('expired reply removes the Reply option and keeps the message', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.sendReplyReply = SendReplyResult.expired;
      f.notifier.onDestinationDoubleTap();
      async.flushMicrotasks();
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.state.sendAttemptRunning, isFalse);
      expect(f.state.formattedMessage, 'HELLO WORLD');
      expect(f.state.destinationOptions.map((o) => o.kind),
          isNot(contains(DestinationOptionKind.reply)));
      f.container.dispose();
    });
  }); // Requirement 10.6

  test('failed reply keeps the Reply option', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.sendReplyReply = SendReplyResult.failed;
      f.notifier.onDestinationDoubleTap();
      async.flushMicrotasks();
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.state.destinationOptions.first.kind,
          DestinationOptionKind.reply);
      f.container.dispose();
    });
  }); // Requirement 10.13

  test('share starts the Intent after the cue, then resume returns to Review',
      () {
    fakeAsync((async) {
      final f = _Fixture(async);
      for (var i = 0; i < 3; i++) {
        f.notifier.onVolumeKey(_down);
      }
      expect(f.state.currentOption?.kind, DestinationOptionKind.share);
      f.notifier.onDestinationDoubleTap();
      async.flushMicrotasks();
      expect(f.bridge.shareTextCalls, isEmpty);
      async.elapse(const Duration(milliseconds: 1000));
      expect(f.bridge.shareTextCalls.single.text, 'HELLO WORLD');
      expect(f.state.mode, KeyboardMode.destination);

      f.notifier.onAppPaused();
      f.notifier.onAppResumed();
      expect(f.state.mode, KeyboardMode.review);
      expect(f.state.formattedMessage, 'HELLO WORLD');
      f.container.dispose();
    });
  }); // Requirements 11.8, 11.13

  test('no_number returns to Destination_Mode with the message kept', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.launchSmsComposeReply = HandOffResult.noNumber;
      f.notifier.onVolumeKey(_down);
      expect(f.state.currentOption?.kind, DestinationOptionKind.messageSender);
      f.notifier.onDestinationDoubleTap();
      async.elapse(const Duration(milliseconds: 1000));
      expect(f.bridge.launchSmsComposeCalls.single.recipient.value, 'm1');
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.state.sendAttemptRunning, isFalse);
      expect(f.state.formattedMessage, 'HELLO WORLD');
      f.container.dispose();
    });
  }); // Requirement 11.15

  for (final result in [
    SendReplyResult.failed,
    SendReplyResult.duplicate,
    SendReplyResult.noReplyAction,
  ]) {
    test('reply result ${result.name} stays in Destination_Mode, text kept',
        () {
      fakeAsync((async) {
        final f = _Fixture(async);
        f.bridge.sendReplyReply = result;
        f.notifier.onDestinationDoubleTap();
        async.flushMicrotasks();
        expect(f.state.mode, KeyboardMode.destination);
        expect(f.state.sendAttemptRunning, isFalse);
        expect(f.state.formattedMessage, 'HELLO WORLD');
        f.container.dispose();
      });
    }); // Requirements 10.5, 10.13
  }

  test('each Send_Attempt uses a higher Confirmation_Id', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.sendReplyReply = SendReplyResult.failed;
      f.notifier.onDestinationDoubleTap();
      async.flushMicrotasks();
      f.notifier.onDestinationDoubleTap();
      async.flushMicrotasks();
      final ids = f.bridge.sendReplyCalls.map((c) => c.confirmationId).toList();
      expect(ids, [1, 2]);
      f.container.dispose();
    });
  }); // Requirements 10.9, 11.9

  for (final result in [HandOffResult.noApp, HandOffResult.failed]) {
    test('share result ${result.name} returns to Destination_Mode', () {
      fakeAsync((async) {
        final f = _Fixture(async);
        f.bridge.shareTextReply = result;
        for (var i = 0; i < 3; i++) {
          f.notifier.onVolumeKey(_down);
        }
        f.notifier.onDestinationDoubleTap();
        async.elapse(const Duration(milliseconds: 1000));
        expect(f.bridge.shareTextCalls, hasLength(1));
        expect(f.state.mode, KeyboardMode.destination);
        expect(f.state.sendAttemptRunning, isFalse);
        expect(f.state.formattedMessage, 'HELLO WORLD');
        f.container.dispose();
      });
    }); // Requirement 11.9
  }

  test('hand-off cue is played before the Intent starts', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      for (var i = 0; i < 3; i++) {
        f.notifier.onVolumeKey(_down);
      }
      f.bridge.calls.clear();
      f.notifier.onDestinationDoubleTap();
      async.elapse(const Duration(milliseconds: 1000));
      final cue = f.bridge.calls.indexWhere((c) => c.startsWith('raw['));
      final share = f.bridge.calls.indexWhere((c) => c.startsWith('shareText'));
      expect(cue, greaterThanOrEqualTo(0), reason: '${f.bridge.calls}');
      expect(share, greaterThan(cue), reason: '${f.bridge.calls}');
      f.container.dispose();
    });
  }); // Requirement 11.8

  test('swipe left returns to Review with the message kept', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.notifier.onDestinationSwipeLeft();
      expect(f.state.mode, KeyboardMode.review);
      expect(f.state.formattedMessage, 'HELLO WORLD');
      expect(f.bridge.sendReplyCalls, isEmpty);
      f.container.dispose();
    });
  }); // Requirement 9.13
}
