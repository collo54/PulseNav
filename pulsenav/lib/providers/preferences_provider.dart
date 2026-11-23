import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../datamodels/tactile_preferences.dart';
import '../services/document_paths.dart';
import '../services/firestore_service.dart';
import 'auth_provider.dart';
import 'theme_provider.dart';

/// Stored [TactilePreferences]. Watches `users/{uid}/settings/tactile_prefs`
/// once a uid exists. Serves defaults while guest, offline or before the
/// first snapshot. Values are clamped on parse (`TactilePreferences.fromJson`).
/// Loaded prefs also drive [themeProvider].
///
/// Preferences win over Remote Config values (requirement 5.9); consumers
/// such as the AI orchestrator's RemoteConfigResolver read this provider.
class PreferencesNotifier extends Notifier<TactilePreferences> {
  StreamSubscription<TactilePreferences?>? _sub;

  @override
  TactilePreferences build() {
    final uid = ref.watch(authProvider).value?.uid;
    ref.onDispose(() => _sub?.cancel());
    if (uid == null) return const TactilePreferences();

    final stream = ref
        .watch(firestoreServiceProvider)
        .watchDocument<TactilePreferences>(
          DocumentPaths.tactilePrefs(uid),
          TactilePreferences.fromJson,
        );
    _sub = stream.listen(
      (prefs) {
        if (prefs == null) return;
        ref.read(hasStoredPreferencesProvider.notifier).set(true);
        state = prefs;
        ref.read(themeProvider.notifier).set(prefs.themeMode);
      },
      onError: (Object e) => debugPrint('Preferences watch failed: $e'),
    );
    return const TactilePreferences();
  }

  /// Clamps and writes [prefs]. Works offline: Firestore applies the write
  /// to its cache at once and syncs later. With no uid yet the values apply
  /// locally only.
  Future<void> save(TactilePreferences prefs) async {
    final clamped = TactilePreferences.fromJson(prefs.toJson());
    state = clamped;
    ref.read(hasStoredPreferencesProvider.notifier).set(true);
    ref.read(themeProvider.notifier).set(clamped.themeMode);
    final uid = ref.read(authProvider).value?.uid;
    if (uid == null) return;
    await ref.read(firestoreServiceProvider).setDocument<TactilePreferences>(
          DocumentPaths.tactilePrefs(uid),
          clamped,
          (p) => p.toJson(),
        );
  }
}

/// Whether [preferencesProvider] holds stored (or user-saved) values rather
/// than compiled defaults. False for guests with no save and before the first
/// snapshot. Timing consumers pass `null` prefs to `RemoteConfigResolver`
/// while this is false, so Remote Config supplies the Morse unit (5.9).
/// Resets when the uid changes.
class HasStoredPreferencesNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(authProvider.select((a) => a.value?.uid));
    return false;
  }

  void set(bool value) => state = value;
}

final hasStoredPreferencesProvider =
    NotifierProvider<HasStoredPreferencesNotifier, bool>(
  HasStoredPreferencesNotifier.new,
);

final preferencesProvider =
    NotifierProvider<PreferencesNotifier, TactilePreferences>(
  PreferencesNotifier.new,
);
