import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:pulsenav/datamodels/preview_geometry.dart';
import 'package:pulsenav/datamodels/route_event.dart';
import 'package:pulsenav/datamodels/telemetry_frame.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/providers/auth_provider.dart';
import 'package:pulsenav/providers/remote_config_provider.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';
import 'package:pulsenav/services/firestore_service.dart';
import 'package:pulsenav/services/native_bridge_provider.dart';
import 'package:pulsenav/services/native_bridge_service.dart';
import 'package:pulsenav/services/remote_config_service.dart';

/// Remote Config client that never touches Firebase.
class FakeRemoteConfigClient implements RemoteConfigClient {
  @override
  Future<void> setDefaults(Map<String, Object> defaults) async {}

  @override
  Future<bool> fetchAndActivate() async => false;

  @override
  Map<String, Object?> getAll() => <String, Object?>{};

  @override
  Stream<void> get onConfigUpdated => const Stream<void>.empty();
}

/// Native bridge with every command answered locally and empty streams.
class FakeNativeBridge extends NativeBridgeService {
  FakeNativeBridge() : super(commands: const MethodChannel('test/fake_bridge'));

  @override
  Future<void> bindChannels() async {}
  /// Replies of successive `requestCameraPermission` calls; the last one
  /// repeats. Default: granted.
  List<CameraPermissionStatus> permissionReplies = [CameraPermissionStatus.granted];
  int permissionRequests = 0;
  int openSettingsCalls = 0;
  int startCameraCalls = 0;

  @override
  Future<CameraPermissionStatus> requestCameraPermission() async {
    final i = permissionRequests < permissionReplies.length
        ? permissionRequests
        : permissionReplies.length - 1;
    permissionRequests++;
    return permissionReplies[i];
  }

  @override
  Future<bool> openAppSettings() async {
    openSettingsCalls++;
    return true;
  }

  /// Result of `startCameraPipeline`. Default false (no camera in tests).
  bool startCameraResult = false;

  /// Every call in order, for example `setVolumeKeysActive(true)`,
  /// `raw[40]`, `runSmartGlance(deep=false)`, `stopHaptics`.
  final List<String> calls = [];

  /// Waveforms sent through `pulseRawWaveform`, in order.
  final List<(List<int>, List<int>)> rawWaveforms = [];

  /// Reply of `runSmartGlance`. Default: a confident result.
  Map<String, dynamic> glanceReply = {
    'distilledText': 'EXIT',
    'confidence': 0.9,
    'category': 'general',
  };

  /// When set, `runSmartGlance` waits for it (to keep a request running).
  Completer<void>? glanceGate;

  /// Controllable volume key events.
  final StreamController<VolumeKeyEvent> volumeController =
      StreamController<VolumeKeyEvent>.broadcast(sync: true);

  @override
  Future<bool> startCameraPipeline() async {
    startCameraCalls++;
    calls.add('startCameraPipeline');
    return startCameraResult;
  }

  @override
  Future<void> setReadingMode(String mode) async {
    calls.add('setReadingMode()');
  }

  @override
  Future<void> setKeepScreenOn(bool on) async {
    calls.add('setKeepScreenOn($on)');
  }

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
    calls.add('pulseMorse($text, $unitMs, $charGapMultiplier)');
    morseArgs.add((
      text: text,
      unitMs: unitMs,
      charGapMultiplier: charGapMultiplier,
      wordGapMultiplier: wordGapMultiplier,
      dotAmplitude: dotAmplitude,
      dashAmplitude: dashAmplitude,
    ));
    final gate = morseGate;
    if (gate != null) await gate.future;
  }

  /// Full arguments of every `pulseMorse` call, in order.
  final List<
      ({
        String text,
        int unitMs,
        double charGapMultiplier,
        double wordGapMultiplier,
        int dotAmplitude,
        int dashAmplitude,
      })> morseArgs = [];

  /// When set, `pulseMorse` waits for it (keeps playback running).
  Completer<void>? morseGate;

  @override
  Future<Map<String, dynamic>> runSmartGlance({
    required bool useCloudFallback,
    required int maxWords,
    bool deepVerify = false,
    String? cloudModel,
    String? inferenceMode,
    String? inferenceModeOverride,
  }) async {
    calls.add('runSmartGlance(deep=$deepVerify)');
    final gate = glanceGate;
    if (gate != null) await gate.future;
    return glanceReply;
  }

  /// Reply of `formatMessage`. Default 'HELLO WORLD'; null means noResult.
  String? formatMessageReply = 'HELLO WORLD';

  /// Texts passed to `formatMessage`, in order.
  final List<String> formatMessageCalls = [];

  /// When set, `formatMessage` waits for it (keeps a request running).
  Completer<void>? formatGate;

  /// Rect lists passed to `setGestureExclusionRects`, in order.
  final List<List<Rect>> gestureExclusionRectCalls = [];

  @override
  Future<String?> formatMessage({
    required String text,
    required String cloudModel,
    required String inferenceMode,
  }) async {
    formatMessageCalls.add(text);
    calls.add('formatMessage($text)');
    final gate = formatGate;
    if (gate != null) await gate.future;
    return formatMessageReply;
  }

  @override
  Future<void> setGestureExclusionRects(List<Rect> rects) async {
    gestureExclusionRectCalls.add(List<Rect>.of(rects));
    calls.add('setGestureExclusionRects(${rects.length})');
  }

  @override
  Future<int?> getPreviewTextureId() async => null;
  @override
  Future<PreviewGeometry?> getPreviewInfo() async => null;
  @override
  Stream<PreviewGeometry> get previewEvents =>
      const Stream<PreviewGeometry>.empty();
  @override
  Future<void> stopCameraPipeline() async {}
  @override
  Future<void> setVolumeKeysActive(bool active) async {
    calls.add('setVolumeKeysActive($active)');
  }
  @override
  Future<void> pulseRawWaveform(List<int> timings, List<int> amplitudes) async {
    rawWaveforms.add((timings, amplitudes));
    calls.add('raw$timings');
  }
  @override
  Future<void> stopHaptics() async {
    calls.add('stopHaptics');
  }
  @override
  Stream<TelemetryFrame> get telemetry => const Stream<TelemetryFrame>.empty();
  @override
  Stream<OnDeviceModelEvent> get modelEvents =>
      const Stream<OnDeviceModelEvent>.empty();
  @override
  Stream<RouteEvent> get routeEvents => const Stream<RouteEvent>.empty();
  @override
  Stream<VolumeKeyEvent> get volumeKeyEvents => volumeController.stream;
}

/// Firestore stand-in. Guest tests never reach it; any call fails loudly.
class FakeFirestoreService implements FirestoreService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('FakeFirestoreService: ${invocation.memberName}');
}

/// Overrides that keep every provider off Firebase and platform plugins.
List<Override> fakeOverrides({
  FakeNativeBridge? bridge,
  AuthState auth = const AuthState.guest(),
  FirestoreService? firestore,
}) =>
    [
      nativeBridgeServiceProvider.overrideWithValue(bridge ?? FakeNativeBridge()),
      remoteConfigServiceProvider.overrideWith((ref) {
        final s = RemoteConfigService(FakeRemoteConfigClient());
        ref.onDispose(s.dispose);
        return s;
      }),
      authProvider.overrideWith((ref) => Stream.value(auth)),
      firestoreServiceProvider.overrideWithValue(firestore ?? FakeFirestoreService()),
      connectivityChangesProvider
          .overrideWithValue(const Stream<List<ConnectivityResult>>.empty()),
      connectivityCheckProvider.overrideWithValue(
          () async => <ConnectivityResult>[ConnectivityResult.wifi]),
    ];
