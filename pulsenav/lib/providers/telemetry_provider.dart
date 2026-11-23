import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../datamodels/preview_geometry.dart';
import '../datamodels/route_event.dart';
import '../datamodels/telemetry_frame.dart';
import '../services/native_bridge_provider.dart';

/// Valid telemetry frames from the native bridge (malformed ones are dropped
/// by the service).
final telemetryProvider = StreamProvider<TelemetryFrame>((ref) {
  return ref.watch(nativeBridgeServiceProvider).telemetry;
});

/// Upright camera preview geometry. Seeded from `getPreviewInfo` (when the
/// pipeline already runs), then follows every `"preview"` event. No value
/// until the native side reports one.
final previewGeometryProvider = StreamProvider<PreviewGeometry>((ref) async* {
  final bridge = ref.watch(nativeBridgeServiceProvider);
  final initial = await bridge.getPreviewInfo();
  if (initial != null) yield initial;
  yield* bridge.previewEvents;
});

/// On-device model state events (`"model"` telemetry). Tests override the
/// bridge provider with a fake.
final onDeviceModelProvider = StreamProvider<OnDeviceModelEvent>((ref) {
  return ref.watch(nativeBridgeServiceProvider).modelEvents;
});

/// Raw connectivity changes. Tests override this with a fake stream.
final connectivityChangesProvider =
    Provider<Stream<List<ConnectivityResult>>>((ref) {
  return Connectivity().onConnectivityChanged;
});

/// Initial connectivity check. Tests override this with a fake.
final connectivityCheckProvider =
    Provider<Future<List<ConnectivityResult>> Function()>((ref) {
  return Connectivity().checkConnectivity;
});

bool _isOffline(List<ConnectivityResult> r) =>
    r.isEmpty || r.every((e) => e == ConnectivityResult.none);

/// `true` while there is no network (OFFLINE / AIRPLANE MODE pill). Emits the
/// current state first, then every change.
final offlineProvider = StreamProvider<bool>((ref) async* {
  final changes = ref.watch(connectivityChangesProvider);
  final check = ref.watch(connectivityCheckProvider);
  try {
    yield _isOffline(await check());
  } catch (_) {
    // Unknown until the first change event.
  }
  await for (final r in changes) {
    yield _isOffline(r);
  }
});
