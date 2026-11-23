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

  @override
  Future<bool> startCameraPipeline() async {
    startCameraCalls++;
    return false;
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
  Future<void> setVolumeKeysActive(bool active) async {}
  @override
  Future<void> pulseRawWaveform(List<int> timings, List<int> amplitudes) async {}
  @override
  Future<void> stopHaptics() async {}
  @override
  Stream<TelemetryFrame> get telemetry => const Stream<TelemetryFrame>.empty();
  @override
  Stream<OnDeviceModelEvent> get modelEvents =>
      const Stream<OnDeviceModelEvent>.empty();
  @override
  Stream<RouteEvent> get routeEvents => const Stream<RouteEvent>.empty();
  @override
  Stream<VolumeKeyEvent> get volumeKeyEvents =>
      const Stream<VolumeKeyEvent>.empty();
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
