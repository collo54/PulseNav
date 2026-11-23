import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../datamodels/app_remote_config.dart';
import '../services/remote_config_service.dart';

/// The Remote_Config_Service. Override in tests with a fake client.
final remoteConfigServiceProvider = Provider<RemoteConfigService>((ref) {
  final service = RemoteConfigService(FirebaseRemoteConfigClient());
  ref.onDispose(service.dispose);
  return service;
});

/// Latest [AppRemoteConfig]. Starts with compiled defaults and updates after
/// a successful fetch, so readers get new values on their next request.
class RemoteConfigNotifier extends Notifier<AppRemoteConfig> {
  @override
  AppRemoteConfig build() {
    final service = ref.watch(remoteConfigServiceProvider);
    final sub = service.changes.listen((config) => state = config);
    ref.onDispose(sub.cancel);
    unawaited(service.initialize());
    return service.current;
  }
}

final remoteConfigProvider =
    NotifierProvider<RemoteConfigNotifier, AppRemoteConfig>(
      RemoteConfigNotifier.new,
    );
