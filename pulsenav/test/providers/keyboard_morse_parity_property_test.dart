import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show expect, equals, isNotEmpty;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_volume_action.dart';
import 'package:pulsenav/datamodels/app_remote_config.dart';
import 'package:pulsenav/datamodels/tactile_preferences.dart';
import 'package:pulsenav/providers/ai_reader_provider.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/providers/preferences_provider.dart';
import 'package:pulsenav/providers/remote_config_provider.dart';

import '../support/fakes.dart';

/// Virtual-time scheduler for the keyboard timers.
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

  void advance(Duration d) {
    final target = now + d;
    while (true) {
      final due = _timers.where((t) => t.active && t.due <= target).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      now = t.due;
      t.fire();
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

class _Prefs extends PreferencesNotifier {
  _Prefs(this.value);
  final TactilePreferences value;
  @override
  TactilePreferences build() => value;
}

class _Rc extends RemoteConfigNotifier {
  _Rc(this.value);
  final AppRemoteConfig value;
  @override
  AppRemoteConfig build() => value;
}

class _Stored extends HasStoredPreferencesNotifier {
  _Stored(this.value);
  final bool value;
  @override
  bool build() => value;
}

List<dynamic> _overrides(
  FakeNativeBridge bridge,
  TactilePreferences prefs,
  AppRemoteConfig rc,
  bool stored,
) =>
    [
      ...fakeOverrides(bridge: bridge),
      preferencesProvider.overrideWith(() => _Prefs(prefs)),
      remoteConfigProvider.overrideWith(() => _Rc(rc)),
      hasStoredPreferencesProvider.overrideWith(() => _Stored(stored)),
    ];

void main() {
  final prefsGen = combine5(
    integer(
        min: TactilePreferences.morseUnitMsMin,
        max: TactilePreferences.morseUnitMsMax),
    float(
        min: TactilePreferences.interLetterGapMin,
        max: TactilePreferences.interLetterGapMax),
    float(
        min: TactilePreferences.wordGapMin,
        max: TactilePreferences.wordGapMax),
    integer(
        min: TactilePreferences.dotAmplitudeMin,
        max: TactilePreferences.amplitudeMax),
    integer(
        min: TactilePreferences.dashAmplitudeMin,
        max: TactilePreferences.amplitudeMax),
  );
  final rcGen = combine2(
    integer(min: 1, max: 600),
    integer(min: 0, max: 300),
  );

  // Feature: tactile-keyboard, Property 13: Morse timing parity
  // **Validates: Requirements 14.11, 14.12**
  property('Property 13: keyboard Morse uses the same timing as the reader',
      () {
    forAll(
      combine3(prefsGen, rcGen, boolean()),
      (args) async {
        final p = args.$1;
        final prefs = TactilePreferences(
          morseUnitMs: p.$1,
          interLetterGapMultiplier: p.$2,
          wordGapMultiplier: p.$3,
          dotAmplitude: p.$4,
          dashAmplitude: p.$5,
        );
        final rc = AppRemoteConfig(
          morseUnitMs: args.$2.$1,
          morseMinPerceptibleMs: args.$2.$2,
        );
        final stored = args.$3;

        // Keyboard path: page 2 number is pulsed as Morse after the debounce.
        final kbBridge = FakeNativeBridge();
        final clock = _FakeClock();
        final kbContainer = ProviderContainer(overrides: [
          ..._overrides(kbBridge, prefs, rc, stored).cast(),
          keyboardClockProvider.overrideWithValue(clock.time),
          keyboardTimerFactoryProvider.overrideWithValue(clock.create),
        ]);
        // Reader path.
        final rdBridge = FakeNativeBridge();
        final rdContainer = ProviderContainer(
            overrides: _overrides(rdBridge, prefs, rc, stored).cast());
        try {
          final notifier = kbContainer.read(keyboardProvider.notifier);
          notifier.open();
          notifier.onVolumeKeyAccepted(KeyboardVolumeActionKind.pageNext);
          clock.advance(const Duration(seconds: 10));
          expect(kbBridge.morseArgs, isNotEmpty);
          final kb = kbBridge.morseArgs.single;

          rdContainer.listen(aiReaderProvider, (_, _) {});
          await rdContainer.read(aiReaderProvider.notifier).pulseWord(kb.text);
          expect(rdBridge.morseArgs.length, equals(1));
          final rd = rdBridge.morseArgs.single;

          expect(kb.unitMs, equals(rd.unitMs));
          expect(kb.charGapMultiplier, equals(rd.charGapMultiplier));
          expect(kb.wordGapMultiplier, equals(rd.wordGapMultiplier));
          expect(kb.dotAmplitude, equals(rd.dotAmplitude));
          expect(kb.dashAmplitude, equals(rd.dashAmplitude));
        } finally {
          kbContainer.dispose();
          rdContainer.dispose();
        }
      },
    );
  });
}
