import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/app_constants.dart';
import '../core/app_exceptions.dart';
import '../core/keyboard_character_list.dart';
import '../datamodels/app_remote_config.dart';
import '../datamodels/preview_geometry.dart';
import '../datamodels/route_event.dart';
import '../datamodels/telemetry_frame.dart';
import '../datamodels/volume_key_event.dart';

/// Result of `requestCameraPermission`. `permanentlyDenied` means the system
/// will not show the permission dialog again; only the app settings can help.
enum CameraPermissionStatus { granted, denied, permanentlyDenied }

/// The only class that touches the PulseNav MethodChannel and EventChannel.
/// Platform errors are mapped to typed exceptions from `app_exceptions.dart`.
class NativeBridgeService {
  NativeBridgeService({MethodChannel? commands, EventChannel? telemetry})
      : _commands = commands ?? const MethodChannel(kCommandsChannelName),
        _telemetry = telemetry ?? const EventChannel(kTelemetryChannelName);

  static const Duration cameraStartTimeout = Duration(seconds: 5);
  static const Duration _logInterval = Duration(seconds: 1);

  final MethodChannel _commands;
  final EventChannel _telemetry;

  /// One shared broadcast stream of raw events. The EventChannel is
  /// subscribed once, when the first listener attaches.
  late final Stream<dynamic> _rawEvents =
      _telemetry.receiveBroadcastStream().handleError(_onStreamError);

  DateTime? _lastDropLog;

  /// Verifies the native side answers on the command channel.
  /// Uses a harmless `setVolumeKeysActive(false)` as the probe.
  Future<void> bindChannels() async {
    try {
      await _commands.invokeMethod<void>('setVolumeKeysActive', {'active': false});
    } on MissingPluginException catch (e) {
      throw NativeBridgeUnavailableException(e.message ?? 'Bridge not registered');
    } on PlatformException catch (e) {
      throw NativeBridgeUnavailableException(e.message ?? e.code);
    }
  }

  /// Returns false when permission is denied, the camera is unavailable, or
  /// no answer arrives within 5 seconds.
  Future<bool> startCameraPipeline() async {
    try {
      final ok = await _commands
          .invokeMethod<bool>('startCameraPipeline')
          .timeout(cameraStartTimeout);
      return ok ?? false;
    } on TimeoutException {
      return false;
    } on MissingPluginException catch (e) {
      throw NativeBridgeUnavailableException(e.message ?? 'Bridge not registered');
    } on PlatformException catch (e) {
      if (e.code == 'invalid_arguments') {
        throw InvalidArgumentsException(e.message ?? e.code);
      }
      return false;
    }
  }

  /// Asks for the CAMERA runtime permission (shows the system dialog when
  /// needed). The native side answers `'granted'`, `'denied'` (can be asked
  /// again) or `'permanentlyDenied'` (the system will not show the dialog).
  /// Unknown replies and every failure map to [CameraPermissionStatus.denied];
  /// this never throws.
  Future<CameraPermissionStatus> requestCameraPermission() async {
    try {
      final raw = await _invoke<String>('requestCameraPermission');
      return switch (raw) {
        'granted' => CameraPermissionStatus.granted,
        'permanentlyDenied' => CameraPermissionStatus.permanentlyDenied,
        _ => CameraPermissionStatus.denied,
      };
    } catch (e) {
      debugPrint('requestCameraPermission failed: ${e.runtimeType}');
      return CameraPermissionStatus.denied;
    }
  }

  /// Opens the system settings page of this app. Returns false when it could
  /// not be opened; never throws.
  Future<bool> openAppSettings() async {
    try {
      return await _invoke<bool>('openAppSettings') ?? false;
    } catch (e) {
      debugPrint('openAppSettings failed: ${e.runtimeType}');
      return false;
    }
  }

  /// Flutter texture id of the CameraX preview, or null when no preview is
  /// available (pipeline not running, native failure, or no native bridge).
  /// Call after [startCameraPipeline] returned true. The preview has a fixed
  /// 4:3 default aspect ratio; show it with `Texture(textureId: id)`.
  Future<int?> getPreviewTextureId() async {
    try {
      return await _invoke<int>('getPreviewTextureId');
    } on NativeBridgeUnavailableException {
      return null;
    }
  }

  /// Last known upright preview geometry, or null when unknown (pipeline not
  /// running, malformed reply, native failure, or no native bridge).
  Future<PreviewGeometry?> getPreviewInfo() async {
    try {
      final raw = await _invoke<Map<Object?, Object?>>('getPreviewInfo');
      return PreviewGeometry.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> stopCameraPipeline() => _invoke<void>('stopCameraPipeline');

  Future<void> pulseMorse({
    required String text,
    required int unitMs,
    required double charGapMultiplier,
    required double wordGapMultiplier,
    required int dotAmplitude,
    required int dashAmplitude,
    String? categoryPrefix,
  }) =>
      _invoke<void>('pulseMorse', {
        'text': text,
        'unitMs': unitMs,
        'charGapMultiplier': charGapMultiplier,
        'wordGapMultiplier': wordGapMultiplier,
        'dotAmplitude': dotAmplitude,
        'dashAmplitude': dashAmplitude,
        'categoryPrefix': ?categoryPrefix,
      });

  Future<void> pulseRawWaveform(List<int> timings, List<int> amplitudes) =>
      _invoke<void>('pulseRawWaveform', {
        'timings': timings,
        'amplitudes': amplitudes,
      });

  Future<void> pulseAlignmentTick(bool locked) =>
      _invoke<void>('pulseAlignmentTick', {'locked': locked});

  Future<void> stopHaptics() => _invoke<void>('stopHaptics');

  /// Optional arguments are omitted when null so Kotlin applies its defaults.
  Future<Map<String, dynamic>> runSmartGlance({
    required bool useCloudFallback,
    required int maxWords,
    bool deepVerify = false,
    String? cloudModel,
    String? inferenceMode,
    String? inferenceModeOverride,
  }) async {
    final result = await _invoke<Map<Object?, Object?>>('runSmartGlance', {
      'useCloudFallback': useCloudFallback,
      'maxWords': maxWords,
      'deepVerify': deepVerify,
      'cloudModel': ?cloudModel,
      'inferenceMode': ?inferenceMode,
      'inferenceModeOverride': ?inferenceModeOverride,
    });
    if (result == null) {
      throw const NativeBridgeUnavailableException('runSmartGlance returned no result');
    }
    return result.map((k, v) => MapEntry(k.toString(), v));
  }

  /// `mode` is `'spell'` or `'glance'`.
  Future<void> setReadingMode(String mode) =>
      _invoke<void>('setReadingMode', {'mode': mode});

  Future<void> setVolumeKeysActive(bool active) =>
      _invoke<void>('setVolumeKeysActive', {'active': active});

  /// Sets or clears `FLAG_KEEP_SCREEN_ON` on the main window.
  Future<void> setKeepScreenOn(bool on) =>
      _invoke<void>('setKeepScreenOn', {'on': on});

  /// Sends the spaceless message text to be formatted. Returns the raw model
  /// text, or null when no formatted text is available (`noResult`, a normal
  /// outcome). Arguments are validated here first.
  /// Throws [InvalidArgumentsException] for bad arguments and
  /// [NativeBridgeUnavailableException] when the bridge is missing or fails.
  Future<String?> formatMessage({
    required String text,
    required String cloudModel,
    required String inferenceMode,
  }) async {
    if (text.isEmpty || text.length > kFormatMessageMaxLength) {
      throw const InvalidArgumentsException('text must be 1 to 100 characters');
    }
    if (!text.split('').every(KeyboardCharacterList.characters.contains)) {
      throw const InvalidArgumentsException('text has unsupported characters');
    }
    if (cloudModel.isEmpty) {
      throw const InvalidArgumentsException('cloudModel must not be empty');
    }
    if (!AppRemoteConfig.allowedAiInferenceModes.contains(inferenceMode)) {
      throw const InvalidArgumentsException('unsupported inferenceMode');
    }
    final result = await _invoke<Map<Object?, Object?>>(kCmdFormatMessage, {
      'text': text,
      'cloudModel': cloudModel,
      'inferenceMode': inferenceMode,
    });
    if (result == null) {
      throw const NativeBridgeUnavailableException(
          'formatMessage returned no result');
    }
    if (result['status'] == 'ok') {
      final reply = result['text'];
      return reply is String ? reply : null;
    }
    return null;
  }

  /// Excludes the given screen-space rectangles (physical pixels) from the
  /// system back gesture. Fails soft: a missing native bridge is ignored.
  /// Throws [InvalidArgumentsException] for bad rectangles.
  Future<void> setGestureExclusionRects(List<Rect> rects) async {
    if (rects.length > kMaxGestureExclusionRects) {
      throw const InvalidArgumentsException('too many exclusion rects');
    }
    final maps = <Map<String, int>>[];
    for (final r in rects) {
      final left = r.left.round();
      final top = r.top.round();
      final right = r.right.round();
      final bottom = r.bottom.round();
      if (left < 0 || top < 0 || right <= left || bottom <= top) {
        throw const InvalidArgumentsException('invalid exclusion rect');
      }
      maps.add({'left': left, 'top': top, 'right': right, 'bottom': bottom});
    }
    try {
      await _invoke<void>(kCmdSetGestureExclusionRects, {'rects': maps});
    } on NativeBridgeUnavailableException catch (e) {
      if (kDebugMode) debugPrint('setGestureExclusionRects skipped: $e');
    }
  }

  /// Valid `"frame"` events only. Malformed events are dropped.
  Stream<TelemetryFrame> get telemetry =>
      _typed('frame', TelemetryFrame.tryParse);

  Stream<OnDeviceModelEvent> get modelEvents =>
      _typed('model', OnDeviceModelEvent.tryParse);

  Stream<RouteEvent> get routeEvents => _typed('route', RouteEvent.tryParse);

  Stream<VolumeKeyEvent> get volumeKeyEvents =>
      _typed('volumeKey', VolumeKeyEvent.tryParse);

  /// Valid `"preview"` events (upright size and texture rotation).
  Stream<PreviewGeometry> get previewEvents =>
      _typed('preview', PreviewGeometry.tryParse);

  Stream<T> _typed<T extends Object>(
    String type,
    T? Function(Object?) parse,
  ) async* {
    await for (final raw in _rawEvents) {
      if (raw is! Map || raw['type'] != type) {
        // Other event types share the channel. Only non-maps are malformed.
        if (raw is! Map) _logDrop('non-map event');
        continue;
      }
      T? parsed;
      try {
        parsed = parse(raw);
      } catch (_) {
        parsed = null;
      }
      if (parsed == null) {
        _logDrop('malformed "$type" event');
        continue;
      }
      yield parsed;
    }
  }

  void _onStreamError(Object error, StackTrace stack) =>
      _logDrop('channel error: ${error.runtimeType}');

  void _logDrop(String what) {
    if (!kDebugMode) return;
    final now = DateTime.now();
    final last = _lastDropLog;
    if (last != null && now.difference(last) < _logInterval) return;
    _lastDropLog = now;
    debugPrint('NativeBridgeService: dropped $what');
  }

  Future<T?> _invoke<T>(String method, [Map<String, dynamic>? args]) async {
    try {
      return await _commands.invokeMethod<T>(method, args);
    } on MissingPluginException catch (e) {
      throw NativeBridgeUnavailableException(e.message ?? 'Bridge not registered');
    } on PlatformException catch (e) {
      if (e.code == 'invalid_arguments') {
        throw InvalidArgumentsException(e.message ?? e.code);
      }
      throw NativeBridgeUnavailableException(e.message ?? e.code);
    }
  }
}
