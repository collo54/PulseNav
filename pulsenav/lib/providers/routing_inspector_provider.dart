
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/route_ring_buffer.dart';
import '../datamodels/route_event.dart';
import '../services/native_bridge_provider.dart';

/// State of the Hybrid Routing Inspector.
class RoutingInspectorState {
  const RoutingInspectorState({
    required this.history,
    this.lastEvent,
    this.modelState,
  });

  /// The most recent 20 route events, oldest first.
  final RouteRingBuffer history;

  /// Newest route event, or null before the first request.
  final RouteEvent? lastEvent;

  /// Latest on-device model state, or null before the first model event.
  final OnDeviceModelEvent? modelState;

  RoutingInspectorState copyWith({
    RouteRingBuffer? history,
    RouteEvent? lastEvent,
    OnDeviceModelEvent? modelState,
  }) =>
      RoutingInspectorState(
        history: history ?? this.history,
        lastEvent: lastEvent ?? this.lastEvent,
        modelState: modelState ?? this.modelState,
      );
}

/// Subscribes to route and model events from the bridge and updates state on
/// each event with no debounce (requirement 7.19).
class RoutingInspectorNotifier extends Notifier<RoutingInspectorState> {
  @override
  RoutingInspectorState build() {
    final bridge = ref.watch(nativeBridgeServiceProvider);
    final routeSub = bridge.routeEvents.listen(
      (e) => state = state.copyWith(history: state.history.add(e), lastEvent: e),
      onError: (Object _) {},
    );
    final modelSub = bridge.modelEvents.listen(
      (m) => state = state.copyWith(modelState: m),
      onError: (Object _) {},
    );
    ref.onDispose(() {
      routeSub.cancel();
      modelSub.cancel();
    });
    return RoutingInspectorState(history: RouteRingBuffer.empty());
  }
}

final routingInspectorProvider =
    NotifierProvider<RoutingInspectorNotifier, RoutingInspectorState>(
  RoutingInspectorNotifier.new,
);
