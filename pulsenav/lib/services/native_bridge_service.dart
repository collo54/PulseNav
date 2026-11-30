import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/app_constants.dart';
import '../core/app_exceptions.dart';
import '../core/keyboard_character_list.dart';
import '../datamodels/app_remote_config.dart';
import '../datamodels/incoming_message.dart';
import '../datamodels/message_bridge_models.dart';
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

  // ---- Incoming message reader (requirement 14) ----
  //
  // Every method throws [InvalidArgumentsException] for bad arguments (checked
  // here first, and again by Kotlin) and [NativeBridgeUnavailableException]
  // when the bridge is missing or fails. A malformed result parses to null,
  // false or an empty list and never throws.

  static final RegExp _packageNameRule = RegExp(r'^[A-Za-z0-9_.]{1,255}$');

  static void _checkId(String id) {
    if (id.isEmpty || id.length > kMessageIdMaxLength) {
      throw const InvalidArgumentsException('id must be 1 to 64 characters');
    }
  }

  /// `{granted, connected}` of Notification access, or null for a malformed
  /// reply.
  Future<NotificationAccessState?> getNotificationAccessState() async {
    final raw = await _invoke<Map<Object?, Object?>>(
        kCmdGetNotificationAccessState);
    return NotificationAccessState.tryParse(raw);
  }

  /// True when a settings activity started.
  Future<bool> openNotificationAccessSettings() async =>
      await _invoke<bool>(kCmdOpenNotificationAccessSettings) ?? false;

  /// True when a settings activity started.
  Future<bool> openAppInfoSettings() async =>
      await _invoke<bool>(kCmdOpenAppInfoSettings) ?? false;

  /// True when the rebind request was issued.
  Future<bool> rebindListener() async =>
      await _invoke<bool>(kCmdRebindListener) ?? false;

  /// The Messaging_Allow_List (0 to 30 entries). Malformed entries are dropped.
  Future<List<AllowedApp>> getAllowedApps() async {
    final raw = await _invoke<List<Object?>>(kCmdGetAllowedApps);
    if (raw == null) return const [];
    return [
      for (final item in raw.take(kMaxAllowedAppEntries))
        ?AllowedApp.tryParse(item),
    ];
  }

  /// Replaces the on/off states. Entries need a valid package name (1 to 255
  /// letters, digits, dots and underscores, with a dot), no duplicates
  /// (ignoring letter case) and at most 30 items.
  Future<bool> setAllowedApps(List<AllowedApp> entries) async {
    if (entries.length > kMaxAllowedAppEntries) {
      throw const InvalidArgumentsException('too many entries');
    }
    final seen = <String>{};
    for (final e in entries) {
      if (!_packageNameRule.hasMatch(e.package) || !e.package.contains('.')) {
        throw const InvalidArgumentsException('invalid package name');
      }
      if (!seen.add(e.package.toLowerCase())) {
        throw const InvalidArgumentsException('duplicate package name');
      }
    }
    final ok = await _invoke<bool>(kCmdSetAllowedApps, {
      'entries': [
        for (final e in entries) {'package': e.package, 'enabled': e.enabled},
      ],
    });
    return ok ?? false;
  }

  /// The stored messages, newest first, without bodies. Malformed entries are
  /// dropped.
  Future<List<IncomingMessage>> listMessages() async {
    final raw = await _invoke<List<Object?>>(kCmdListMessages);
    if (raw == null) return const [];
    return [
      for (final item in raw.take(kMaxStoredMessages))
        ?IncomingMessage.tryParse(item),
    ];
  }

  /// The message body, or null for an unknown id or a malformed reply.
  Future<String?> getMessageText(String id) async {
    _checkId(id);
    final raw = await _invoke<Object?>(kCmdGetMessageText, {'id': id});
    return raw is String && raw.length <= kMessageTextMaxLength ? raw : null;
  }

  /// True when the id is known.
  Future<bool> markRead(String id) async {
    _checkId(id);
    return await _invoke<bool>(kCmdMarkRead, {'id': id}) ?? false;
  }

  Future<bool> clearMessages() async =>
      await _invoke<bool>(kCmdClearMessages) ?? false;

  /// Summarizes one stored message. Returns null for a malformed reply. An
  /// unknown id yields a [MessageSummary] with a null `summary`. Kotlin
  /// replies within 12000 ms.
  Future<MessageSummary?> summarizeMessage({
    required String id,
    required String cloudModel,
    required String inferenceMode,
  }) async {
    _checkId(id);
    if (cloudModel.isEmpty || cloudModel.length > 64) {
      throw const InvalidArgumentsException('cloudModel must be 1 to 64 characters');
    }
    if (!AppRemoteConfig.allowedAiInferenceModes.contains(inferenceMode)) {
      throw const InvalidArgumentsException('unsupported inferenceMode');
    }
    final raw = await _invoke<Map<Object?, Object?>>(kCmdSummarizeMessage, {
      'id': id,
      'cloudModel': cloudModel,
      'inferenceMode': inferenceMode,
    });
    return MessageSummary.tryParse(raw);
  }

  static const int _maxConfirmationId = 2147483647;
  static const int _maxSendTextLength = 120;

  static void _checkSendText(String text) {
    if (text.isEmpty || text.length > _maxSendTextLength) {
      throw const InvalidArgumentsException('text must be 1 to 120 characters');
    }
    if (!text.split('').every(KeyboardCharacterList.characters.contains)) {
      throw const InvalidArgumentsException('text has unsupported characters');
    }
  }

  static void _checkConfirmationId(int confirmationId) {
    if (confirmationId < 0 || confirmationId > _maxConfirmationId) {
      throw const InvalidArgumentsException('confirmationId out of range');
    }
  }

  /// Fires the Reply_Action of message [id] with [text]. At most once per
  /// [confirmationId]. A malformed reply maps to [SendReplyResult.failed].
  Future<SendReplyResult> sendReply({
    required String id,
    required String text,
    required int confirmationId,
  }) async {
    _checkId(id);
    _checkSendText(text);
    _checkConfirmationId(confirmationId);
    final raw = await _invoke<Map<Object?, Object?>>(kCmdSendReply, {
      'id': id,
      'text': text,
      'confirmationId': confirmationId,
    });
    return SendReplyResult.parse(raw);
  }

  /// Opens the SMS compose screen of the messaging app for [recipient]. A
  /// malformed reply maps to [HandOffResult.failed].
  Future<HandOffResult> launchSmsCompose({
    required SmsRecipient recipient,
    required String text,
    required int confirmationId,
  }) async {
    if (recipient.value.isEmpty || recipient.value.length > kMessageIdMaxLength) {
      throw const InvalidArgumentsException(
          'recipient value must be 1 to 64 characters');
    }
    _checkSendText(text);
    _checkConfirmationId(confirmationId);
    final raw = await _invoke<Map<Object?, Object?>>(kCmdLaunchSmsCompose, {
      'recipient': {'kind': recipient.kind.wire, 'value': recipient.value},
      'text': text,
      'confirmationId': confirmationId,
    });
    return HandOffResult.parse(raw);
  }

  /// Opens the system share chooser with [text]. A malformed reply maps to
  /// [HandOffResult.failed].
  Future<HandOffResult> shareText({
    required String text,
    required int confirmationId,
  }) async {
    _checkSendText(text);
    _checkConfirmationId(confirmationId);
    final raw = await _invoke<Map<Object?, Object?>>(kCmdShareText, {
      'text': text,
      'confirmationId': confirmationId,
    });
    return HandOffResult.parse(raw);
  }

  /// READ_CONTACTS state, or null for a malformed reply.
  Future<ContactPermissionState?> getContactPermissionState() async {
    final raw =
        await _invoke<Map<Object?, Object?>>(kCmdGetContactPermissionState);
    return ContactPermissionState.tryParse(raw);
  }

  /// Asks for READ_CONTACTS. Waits for the user. A malformed reply maps to
  /// [ContactPermissionResult.denied].
  Future<ContactPermissionResult> requestContactPermission() async {
    final raw =
        await _invoke<Map<Object?, Object?>>(kCmdRequestContactPermission);
    return ContactPermissionResult.parse(raw);
  }

  /// One page (up to 4 entries) of the contact list. [page] starts at 1.
  /// A malformed reply maps to a failed [ContactPage].
  Future<ContactPage> listContactPage(int page) async {
    if (page < 1) {
      throw const InvalidArgumentsException('page must be at least 1');
    }
    final raw = await _invoke<Map<Object?, Object?>>(
        kCmdListContactPage, {'page': page});
    return ContactPage.parse(raw);
  }

  /// Opens the system contact picker. Waits for the user. A malformed reply
  /// maps to [PickContactResult.failed].
  Future<PickContactResult> pickContact() async {
    final raw = await _invoke<Map<Object?, Object?>>(kCmdPickContact);
    return PickContactResult.parse(raw);
  }

  /// Drops the Kotlin-side contact list. True when it was cleared.
  Future<bool> clearContactList() async =>
      await _invoke<bool>(kCmdClearContactList) ?? false;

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

  /// Valid `messagePosted`, `messageRemoved` and `listenerState` events.
  /// Other types and malformed events are dropped.
  Stream<MessageEvent> get messageEvents => _rawEvents
      .where((raw) =>
          raw is Map &&
          (raw['type'] == kEventMessagePosted ||
              raw['type'] == kEventMessageRemoved ||
              raw['type'] == kEventListenerState))
      .map<MessageEvent?>((raw) {
        final parsed = MessageEvent.tryParse(raw);
        if (parsed == null) _logDrop('malformed message event');
        return parsed;
      })
      .where((e) => e != null)
      .cast<MessageEvent>();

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
