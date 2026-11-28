import 'package:flutter/foundation.dart';

/// Immutable message buffer for the tactile keyboard.
///
/// Every mutator returns a new value (requirement 6.8). Operations that
/// cannot apply return the same instance.
@immutable
class MessageBuffer {
  const MessageBuffer._(this._chars);

  const MessageBuffer.empty() : this._(const []);

  final List<String> _chars;

  static const int maxLength = 100;

  String get text => _chars.join();
  int get length => _chars.length;
  bool get isEmpty => _chars.isEmpty;
  bool get isFull => _chars.length >= maxLength;

  /// Appends [char]; unchanged when already full (requirement 6.6).
  MessageBuffer commit(String char) {
    if (isFull) return this;
    return MessageBuffer._(List.unmodifiable([..._chars, char]));
  }

  /// Removes the last character; unchanged when empty (requirements 7.2, 7.10).
  MessageBuffer deleteLast() {
    if (isEmpty) return this;
    return MessageBuffer._(
      List.unmodifiable(_chars.sublist(0, _chars.length - 1)),
    );
  }

  /// Removes all characters; unchanged when already empty (requirements 7.4, 7.9).
  MessageBuffer clear() {
    if (isEmpty) return this;
    return const MessageBuffer.empty();
  }

  @override
  bool operator ==(Object other) =>
      other is MessageBuffer && listEquals(_chars, other._chars);

  @override
  int get hashCode => Object.hashAll(_chars);

  @override
  String toString() => 'MessageBuffer($length)';
}
