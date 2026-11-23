// ignore_for_file: constant_identifier_names
import 'json_helpers.dart';

/// Names match the Kotlin enum constants (and the wire strings) exactly.
enum InferenceModeName {
  PREFER_ON_DEVICE,
  ONLY_ON_DEVICE,
  PREFER_IN_CLOUD,
  ONLY_IN_CLOUD,
}

enum OnDeviceStatus { AVAILABLE, DOWNLOADABLE, DOWNLOADING, UNAVAILABLE }

enum RouteKind { onDevice, inCloud, deepVerifyCloud, deterministicFallback }

enum EscalationReason {
  none,
  lowConfidence,
  handwriting,
  deepVerify,
  onDeviceError,
  quotaExceeded,
  offline,
}

enum AppCheckProviderName { debug, playIntegrity }

const List<String> kAiBackends = ['googleAI', 'vertexAI'];

/// One `"route"` event from the telemetry EventChannel.
class RouteEvent {
  final InferenceModeName requestedMode;
  final OnDeviceStatus onDeviceStatus;
  final RouteKind actualRoute;
  final String cloudModel; // up to 100 characters
  final EscalationReason escalationReason;
  final int latencyMs; // >= 0
  final AppCheckProviderName appCheckProvider;
  final String aiBackend; // "googleAI" (default) or "vertexAI"

  const RouteEvent({
    required this.requestedMode,
    required this.onDeviceStatus,
    required this.actualRoute,
    required this.cloudModel,
    required this.escalationReason,
    required this.latencyMs,
    required this.appCheckProvider,
    this.aiBackend = 'googleAI',
  });

  /// Strict: null unless `type == "route"`, every enum string is a known value,
  /// `cloudModel` is a String of at most 100 characters and `latencyMs` is an
  /// int >= 0. `aiBackend` is optional (absent means "googleAI"); when present
  /// it must be "googleAI" or "vertexAI". Never defaults any other field.
  static RouteEvent? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      if (raw['type'] != 'route') return null;
      final mode = readEnumOrNull(raw['requestedMode'], InferenceModeName.values);
      final status = readEnumOrNull(raw['onDeviceStatus'], OnDeviceStatus.values);
      final route = readEnumOrNull(raw['actualRoute'], RouteKind.values);
      final reason =
          readEnumOrNull(raw['escalationReason'], EscalationReason.values);
      final appCheck =
          readEnumOrNull(raw['appCheckProvider'], AppCheckProviderName.values);
      if (mode == null ||
          status == null ||
          route == null ||
          reason == null ||
          appCheck == null) {
        return null;
      }
      final model = raw['cloudModel'];
      if (model is! String || model.length > 100) return null;
      final latency = raw['latencyMs'];
      if (latency is! int || latency < 0) return null;
      String backend = 'googleAI';
      if (raw.containsKey('aiBackend')) {
        final b = raw['aiBackend'];
        if (b is! String || !kAiBackends.contains(b)) return null;
        backend = b;
      }
      return RouteEvent(
        requestedMode: mode,
        onDeviceStatus: status,
        actualRoute: route,
        cloudModel: model,
        escalationReason: reason,
        latencyMs: latency,
        appCheckProvider: appCheck,
        aiBackend: backend,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'type': 'route',
        'requestedMode': requestedMode.name,
        'onDeviceStatus': onDeviceStatus.name,
        'actualRoute': actualRoute.name,
        'cloudModel': cloudModel,
        'escalationReason': escalationReason.name,
        'latencyMs': latencyMs,
        'appCheckProvider': appCheckProvider.name,
        'aiBackend': aiBackend,
      };

  RouteEvent copyWith({
    InferenceModeName? requestedMode,
    OnDeviceStatus? onDeviceStatus,
    RouteKind? actualRoute,
    String? cloudModel,
    EscalationReason? escalationReason,
    int? latencyMs,
    AppCheckProviderName? appCheckProvider,
    String? aiBackend,
  }) =>
      RouteEvent(
        requestedMode: requestedMode ?? this.requestedMode,
        onDeviceStatus: onDeviceStatus ?? this.onDeviceStatus,
        actualRoute: actualRoute ?? this.actualRoute,
        cloudModel: cloudModel ?? this.cloudModel,
        escalationReason: escalationReason ?? this.escalationReason,
        latencyMs: latencyMs ?? this.latencyMs,
        appCheckProvider: appCheckProvider ?? this.appCheckProvider,
        aiBackend: aiBackend ?? this.aiBackend,
      );

  @override
  bool operator ==(Object other) =>
      other is RouteEvent &&
      other.requestedMode == requestedMode &&
      other.onDeviceStatus == onDeviceStatus &&
      other.actualRoute == actualRoute &&
      other.cloudModel == cloudModel &&
      other.escalationReason == escalationReason &&
      other.latencyMs == latencyMs &&
      other.appCheckProvider == appCheckProvider &&
      other.aiBackend == aiBackend;

  @override
  int get hashCode => Object.hash(
        requestedMode,
        onDeviceStatus,
        actualRoute,
        cloudModel,
        escalationReason,
        latencyMs,
        appCheckProvider,
        aiBackend,
      );

  @override
  String toString() => 'RouteEvent(${toJson()})';
}

/// Download progress states reported with a `"model"` event.
enum OnDeviceDownloadState {
  none,
  downloadStarted,
  downloadInProgress,
  downloadCompleted,
  downloadFailed,
}

/// One `"model"` event: the on-device model `checkStatus` result and download
/// state. Used for display only.
class OnDeviceModelEvent {
  final OnDeviceStatus status;
  final OnDeviceDownloadState download;
  final int bytesDownloaded; // 0 unless download is in progress or completed

  const OnDeviceModelEvent({
    required this.status,
    this.download = OnDeviceDownloadState.none,
    this.bytesDownloaded = 0,
  });

  /// Strict: null unless `type == "model"` and `status` is a known value.
  /// `download` is optional (absent means none) but must be known when present.
  /// `bytesDownloaded` is optional (absent means 0) but must be an int >= 0.
  static OnDeviceModelEvent? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      if (raw['type'] != 'model') return null;
      final status = readEnumOrNull(raw['status'], OnDeviceStatus.values);
      if (status == null) return null;
      var download = OnDeviceDownloadState.none;
      if (raw.containsKey('download')) {
        final d = readEnumOrNull(raw['download'], OnDeviceDownloadState.values);
        if (d == null) return null;
        download = d;
      }
      var bytes = 0;
      if (raw.containsKey('bytesDownloaded')) {
        final b = raw['bytesDownloaded'];
        if (b is! int || b < 0) return null;
        bytes = b;
      }
      return OnDeviceModelEvent(
        status: status,
        download: download,
        bytesDownloaded: bytes,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'type': 'model',
        'status': status.name,
        'download': download.name,
        'bytesDownloaded': bytesDownloaded,
      };

  OnDeviceModelEvent copyWith({
    OnDeviceStatus? status,
    OnDeviceDownloadState? download,
    int? bytesDownloaded,
  }) =>
      OnDeviceModelEvent(
        status: status ?? this.status,
        download: download ?? this.download,
        bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
      );

  @override
  bool operator ==(Object other) =>
      other is OnDeviceModelEvent &&
      other.status == status &&
      other.download == download &&
      other.bytesDownloaded == bytesDownloaded;

  @override
  int get hashCode => Object.hash(status, download, bytesDownloaded);

  @override
  String toString() => 'OnDeviceModelEvent(${toJson()})';
}
