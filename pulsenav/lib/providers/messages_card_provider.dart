import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/native_bridge_provider.dart';

/// What the Tune tab "Messages" card shows (incoming-message-reader 2.2).
@immutable
class MessagesCardState {
  const MessagesCardState({required this.accessOn, required this.unread});

  /// Notification access is granted.
  final bool accessOn;

  /// Unread Incoming_Messages; 0 when the store is empty or unreadable.
  final int unread;

  static const MessagesCardState off =
      MessagesCardState(accessOn: false, unread: 0);

  @override
  bool operator ==(Object other) =>
      other is MessagesCardState &&
      other.accessOn == accessOn &&
      other.unread == unread;

  @override
  int get hashCode => Object.hash(accessOn, unread);
}

/// Reads Notification access and the unread count. Any bridge failure shows
/// "Access off" and 0 unread. Invalidate it to refresh (on app resume).
final messagesCardStateProvider =
    FutureProvider.autoDispose<MessagesCardState>((ref) async {
  final bridge = ref.read(nativeBridgeServiceProvider);
  var accessOn = false;
  var unread = 0;
  try {
    final access = await bridge.getNotificationAccessState();
    accessOn = access?.granted ?? false;
  } catch (e) {
    debugPrint('getNotificationAccessState failed: ${e.runtimeType}');
  }
  if (!accessOn) return MessagesCardState.off;
  try {
    final list = await bridge.listMessages();
    unread = list.where((m) => m.unread).length;
  } catch (e) {
    debugPrint('listMessages failed: ${e.runtimeType}');
  }
  return MessagesCardState(accessOn: accessOn, unread: unread);
});
