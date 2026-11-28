import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';
import 'package:pulsenav/datamodels/route_event.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

import '../support/fakes.dart';

const _upFirst = VolumeKeyEvent(direction: VolumeKeyDirection.up);

/// Fixture: container, bridge and notifier, created inside a fakeAsync zone.
class _Fixture {
  _Fixture({bool offline = false}) : bridge = FakeNativeBridge() {
    container = ProviderContainer(overrides: [
      ...fakeOverrides(bridge: bridge)
        ..removeLast(), // default connectivity check (wifi)
      connectivityCheckProvider.overrideWithValue(() async =>
          <ConnectivityResult>[
            offline ? ConnectivityResult.none : ConnectivityResult.wifi
          ]),
    ]);
    notifier = container.read(keyboardProvider.notifier);
    notifier.open();
  }

  final FakeNativeBridge bridge;
  late final ProviderContainer container;
  late final KeyboardNotifier notifier;

  KeyboardState get state => container.read(keyboardProvider);
  KeyboardMode get mode => state.mode;

  int get busyBuzzCount {
    final t = MorseHapticSignatures.busyBuzz().timings;
    return bridge.rawWaveforms.where((w) => _same(w.$1, t)).length;
  }

  bool _same(List<int> a, List<int> b) =>
      a.length == b.length && Iterable.generate(a.length).every((i) => a[i] == b[i]);

  /// Commits one character and starts formatting with a long press.
  void startFormatting(FakeAsync async) {
    notifier.onCommitTap(0);
    notifier.onLongPressAccepted();
    async.flushMicrotasks();
  }

  void dispose() => container.dispose();
}

void main() {
  group('KeyboardNotifier volume keys', () {
    test('busy buzz plays once on a first press in Formatting', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.bridge.formatGate = Completer<void>();
        f.startFormatting(async);
        expect(f.mode, KeyboardMode.formatting);
        expect(f.busyBuzzCount, 0);

        f.notifier.onVolumeKey(_upFirst);
        expect(f.busyBuzzCount, 1);
        expect(f.mode, KeyboardMode.formatting);

        // Held key and chorded key: no buzz.
        f.notifier.onVolumeKey(const VolumeKeyEvent(
            direction: VolumeKeyDirection.up, repeatCount: 1));
        f.notifier.onVolumeKey(const VolumeKeyEvent(
            direction: VolumeKeyDirection.down, otherKeyDown: true));
        expect(f.busyBuzzCount, 1);
        f.dispose();
      });
    }); // Requirements 9.3, 9.4

    test('held and chorded keys in Compose do not change the page', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.notifier.onVolumeKey(const VolumeKeyEvent(
            direction: VolumeKeyDirection.up, repeatCount: 2));
        f.notifier.onVolumeKey(const VolumeKeyEvent(
            direction: VolumeKeyDirection.up, otherKeyDown: true));
        expect(f.state.page, 1);
        f.notifier.onVolumeKey(
            const VolumeKeyEvent(direction: VolumeKeyDirection.down));
        expect(f.state.page, 2);
        f.dispose();
      });
    }); // Requirement 4.3

    test('volume keys are ignored in Review', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.startFormatting(async);
        expect(f.mode, KeyboardMode.review);
        final before = f.state;
        final rawBefore = f.bridge.rawWaveforms.length;

        f.notifier.onVolumeKey(_upFirst);
        f.notifier.onVolumeKey(
            const VolumeKeyEvent(direction: VolumeKeyDirection.down));

        expect(f.state, before);
        expect(f.bridge.rawWaveforms.length, rawBefore);
        f.dispose();
      });
    }); // Requirement 4.10

    test('volume keys are dropped while the Show_Screen is open', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.startFormatting(async);
        f.notifier.onReviewConfirm();
        expect(f.state.showScreenOpen, isTrue);
        final before = f.state;
        final rawBefore = f.bridge.rawWaveforms.length;

        f.notifier.onVolumeKey(_upFirst);

        expect(f.state, before);
        expect(f.bridge.rawWaveforms.length, rawBefore);
        f.dispose();
      });
    }); // Requirement 4.13

    test('volume keys never call Smart Glance', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.notifier.onVolumeKey(_upFirst);
        f.notifier.onVolumeKey(
            const VolumeKeyEvent(direction: VolumeKeyDirection.down));
        f.bridge.volumeController.add(_upFirst);
        async.elapse(const Duration(seconds: 2));
        expect(f.bridge.calls.where((c) => c.startsWith('runSmartGlance')),
            isEmpty);
        f.dispose();
      });
    }); // Requirement 4.3
  });

  group('KeyboardNotifier format flow', () {
    test('success moves to Review with the formatted text', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.startFormatting(async);
        expect(f.mode, KeyboardMode.review);
        expect(f.state.formattedMessage, 'HELLO WORLD');
        expect(f.bridge.formatMessageCalls, ['A']);
        f.dispose();
      });
    });

    test('a late reply after close is discarded', () {
      fakeAsync((async) {
        final f = _Fixture();
        final gate = Completer<void>();
        f.bridge.formatGate = gate;
        f.startFormatting(async);
        expect(f.mode, KeyboardMode.formatting);

        f.notifier.close();
        gate.complete();
        async.flushMicrotasks();

        expect(f.state.mode, KeyboardMode.compose);
        expect(f.state.formattedMessage, isNull);
        expect(f.state.buffer.isEmpty, isTrue);
        f.dispose();
      });
    }); // Requirement 8.13

    test('a reply later than 12000 ms falls back to the raw text', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.bridge.formatGate = Completer<void>();
        f.startFormatting(async);

        async.elapse(const Duration(milliseconds: 11999));
        expect(f.mode, KeyboardMode.formatting);

        async.elapse(const Duration(milliseconds: 1));
        async.flushMicrotasks();
        expect(f.mode, KeyboardMode.review);
        expect(f.state.formattedMessage, 'A');
        expect(f.state.lastRoute, RouteKind.deterministicFallback);

        // The late reply changes nothing.
        f.bridge.formatGate!.complete();
        async.flushMicrotasks();
        expect(f.state.formattedMessage, 'A');
        f.dispose();
      });
    }); // Requirement 9.11

    test('offline without an on-device model falls back without a request', () {
      fakeAsync((async) {
        final f = _Fixture(offline: true);
        f.startFormatting(async);
        async.flushMicrotasks();
        expect(f.mode, KeyboardMode.review);
        expect(f.state.formattedMessage, 'A');
        expect(f.state.lastRoute, RouteKind.deterministicFallback);
        expect(f.bridge.formatMessageCalls, isEmpty);
        f.dispose();
      });
    }); // Requirement 9.10

    test('noResult (null reply) falls back to the raw text', () {
      fakeAsync((async) {
        final f = _Fixture();
        f.bridge.formatMessageReply = null;
        f.startFormatting(async);
        expect(f.mode, KeyboardMode.review);
        expect(f.state.lastRoute, RouteKind.deterministicFallback);
        f.dispose();
      });
    });
  });
}
