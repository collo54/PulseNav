import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';

/// Camera permission as the UI sees it. `unknown` before the first request.
enum CameraPermissionState { unknown, granted, denied, permanentlyDenied }

/// Holds the CAMERA permission state. The status comes from the native
/// `requestCameraPermission` command, which answers at once when the
/// permission is already granted or cannot be asked again.
class CameraPermissionNotifier extends Notifier<CameraPermissionState> {
  Future<CameraPermissionState>? _inFlight;

  @override
  CameraPermissionState build() => CameraPermissionState.unknown;

  /// Checks and, if needed, requests the permission. Concurrent calls share
  /// one request. Never throws.
  Future<CameraPermissionState> ensure() {
    return _inFlight ??= _request().whenComplete(() => _inFlight = null);
  }

  Future<CameraPermissionState> _request() async {
    final status = await ref.read(nativeBridgeServiceProvider).requestCameraPermission();
    final next = switch (status) {
      CameraPermissionStatus.granted => CameraPermissionState.granted,
      CameraPermissionStatus.denied => CameraPermissionState.denied,
      CameraPermissionStatus.permanentlyDenied =>
        CameraPermissionState.permanentlyDenied,
    };
    state = next;
    return next;
  }

  /// Opens the app settings page. Returns false when it could not be opened.
  Future<bool> openSettings() =>
      ref.read(nativeBridgeServiceProvider).openAppSettings();
}

final cameraPermissionProvider =
    NotifierProvider<CameraPermissionNotifier, CameraPermissionState>(
  CameraPermissionNotifier.new,
);
