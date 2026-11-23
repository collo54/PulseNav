import '../datamodels/route_event.dart';

/// Immutable bounded buffer of the most recent [capacity] route events.
class RouteRingBuffer {
  static const int capacity = 20;

  final List<RouteEvent> _items;

  const RouteRingBuffer._(this._items);

  factory RouteRingBuffer.empty() => const RouteRingBuffer._(<RouteEvent>[]);

  /// Returns a new buffer with [e] as the newest item, dropping the oldest
  /// when over [capacity].
  RouteRingBuffer add(RouteEvent e) {
    final next = <RouteEvent>[..._items, e];
    if (next.length > capacity) {
      next.removeRange(0, next.length - capacity);
    }
    return RouteRingBuffer._(List<RouteEvent>.unmodifiable(next));
  }

  /// Events in arrival order. The returned list is unmodifiable.
  List<RouteEvent> get oldestFirst => List<RouteEvent>.unmodifiable(_items);

  RouteEvent? get last => _items.isEmpty ? null : _items.last;

  int get length => _items.length;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! RouteRingBuffer || other._items.length != _items.length) {
      return false;
    }
    for (var i = 0; i < _items.length; i++) {
      if (_items[i] != other._items[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll(_items);
}
