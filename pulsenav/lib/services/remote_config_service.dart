import 'dart:async';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';

import '../core/app_constants.dart';
import '../datamodels/app_remote_config.dart';

/// Minimal Remote Config surface used by [RemoteConfigService]. Tests supply
/// a fake; production uses [FirebaseRemoteConfigClient].
abstract class RemoteConfigClient {
  Future<void> setDefaults(Map<String, Object> defaults);

  /// Fetches and activates. Completes with true when new values were
  /// activated.
  Future<bool> fetchAndActivate();

  /// The currently active values, keyed by Remote Config key.
  Map<String, Object?> getAll();

  /// Emits after the backend published a change and it has been activated.
  Stream<void> get onConfigUpdated;
}

/// Adapter over the `firebase_remote_config` plugin.
class FirebaseRemoteConfigClient implements RemoteConfigClient {
  FirebaseRemoteConfigClient([FirebaseRemoteConfig? instance])
    : _rc = instance ?? FirebaseRemoteConfig.instance;

  final FirebaseRemoteConfig _rc;

  @override
  Future<void> setDefaults(Map<String, Object> defaults) =>
      _rc.setDefaults(defaults);

  @override
  Future<bool> fetchAndActivate() => _rc.fetchAndActivate();

  @override
  Map<String, Object?> getAll() {
    final out = <String, Object?>{};
    for (final entry in kRemoteConfigDefaults.entries) {
      final value = _rc.getValue(entry.key);
      final d = entry.value;
      out[entry.key] = switch (d) {
        bool() => value.asBool(),
        int() => value.asInt(),
        double() => value.asDouble(),
        _ => value.asString(),
      };
    }
    return out;
  }

  @override
  Stream<void> get onConfigUpdated => _rc.onConfigUpdated.asyncMap((_) async {
    await _rc.activate();
  });
}

/// Remote_Config_Service. Never throws to callers and never blocks startup.
class RemoteConfigService {
  RemoteConfigService(
    this._client, {
    this.fetchTimeout = const Duration(seconds: 10),
  });

  final RemoteConfigClient _client;
  final Duration fetchTimeout;

  AppRemoteConfig _current = AppRemoteConfig.fromRemote(kRemoteConfigDefaults);
  final StreamController<AppRemoteConfig> _controller =
      StreamController<AppRemoteConfig>.broadcast();
  StreamSubscription<void>? _updates;
  bool _initialized = false;
  bool _disposed = false;

  /// The latest config. Starts as the compiled defaults.
  AppRemoteConfig get current => _current;

  /// Emits whenever the active config changes.
  Stream<AppRemoteConfig> get changes => _controller.stream;

  /// Applies defaults, exposes them at once, then starts a background fetch.
  /// Completes without waiting for the network.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _client.setDefaults(kRemoteConfigDefaults);
    } catch (e) {
      debugPrint('RemoteConfig setDefaults failed: $e');
    }
    _refreshFromClient();
    try {
      _updates = _client.onConfigUpdated.listen(
        (_) => _refreshFromClient(),
        onError: (Object e) => debugPrint('RemoteConfig update error: $e'),
      );
    } catch (e) {
      debugPrint('RemoteConfig listen failed: $e');
    }
    unawaited(_fetch());
  }

  Future<void> _fetch() async {
    try {
      await _client.fetchAndActivate().timeout(fetchTimeout);
      _refreshFromClient();
    } catch (e) {
      // Offline, throttled or timed out: keep defaults or last activated.
      debugPrint('RemoteConfig fetch failed: $e');
    }
  }

  void _refreshFromClient() {
    if (_disposed) return;
    try {
      final next = AppRemoteConfig.fromRemote(_client.getAll());
      if (next == _current) return;
      _current = next;
      _controller.add(next);
    } catch (e) {
      debugPrint('RemoteConfig read failed: $e');
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await _updates?.cancel();
    await _controller.close();
  }
}
