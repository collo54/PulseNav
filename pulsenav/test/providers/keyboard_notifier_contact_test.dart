import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/contact_entry.dart';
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
const _up = VolumeKeyEvent(direction: VolumeKeyDirection.up);

ContactEntry _e(String n) =>
    ContactEntry(token: 't$n', displayName: n, label: n);

ContactPage _page(int total, int pages, List<String> names) => ContactPage(
      status: ContactPageStatus.ok,
      total: total,
      pageCount: pages,
      entries: [for (final n in names) _e(n)],
    );

class _Fixture {
  _Fixture(FakeAsync async) : bridge = FakeNativeBridge() {
    bridge.listContactPageReply = {
      1: _page(6, 2, ['A', 'B', 'C', 'D']),
      2: _page(6, 2, ['E', 'F']),
    };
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
    notifier.onVolumeKey(_down); // message sender
    notifier.onVolumeKey(_down); // contact
  }

  final FakeNativeBridge bridge;
  late final ProviderContainer container;
  late final KeyboardNotifier notifier;

  KeyboardState get state => container.read(keyboardProvider);

  void selectContact(FakeAsync async) {
    notifier.onDestinationDoubleTap();
    async.flushMicrotasks();
  }
}

void main() {
  test('granted: double tap on Contact opens page 1 and plays its Morse later',
      () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.calls.clear();
      f.selectContact(async);
      expect(f.state.mode, KeyboardMode.contactPage);
      expect(f.state.contactPage, 1);
      expect(f.state.contactEntries.length, 4);
      expect(f.state.contactPageCount, 2);
      expect(f.bridge.pickContactCalls, 0);
      expect(f.bridge.calls.where((c) => c.startsWith('pulseMorse')), isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(
          f.bridge.calls.where((c) => c.startsWith('pulseMorse(1,')), hasLength(1));
      f.container.dispose();
    });
  });

  test('volume keys page, stop at the ends, and swipe left leaves', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.selectContact(async);
      f.notifier.onVolumeKey(_up); // already on page 1
      expect(f.state.contactPage, 1);
      f.notifier.onVolumeKey(_down);
      async.flushMicrotasks();
      expect(f.state.contactPage, 2);
      expect(f.state.contactEntries.map((e) => e.displayName), ['E', 'F']);
      f.notifier.onVolumeKey(_down); // last page: limit
      expect(f.state.contactPage, 2);
      f.notifier.onContactSwipeLeft();
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.state.contactEntries, isEmpty);
      async.flushMicrotasks();
      expect(f.bridge.clearContactListCalls, 1);
      f.container.dispose();
    });
  });

  test('double tap on an entry sends with the contactEntry token and a fresh id',
      () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.selectContact(async);
      final before = f.state.confirmationId;
      f.notifier.onContactDoubleTap(1);
      async.elapse(const Duration(seconds: 2));
      final call = f.bridge.launchSmsComposeCalls.single;
      expect(call.recipient.kind, SmsRecipientKind.contactEntry);
      expect(call.recipient.value, 'tB');
      expect(call.confirmationId, before + 1);
      f.container.dispose();
    });
  });

  test('not granted: the picker token goes to launchSmsCompose', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.getContactPermissionStateReply =
          const ContactPermissionState(granted: false, blocked: false);
      f.bridge.pickContactReply = const PickContactResult.picked('tok', 'Bob');
      f.selectContact(async);
      async.elapse(const Duration(seconds: 2));
      expect(f.bridge.listContactPageCalls, isEmpty);
      expect(f.bridge.pickContactCalls, 1);
      final call = f.bridge.launchSmsComposeCalls.single;
      expect(call.recipient.kind, SmsRecipientKind.contactToken);
      expect(call.recipient.value, 'tok');
      expect(f.state.mode, KeyboardMode.destination);
      f.container.dispose();
    });
  });

  test('failed and empty lists stay in Destination_Mode with a notice', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.bridge.listContactPageReply = {};
      f.selectContact(async);
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.state.contactNotice, 'Contacts could not be read');
      expect(f.state.sendAttemptRunning, isFalse);

      f.bridge.listContactPageReply = {1: _page(0, 0, [])};
      f.selectContact(async);
      expect(f.state.contactNotice, 'No contacts with phone numbers');
      f.container.dispose();
    });
  });

  test('revocation on resume returns to Destination_Mode and clears the list',
      () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.selectContact(async);
      f.bridge.getContactPermissionStateReply =
          const ContactPermissionState(granted: false, blocked: false);
      f.notifier.onAppResumed();
      async.flushMicrotasks();
      expect(f.state.mode, KeyboardMode.destination);
      expect(f.state.contactEntries, isEmpty);
      expect(f.bridge.clearContactListCalls, 1);
      f.container.dispose();
    });
  });

  test('closing the screen clears the contact list', () {
    fakeAsync((async) {
      final f = _Fixture(async);
      f.selectContact(async);
      f.notifier.close();
      async.flushMicrotasks();
      expect(f.bridge.clearContactListCalls, 1);
      f.container.dispose();
    });
  });
}
