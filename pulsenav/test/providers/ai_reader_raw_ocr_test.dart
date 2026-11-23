import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/datamodels/scan_session_record.dart';
import 'package:pulsenav/datamodels/telemetry_frame.dart';
import 'package:pulsenav/providers/ai_reader_provider.dart';
import 'package:pulsenav/providers/auth_provider.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';

import '../support/fakes.dart';

class _Bridge extends FakeNativeBridge {
  _Bridge(this.reply);
  final Map<String, dynamic> reply;

  @override
  Stream<TelemetryFrame> get telemetry =>
      Stream.value(TelemetryFrame.fromJson({'ocr': 'TELEMETRY TEXT'}));

  @override
  Future<void> pulseMorse({
    required String text,
    required int unitMs,
    required double charGapMultiplier,
    required double wordGapMultiplier,
    required int dotAmplitude,
    required int dashAmplitude,
    String? categoryPrefix,
  }) async {}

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

class _Firestore extends FakeFirestoreService {
  final List<ScanSessionRecord> records = [];

  @override
  Stream<T?> watchDocument<T>(
    String path,
    T Function(Map<String, dynamic>) fromJson,
  ) => const Stream.empty();

  @override
  Future<void> recordScanSession(String uid, ScanSessionRecord record) async {
    records.add(record);
  }
}

Future<(String, String)> _run(Map<String, dynamic> reply) async {
  final fs = _Firestore();
  final c = ProviderContainer(
    overrides: fakeOverrides(
      bridge: _Bridge(reply),
      auth: const AuthState.signedIn('u1'),
      firestore: fs,
    ),
  );
  addTearDown(c.dispose);
  c.listen(authProvider, (_, _) {});
  c.listen(aiReaderProvider, (_, _) {});
  c.listen(telemetryProvider, (_, _) {});
  await c.read(authProvider.future);
  await c.read(telemetryProvider.future);
  await c.read(aiReaderProvider.notifier).runSmartGlance();
  return (
    c.read(aiReaderProvider).lastResult!.rawOcrSnippet,
    fs.records.single.result.rawOcrSnippet,
  );
}

void main() {
  test('native rawOcrSnippet wins over the telemetry snippet', () async {
    final (result, recorded) = await _run({
      'distilledText': 'PARACET',
      'confidence': 0.9,
      'rawOcrSnippet': 'PARACET 2X3 TABS',
    });
    expect(result, 'PARACET 2X3 TABS');
    expect(recorded, 'PARACET 2X3 TABS');
  });

  test('empty native rawOcrSnippet falls back to telemetry', () async {
    final (result, recorded) = await _run({
      'distilledText': 'PARACET',
      'confidence': 0.9,
      'rawOcrSnippet': '',
    });
    expect(result, 'TELEMETRY TEXT');
    expect(recorded, 'TELEMETRY TEXT');
  });
}
