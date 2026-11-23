import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

/// Minimal App Check surface used by [AppCheckService]. Tests supply a fake;
/// production uses [FirebaseAppCheckClient].
abstract class AppCheckClient {
  /// Activates App Check with the debug provider when [useDebugProvider] is
  /// true, otherwise with Play Integrity.
  Future<void> activate({required bool useDebugProvider});
}

/// Adapter over the `firebase_app_check` plugin.
class FirebaseAppCheckClient implements AppCheckClient {
  FirebaseAppCheckClient([FirebaseAppCheck? instance])
    : _appCheck = instance ?? FirebaseAppCheck.instance;

  final FirebaseAppCheck _appCheck;

  @override
  Future<void> activate({required bool useDebugProvider}) {
    // No debug token is passed: the native provider generates one and prints
    // it to Logcat, where it is registered by hand in the Firebase console.
    return _appCheck.activate(
      providerAndroid: useDebugProvider
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
    );
  }
}

/// App_Check_Service. Debug provider in debug builds, Play Integrity in
/// release builds. Never throws to callers.
class AppCheckService {
  AppCheckService({AppCheckClient? client, bool? debugMode})
    : _client = client ?? FirebaseAppCheckClient(),
      _debugMode = debugMode ?? kDebugMode;

  final AppCheckClient _client;
  final bool _debugMode;

  /// True once activation completed without error.
  bool get isActive => _active;
  bool _active = false;

  /// Name of the provider selected for this build, as used in route events.
  String get providerName => _debugMode ? 'debug' : 'playIntegrity';

  /// Activates App Check. Failures are logged and swallowed so startup
  /// continues; the Kotlin side then treats cloud inference as unavailable.
  Future<void> initialize() async {
    if (_active) return;
    try {
      await _client.activate(useDebugProvider: _debugMode);
      _active = true;
    } catch (e) {
      debugPrint('AppCheck activate failed: $e');
    }
  }
}
