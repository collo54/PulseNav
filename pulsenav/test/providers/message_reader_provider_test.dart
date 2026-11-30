import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/app_constants.dart';
import 'package:pulsenav/core/reader_volume_action.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/providers/message_reader_provider.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';
import 'package:pulsenav/ui/keyboard_haptic_signatures.dart';
import 'package:pulsenav/ui/message_haptic_signatures.dart';

import '../support/fakes.dart';

/// Virtual-time scheduler: timers fire only when [advance] passes their due.
class _FakeClock {
  Duration now = Duration.zero;
  final List<_FakeTimer> _timers = [];
  final DateTime _epoch = DateTime(2024);

  DateTime time() => _epoch.add(now);

  Timer create(Duration d, void Function() cb) {
    final t = _FakeTimer(now + d, cb);
    _timers.add(t);
    return t;
  }

  int get activeTimers => _timers.where((t) => t.active).length;

  Future<void> advance(Duration d) async {
    final target = now + d;
    while (true) {
      final due = _timers.where((t) => t.active && t.due <= target).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      now = t.due;
      t.fire();
      await pump();
    }
    now = target;
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.due, this._cb);
  final Duration due;
  final void Function() _cb;
  bool _active = true;

  @override
  bool get isActive => _active;
  bool get active => _active;

  void fire() {
    _active = false;
    _cb();
  }

  @override
  void cancel() => _active = false;

  @override
  int get tick => 0;
}

Future<void> pump() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

IncomingMessage msg(String id, {bool unread = true, int at = 0}) =>
    IncomingMessage(
      id: id,
      appPackage: 'pkg',
      appLabel: 'App',
      sender: 'Ann',
      arrivedAtMs: at,
      unread: unread,
      canReply: true,
    );

const _down = VolumeKeyEvent(direction: VolumeKeyDirection.down);
const _up = VolumeKeyEvent(direction: VolumeKeyDirection.up);

void main() {
  late FakeNativeBridge bridge;
  late _FakeClock clock;
  late ProviderContainer container;

  void setUpReader({bool offline = false}) {
    bridge = FakeNativeBridge();
    clock = _FakeClock();
    container = ProviderContainer(overrides: [
      ...fakeOverrides(bridge: bridge)
        ..removeLast(), // default connectivity check, replaced below
      connectivityCheckProvider.overrideWithValue(() async =>
          <ConnectivityResult>[
            offline ? ConnectivityResult.none : ConnectivityResult.wifi
          ]),
      keyboardClockProvider.overrideWithValue(clock.time),
      keyboardTimerFactoryProvider.overrideWithValue(clock.create),
    ]);
    addTearDown(container.dispose);
    // Keep the notifier built for the whole test.
    container.listen(messageReaderProvider, (_, _) {});
  }

  MessageReaderNotifier notifier() =>
      container.read(messageReaderProvider.notifier);
  MessageReaderState state() => container.read(messageReaderProvider);

  /// Messages newest first: m1 (unread, newest), m2, m3.
  void threeMessages() {
    bridge.listMessagesReply = [msg('m1'), msg('m2'), msg('m3')];
    bridge.getMessageTextReply = {
      'm1': 'see you at 5',
      'm2': 'second',
      'm3': 'third',
    };
  }

  Future<void> openAndStartSummary() async {
    notifier().open();
    await pump();
    await clock.advance(const Duration(seconds: 10));
  }

  group('open and arrival', () {
    test('open activates volume keys, selects newest unread, plays ready cue',
        () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();

      expect(bridge.calls, contains('setVolumeKeysActive(true)'));
      expect(bridge.calls, contains('setKeepScreenOn(true)'));
      expect(bridge.rawWaveforms, isNotEmpty); // readyPattern
      expect(state().selected?.id, 'm1');
      expect(state().selectedText, 'see you at 5');
    });

    test('summary starts only after the ready cue delay, not on arrival',
        () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();
      expect(bridge.summarizeMessageCalls, isEmpty);

      await clock.advance(const Duration(seconds: 10));
      expect(bridge.summarizeMessageCalls, ['m1']);
    });

    test('a posted event refreshes the list without a summary request',
        () async {
      setUpReader();
      bridge.listMessagesReply = [];
      notifier().open();
      await pump();

      bridge.listMessagesReply = [msg('m9')];
      bridge.messageEventController.add(const MessagePosted(
          id: 'm9', appPackage: 'pkg', arrivedAtMs: 1, canReply: true));
      await pump();
      await clock.advance(const Duration(seconds: 10));

      expect(state().messages.map((m) => m.id), ['m9']);
      expect(bridge.summarizeMessageCalls, isEmpty);
    });

    test('close releases volume keys and screen-on', () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();
      notifier().close();
      await pump();

      expect(bridge.calls, contains('setVolumeKeysActive(false)'));
      expect(bridge.calls, contains('setKeepScreenOn(false)'));
      expect(state().messages, isEmpty);
    });
  });

  group('summary', () {
    test('summary is sanitized, played as Morse, then marked read', () async {
      setUpReader();
      threeMessages();
      bridge.summarizeMessageReply =
          const MessageSummary(summary: 'call  me now 😀', route: kRouteCloud);
      await openAndStartSummary();

      expect(state().summary, 'CALL ME NOW');
      expect(state().route, kRouteCloud);
      expect(bridge.morseArgs.single.text, 'CALL ME NOW');
      expect(bridge.markReadCalls, ['m1']);
      expect(state().mode, ReaderMode.idle);
      expect(state().messages.first.unread, isFalse);
    });

    test('a cached summary is replayed without a new request', () async {
      setUpReader();
      threeMessages();
      await openAndStartSummary();
      expect(bridge.summarizeMessageCalls, ['m1']);
      expect(bridge.morseArgs, hasLength(1));

      notifier().onSingleTap();
      await pump();

      expect(bridge.summarizeMessageCalls, ['m1']);
      expect(bridge.morseArgs, hasLength(2));
      expect(bridge.morseArgs.last.text, 'CALL ME');
    });

    test('volume keys are ignored while Summarizing', () async {
      setUpReader();
      threeMessages();
      bridge.summarizeGate = Completer<void>();
      notifier().open();
      await pump();
      await clock.advance(const Duration(seconds: 10));
      expect(state().mode, ReaderMode.summarizing);

      notifier().onVolumeKey(_down);
      await pump();
      expect(state().selected?.id, 'm1');
      expect(notifier().lastAcceptedPressAt, isNull);

      bridge.summarizeGate!.complete();
      await pump();
    });

    test('a late reply after the screen closed is discarded', () async {
      setUpReader();
      threeMessages();
      final gate = bridge.summarizeGate = Completer<void>();
      notifier().open();
      await pump();
      await clock.advance(const Duration(seconds: 10));
      expect(state().mode, ReaderMode.summarizing);

      notifier().close();
      gate.complete();
      await pump();

      expect(bridge.morseArgs, isEmpty);
      expect(bridge.markReadCalls, isEmpty);
      expect(state().summary, isNull);
    });

    test('a late reply for an evicted selection is discarded', () async {
      setUpReader();
      threeMessages();
      final gate = bridge.summarizeGate = Completer<void>();
      notifier().open();
      await pump();
      await clock.advance(const Duration(seconds: 10));

      bridge.listMessagesReply = [msg('m2'), msg('m3')];
      bridge.messageEventController.add(const MessageRemoved(id: 'm1'));
      await pump();
      gate.complete();
      await pump();

      expect(bridge.morseArgs, isEmpty);
      expect(bridge.markReadCalls, isEmpty);
      expect(state().summary, isNull);
    });

    test('no model result uses the fallback and the offline cue', () async {
      setUpReader();
      threeMessages();
      bridge.summarizeMessageReply = null;
      await openAndStartSummary();

      expect(state().summary, 'SEE YOU AT 5');
      expect(state().route, isNull);
      final cue = KeyboardHapticSignatures.offlineFallback();
      expect(bridge.rawWaveforms.map((w) => w.$1), contains(equals(cue.timings)));
      expect(bridge.morseArgs.single.text, 'SEE YOU AT 5');
    });

    test('offline with no on-device model skips the request', () async {
      setUpReader(offline: true);
      threeMessages();
      await openAndStartSummary();

      expect(bridge.summarizeMessageCalls, isEmpty);
      expect(state().summary, 'SEE YOU AT 5');
    });

    test('an empty body falls back to NEW MESSAGE', () async {
      setUpReader();
      threeMessages();
      bridge.getMessageTextReply = {};
      bridge.summarizeMessageReply = null;
      await openAndStartSummary();

      expect(state().summary, 'NEW MESSAGE');
    });
  });

  group('volume keys', () {
    test('down selects the older message and starts the debounce', () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();
      await clock.advance(const Duration(seconds: 10));
      await pump();
      bridge.summarizeMessageCalls.clear();

      notifier().onVolumeKey(_down);
      await pump();
      expect(state().selected?.id, 'm2');
      expect(notifier().lastAcceptedPressAt, isNotNull);
      expect(bridge.summarizeMessageCalls, isEmpty);

      await clock.advance(const Duration(milliseconds: 349));
      expect(bridge.summarizeMessageCalls, isEmpty);
      await clock.advance(const Duration(milliseconds: 101));
      expect(bridge.summarizeMessageCalls, ['m2']);
    });

    test('quick presses restart the debounce and request once', () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();
      await clock.advance(const Duration(seconds: 10));
      bridge.summarizeMessageCalls.clear();

      notifier().onVolumeKey(_down);
      await clock.advance(const Duration(milliseconds: 200));
      notifier().onVolumeKey(_down);
      await clock.advance(const Duration(milliseconds: 200));
      expect(bridge.summarizeMessageCalls, isEmpty);
      await clock.advance(const Duration(milliseconds: 250));

      expect(state().selected?.id, 'm3');
      expect(bridge.summarizeMessageCalls, ['m3']);
    });

    test('limits do not wrap and repeats or chords are ignored', () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();
      final before = bridge.rawWaveforms.length;

      notifier().onVolumeKey(_up); // already newest
      await pump();
      expect(state().selected?.id, 'm1');
      expect(bridge.rawWaveforms.length, before + 1); // limit pulse

      notifier().onVolumeKey(
          const VolumeKeyEvent(direction: VolumeKeyDirection.down, repeatCount: 1));
      notifier().onVolumeKey(const VolumeKeyEvent(
          direction: VolumeKeyDirection.down, otherKeyDown: true));
      await pump();
      expect(state().selected?.id, 'm1');
      expect(bridge.rawWaveforms.length, before + 1);
    });

    test('a bridge volume event reaches the notifier while open', () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();

      bridge.volumeController.add(_down);
      await pump();
      expect(state().selected?.id, 'm2');
    });
  });

  group('revocation', () {
    test('access revoked clears messages, cancels work, plays actionFailed',
        () async {
      setUpReader();
      threeMessages();
      notifier().open();
      await pump();

      bridge.accessStateReply =
          const NotificationAccessState(granted: false, connected: false);
      final before = bridge.rawWaveforms.length;
      notifier().onAppResumed();
      await pump();

      expect(state().accessRevoked, isTrue);
      expect(state().messages, isEmpty);
      expect(state().mode, ReaderMode.idle);
      final failed = MessageHapticSignatures.actionFailed();
      expect(bridge.rawWaveforms.skip(before).map((w) => w.$1),
          contains(equals(failed.timings)));

      // The pending summary start must not fire.
      await clock.advance(const Duration(seconds: 10));
      expect(bridge.summarizeMessageCalls, isEmpty);
    });
  });
}
