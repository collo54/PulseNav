import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/app_exceptions.dart';
import '../services/firestore_service.dart';
import '../services/native_bridge_provider.dart';
import '../ui/haptics/tactile_feedback.dart';
import 'app_check_provider.dart';
import 'auth_provider.dart';
import 'remote_config_provider.dart';

enum StartupState { initializing, ready, bridgeUnavailable }

/// Set by main() when Firebase.initializeApp fails. Firebase services arrive
/// in phase 2, so this does not block startup.
final firebaseInitErrorProvider = Provider<String?>((ref) => null);

/// Startup sequence: bind channels (fatal on failure), then App Check,
/// Remote Config, Auth and seeding. Every step after the bridge is non-fatal.
class AppStartupNotifier extends Notifier<StartupState> {
  bool _running = false;
  bool _seeding = false;
  bool _listening = false;

  @override
  StartupState build() {
    Future.microtask(_run);
    return StartupState.initializing;
  }

  Future<void> retry() async {
    if (_running) return;
    state = StartupState.initializing;
    await _run();
  }

  Future<void> _startServices() async {
    try {
      await ref.read(appCheckServiceProvider).initialize();
    } catch (_) {}
    try {
      // Defaults are applied first; the fetch is not awaited.
      await ref.read(remoteConfigServiceProvider).initialize();
    } catch (_) {}
    String? uid;
    try {
      final auth = await ref
          .read(firebaseAuthServiceProvider)
          .ensureSignedIn()
          .timeout(const Duration(seconds: 10));
      uid = auth.uid;
    } catch (_) {}
    _listenForUid();
    if (uid != null) _seed(uid);
  }

  /// Seeds when the uid first appears later (guest, then signed in).
  void _listenForUid() {
    if (_listening) return;
    _listening = true;
    try {
      ref.listen(authProvider, (_, next) {
        final uid = next.value?.uid;
        if (uid != null) _seed(uid);
      });
    } catch (_) {
      _listening = false;
    }
  }

  /// Fire and forget: an offline batch commit completes only once the server
  /// acknowledges, so it must never block `ready`. No done flag is stored; a
  /// failed or unfinished seed is retried on the next start.
  void _seed(String uid) {
    if (uid.isEmpty || _seeding) return;
    _seeding = true;
    try {
      final bundle = SeedBundle.defaults(
        morseUnitMs: RemoteConfigResolver.seedMorseUnitMs(
          ref.read(remoteConfigProvider),
        ),
      );
      unawaited(
        ref
            .read(firestoreServiceProvider)
            .seedIfNeeded(uid, bundle)
            .catchError((Object _) {})
            .whenComplete(() => _seeding = false),
      );
    } catch (_) {
      _seeding = false;
    }
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    try {
      await ref.read(nativeBridgeServiceProvider).bindChannels();
      await _startServices();
      state = StartupState.ready;
    } on NativeBridgeUnavailableException {
      state = StartupState.bridgeUnavailable;
      unawaited(TactileFeedback.playStartupErrorPattern());
    } catch (_) {
      state = StartupState.bridgeUnavailable;
      unawaited(TactileFeedback.playStartupErrorPattern());
    } finally {
      _running = false;
    }
  }
}

final appStartupProvider =
    NotifierProvider<AppStartupNotifier, StartupState>(AppStartupNotifier.new);
