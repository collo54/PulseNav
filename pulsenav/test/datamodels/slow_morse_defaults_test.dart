import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/ai_orchestrator.dart';
import 'package:pulsenav/core/morse_codec.dart';
import 'package:pulsenav/datamodels/app_remote_config.dart';
import 'package:pulsenav/datamodels/practice_deck.dart';
import 'package:pulsenav/datamodels/tactile_preferences.dart';
import 'package:pulsenav/providers/learning_session_provider.dart';
import 'package:pulsenav/services/firestore_service.dart';

import '../support/fakes.dart';

// Requirements 5.4, 5.17, 5.18, 5.19, 8.21, 8.22 (task 9.18).
void main() {
  group('TactilePreferences slow defaults', () {
    test('a new instance is 250 ms and 6.0', () {
      const p = TactilePreferences();
      expect(p.morseUnitMs, 250);
      expect(p.interLetterGapMultiplier, 6.0);
    });

    test('ranges are unchanged', () {
      expect(TactilePreferences.morseUnitMsMin, 60);
      expect(TactilePreferences.morseUnitMsMax, 250);
      expect(TactilePreferences.interLetterGapMin, 3.0);
      expect(TactilePreferences.interLetterGapMax, 6.0);
    });

    test('an empty map, null and wrong types give 250 and 6.0', () {
      for (final json in <Map<String, dynamic>>[
        {},
        {'morseUnitMs': null, 'interLetterGapMultiplier': null},
        {'morseUnitMs': 'fast', 'interLetterGapMultiplier': 'slow'},
        {'morseUnitMs': double.nan, 'interLetterGapMultiplier': double.nan},
      ]) {
        final p = TactilePreferences.fromJson(json);
        expect(p.morseUnitMs, 250, reason: '$json');
        expect(p.interLetterGapMultiplier, 6.0, reason: '$json');
      }
    });

    test('a stored 80 ms and 3.0 survive fromJson, toJson and copyWith', () {
      final stored = TactilePreferences.fromJson(
        {'morseUnitMs': 80, 'interLetterGapMultiplier': 3.0},
      );
      expect(stored.morseUnitMs, 80);
      expect(stored.interLetterGapMultiplier, 3.0);
      final again = TactilePreferences.fromJson(stored.toJson());
      expect(again, stored);
      expect(again.copyWith(dotAmplitude: 200).morseUnitMs, 80);
      expect(again.toJson()['morseUnitMs'], 80);
      expect(again.toJson()['interLetterGapMultiplier'], 3.0);
    });
  });

  group('AppRemoteConfig slow default', () {
    test('compiled default, fromJson and fromRemote fall back to 250', () {
      expect(const AppRemoteConfig().morseUnitMs, 250);
      expect(AppRemoteConfig.fromJson(const {}).morseUnitMs, 250);
      expect(AppRemoteConfig.fromJson({'morse_unit_ms': 'x'}).morseUnitMs, 250);
      expect(AppRemoteConfig.fromRemote(const {}).morseUnitMs, 250);
      expect(AppRemoteConfig.fromRemote({'morse_unit_ms': null}).morseUnitMs,
          250);
      expect(AppRemoteConfig.fromRemote({'morse_unit_ms': 5000}).morseUnitMs,
          250);
    });

    test('a fetched in-range value still wins', () {
      expect(AppRemoteConfig.fromRemote({'morse_unit_ms': 120}).morseUnitMs,
          120);
    });
  });

  group('resolver and seeding', () {
    test('no prefs: effective unit 250 and gap 6.0', () {
      const rc = AppRemoteConfig();
      expect(RemoteConfigResolver.effectiveMorseUnitMs(rc, null), 250);
      expect(RemoteConfigResolver.seedMorseUnitMs(rc), 250);
      expect(RemoteConfigResolver.effectiveInterLetterGap(rc, null), 6.0);
    });

    test('stored prefs win over Remote Config', () {
      const rc = AppRemoteConfig();
      const stored = TactilePreferences(
        morseUnitMs: 80,
        interLetterGapMultiplier: 3.0,
      );
      expect(RemoteConfigResolver.effectiveMorseUnitMs(rc, stored), 80);
      expect(RemoteConfigResolver.effectiveInterLetterGap(rc, stored), 3.0);
    });

    test('seed bundle uses the effective Remote Config value', () {
      const rc = AppRemoteConfig();
      final fresh = SeedBundle.defaults(
        morseUnitMs: RemoteConfigResolver.seedMorseUnitMs(rc),
      );
      expect(fresh.prefs.morseUnitMs, 250);
      expect(fresh.prefs.interLetterGapMultiplier, 6.0);
      expect(SeedBundle.defaults().prefs.morseUnitMs, 250);
      // A fetched value differs: the seed carries it.
      final fetched = SeedBundle.defaults(
        morseUnitMs: RemoteConfigResolver.seedMorseUnitMs(
          const AppRemoteConfig(morseUnitMs: 120),
        ),
      );
      expect(fetched.prefs.morseUnitMs, 120);
    });

    test('MorseTiming defaults follow the new user defaults', () {
      const t = MorseTiming();
      expect(t.unitMs, 250);
      expect(t.interLetterGapMultiplier, 6.0);
    });
  });

  test('learning mode plays at 250 ms and gap 6.0 for a new user', () async {
    final bridge = FakeNativeBridge();
    final c = ProviderContainer(overrides: fakeOverrides(bridge: bridge));
    addTearDown(c.dispose);
    c.listen(learningSessionProvider, (_, _) {});
    final n = c.read(learningSessionProvider.notifier);
    n.startPlayback(
      PracticeDeck(
        id: 'd',
        title: 'T',
        prompts: const ['EAT'],
        updatedAt: DateTime.utc(2026),
      ),
    );
    await n.next();
    expect(
      bridge.calls.where((s) => s.startsWith('pulseMorse')),
      ['pulseMorse(EAT, 250, 6.0)'],
    );
  });
}
