import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/datamodels/tactile_read_result.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/ai_reader_provider.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

import '../support/fakes.dart';

/// Fake clock. The fake sleeper records the requested delay and moves the
/// clock by that amount, so no real time passes.
class _Clock {
  DateTime now = DateTime.utc(2026, 1, 1, 12);
  final List<Duration> sleeps = [];
}

const _up = VolumeKeyEvent(direction: VolumeKeyDirection.up);
const _down = VolumeKeyEvent(direction: VolumeKeyDirection.down);

String get _tick => 'raw${MorseHapticSignatures.pressConfirm().timings}';
String get _busy => 'raw${MorseHapticSignatures.busyBuzz().timings}';

ProviderContainer _container(FakeNativeBridge bridge, _Clock clock) {
  final c = ProviderContainer(overrides: [
    ...fakeOverrides(bridge: bridge),
    aiReaderClockProvider.overrideWithValue(() => clock.now),
    aiReaderSleepProvider.overrideWithValue((d) async {
      clock.sleeps.add(d);
      bridge.calls.add('sleep(${d.inMilliseconds})');
      clock.now = clock.now.add(d);
    }),
  ]);
  c.listen(aiReaderProvider, (_, _) {});
  addTearDown(c.dispose);
  return c;
}

void main() {
  late FakeNativeBridge bridge;
  late _Clock clock;
  late ProviderContainer c;
  late AiReaderNotifier n;

  setUp(() {
    bridge = FakeNativeBridge();
    clock = _Clock();
    c = _container(bridge, clock);
    n = c.read(aiReaderProvider.notifier);
  });

  List<String> glanceCalls() =>
      bridge.calls.where((s) => s.startsWith('runSmartGlance')).toList();

  test('the reader starts in Smart Glance mode', () {
    expect(c.read(aiReaderProvider).mode, ReadingMode.smartGlance);
    expect(const ReaderState().mode, ReadingMode.smartGlance);
  });

  for (final mode in ReadingMode.values) {
    test('Up runs Smart Glance and Down runs Deep Verify in ${mode.name} mode',
        () async {
      await n.setMode(mode);
      bridge.calls.clear();
      await n.onVolumeKey(_up);
      await n.onVolumeKey(_down);
      expect(glanceCalls(), ['runSmartGlance(deep=false)', 'runSmartGlance(deep=true)']);
    });
  }

  test('Up and Down play the identical pressConfirm before the request',
      () async {
    await n.onVolumeKey(_up);
    await n.onVolumeKey(_down);
    final ticks = bridge.rawWaveforms
        .where((w) => w.$1.length == 1 && w.$1.single == 40)
        .toList();
    expect(ticks.length, 2);
    expect(ticks[0].$1, ticks[1].$1);
    expect(ticks[0].$2, ticks[1].$2);
    final press = MorseHapticSignatures.pressConfirm();
    expect(ticks.first.$1, press.timings);
    expect(ticks.first.$2, press.amplitudes);
    final firstTick = bridge.calls.indexOf(_tick);
    final firstGlance = bridge.calls.indexWhere((s) => s.startsWith('runSmartGlance'));
    expect(firstTick, greaterThanOrEqualTo(0));
    expect(firstTick, lessThan(firstGlance));
  });

  test('a fast result waits for the 500 ms gate before it plays', () async {
    await n.onVolumeKey(_up);
    expect(clock.sleeps, [const Duration(milliseconds: 500)]);
    final calls = bridge.calls;
    expect(calls.indexOf('sleep(500)'),
        lessThan(calls.indexWhere((s) => s.startsWith('pulseMorse'))));
    // The gate is cleared afterwards: an on-screen trigger is not delayed.
    clock.sleeps.clear();
    await n.runSmartGlance();
    expect(clock.sleeps, isEmpty);
  });

  test('a result 200 ms after the press waits 300 ms', () async {
    bridge.glanceGate = Completer<void>();
    final f = n.onVolumeKey(_down);
    clock.now = clock.now.add(const Duration(milliseconds: 200));
    bridge.glanceGate!.complete();
    await f;
    expect(clock.sleeps, [const Duration(milliseconds: 300)]);
  });

  test('a result after 500 ms or more starts without extra delay', () async {
    bridge.glanceGate = Completer<void>();
    final f = n.onVolumeKey(_up);
    clock.now = clock.now.add(const Duration(milliseconds: 650));
    bridge.glanceGate!.complete();
    await f;
    expect(clock.sleeps, isEmpty);
    expect(bridge.calls.any((s) => s.startsWith('pulseMorse')), isTrue);
  });

  test('a low-confidence hint is gated the same way', () async {
    bridge.glanceReply = {'distilledText': 'UNKNOWN', 'confidence': 0.9};
    await n.onVolumeKey(_up);
    expect(clock.sleeps, [const Duration(milliseconds: 500)]);
    final hint = MorseHapticSignatures.tryDeepVerifyHint();
    expect(bridge.rawWaveforms.last.$1, hint.timings);
  });

  test('on-screen triggers are never delayed', () async {
    await n.runSmartGlance();
    await n.triggerDeepVerify();
    expect(clock.sleeps, isEmpty);
  });

  test('a press during playback stops it, starts no request, opens no gate',
      () async {
    bridge.morseGate = Completer<void>();
    final playing = n.pulseWord('EAT');
    await Future<void>.delayed(Duration.zero);
    expect(c.read(aiReaderProvider).playing, isTrue);
    bridge.calls.clear();
    await n.onVolumeKey(_up);
    expect(bridge.calls, ['stopHaptics']);
    expect(glanceCalls(), isEmpty);
    expect(bridge.rawWaveforms.where((w) => w.$1.length == 1 && w.$1.single == 40),
        isEmpty);
    bridge.morseGate!.complete();
    await playing;
    bridge.morseGate = null;
    // The next on-screen result is not delayed by the stopping press.
    await n.runSmartGlance();
    expect(clock.sleeps, isEmpty);
  });

  test('a press while a request runs plays the busy buzz only', () async {
    bridge.glanceGate = Completer<void>();
    final first = n.onVolumeKey(_up);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(aiReaderProvider).busy, isTrue);
    final before = bridge.calls.length;
    await n.onVolumeKey(_down);
    await n.onVolumeKey(_up);
    expect(bridge.calls.sublist(before), [_busy, _busy]);
    final busy = MorseHapticSignatures.busyBuzz();
    expect(bridge.rawWaveforms.last.$1, busy.timings);
    expect(bridge.rawWaveforms.last.$2, busy.amplitudes);
    bridge.glanceGate!.complete();
    await first;
    expect(glanceCalls(), ['runSmartGlance(deep=false)']);
  });

  test('no haptic plays while Deep Verify processes', () async {
    bridge.glanceGate = Completer<void>();
    final f = n.onVolumeKey(_down);
    await Future<void>.delayed(Duration.zero);
    expect(c.read(aiReaderProvider).deepVerifyBusy, isTrue);
    expect(bridge.rawWaveforms.length, 1); // only the press tick
    bridge.glanceGate!.complete();
    await f;
  });

  test('repeat and both-keys events do nothing and open no gate', () async {
    await n.onVolumeKey(const VolumeKeyEvent(
        direction: VolumeKeyDirection.up, repeatCount: 1));
    await n.onVolumeKey(const VolumeKeyEvent(
        direction: VolumeKeyDirection.down, otherKeyDown: true));
    expect(bridge.calls, isEmpty);
    await n.runSmartGlance();
    expect(clock.sleeps, isEmpty);
  });
}
