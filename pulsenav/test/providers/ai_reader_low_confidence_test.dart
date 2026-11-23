import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/scan_session_record.dart';
import 'package:pulsenav/providers/ai_reader_provider.dart';
import 'package:pulsenav/providers/auth_provider.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

import '../support/fakes.dart';

class _RecordingBridge extends FakeNativeBridge {
  _RecordingBridge(this.reply);
  Map<String, dynamic> reply;
  int morseCalls = 0;
  final List<(List<int>, List<int>)> raw = [];

  @override
  Future<void> pulseMorse({
    required String text,
    required int unitMs,
    required double charGapMultiplier,
    required double wordGapMultiplier,
    required int dotAmplitude,
    required int dashAmplitude,
    String? categoryPrefix,
  }) async {
    morseCalls++;
  }

  @override
  Future<void> pulseRawWaveform(List<int> timings, List<int> amplitudes) async {
    raw.add((timings, amplitudes));
  }

  @override
  Future<Map<String, dynamic>> runSmartGlance({
    required bool useCloudFallback,
    required int maxWords,
    bool deepVerify = false,
    String? cloudModel,
    String? inferenceMode,
    String? inferenceModeOverride,
  }) async => reply;
}

class _RecordingFirestore extends FakeFirestoreService {
  int sessions = 0;

  @override
  Stream<T?> watchDocument<T>(
    String path,
    T Function(Map<String, dynamic>) fromJson,
  ) => const Stream.empty();

  @override
  Future<void> recordScanSession(String uid, ScanSessionRecord record) async {
    sessions++;
  }
}

ProviderContainer _container(_RecordingBridge bridge, _RecordingFirestore fs) {
  final c = ProviderContainer(
    overrides: [
      ...fakeOverrides(
        bridge: bridge,
        auth: const AuthState.signedIn('u1'),
        firestore: fs,
      ),
    ],
  );
  c.listen(authProvider, (_, _) {});
  c.listen(aiReaderProvider, (_, _) {});
  addTearDown(c.dispose);
  return c;
}

Future<void> _run(
  String text,
  double confidence,
  bool deepVerify, {
  required void Function(
    _RecordingBridge,
    _RecordingFirestore,
    ProviderContainer,
  )
  check,
}) async {
  final bridge = _RecordingBridge({
    'distilledText': text,
    'confidence': confidence,
    'category': 'general',
  });
  final fs = _RecordingFirestore();
  final c = _container(bridge, fs);
  await c.read(authProvider.future);
  await c
      .read(aiReaderProvider.notifier)
      .runSmartGlance(deepVerify: deepVerify);
  check(bridge, fs, c);
}

void main() {
  final hint = MorseHapticSignatures.tryDeepVerifyHint();

  test(
    'low-confidence Smart Glance plays only the hint and records once',
    () async {
      await _run(
        'EXIT',
        0.1,
        false,
        check: (b, fs, c) {
          expect(b.morseCalls, 0);
          expect(b.raw.length, 1);
          expect(b.raw.single.$1, hint.timings);
          expect(b.raw.single.$2, hint.amplitudes);
          expect(fs.sessions, 1);
          expect(c.read(aiReaderProvider).lowConfidence, isTrue);
        },
      );
    },
  );

  test('replay plays the hint again', () async {
    final bridge = _RecordingBridge({
      'distilledText': 'UNKNOWN',
      'confidence': 0.9,
    });
    final c = _container(bridge, _RecordingFirestore());
    await c.read(authProvider.future);
    final n = c.read(aiReaderProvider.notifier);
    await n.runSmartGlance();
    await n.replayLast();
    expect(bridge.raw.length, 2);
    expect(bridge.morseCalls, 0);
  });

  test('confident Smart Glance plays Morse and no hint', () async {
    await _run(
      'EXIT',
      0.9,
      false,
      check: (b, fs, c) {
        expect(b.morseCalls, 1);
        expect(b.raw, isEmpty);
        expect(c.read(aiReaderProvider).lowConfidence, isFalse);
      },
    );
  });

  // Feature: pulsenav-tactile-reader, Property 32
  // **Validates: Requirements 2.29, 2.30, 6.49, 6.50, 6.51**
  property('Property 32: hint only for low-confidence Smart Glance', () {
    forAll(
      combine3(
        constantFrom(['EXIT', 'ROOM', 'unknown', ' blank ', 'No Text', 'ABC']),
        float(min: 0.0, max: 1.0, nan: false, infinity: false),
        boolean(),
      ),
      (v) async {
        final (text, conf, deep) = v;
        await _run(
          text,
          conf,
          deep,
          check: (b, fs, c) {
            final t = text.trim().toUpperCase();
            final low =
                conf < 0.3 || t == 'UNKNOWN' || t == 'BLANK' || t == 'NO TEXT';
            expect(fs.sessions, 1);
            if (low && !deep) {
              expect(b.morseCalls, 0);
              expect(b.raw.length, 1);
              expect(b.raw.single.$1, hint.timings);
              expect(b.raw.single.$2, hint.amplitudes);
            } else {
              expect(b.morseCalls, 1);
              expect(b.raw, isEmpty);
            }
            expect(c.read(aiReaderProvider).lowConfidence, low && !deep);
          },
        );
      },
      maxExamples: 10,
    );
  });
}
