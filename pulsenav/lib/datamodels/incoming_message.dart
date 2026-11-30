/// One entry of the `listMessages` result. It has no body field: the body is
/// fetched separately with `getMessageText` (requirement 5.10).
class IncomingMessage {
  final String id; // 1..64 characters
  final String appPackage;
  final String appLabel;
  final String sender;
  final int arrivedAtMs; // >= 0
  final bool unread;
  final bool canReply;

  const IncomingMessage({
    required this.id,
    required this.appPackage,
    required this.appLabel,
    required this.sender,
    required this.arrivedAtMs,
    required this.unread,
    required this.canReply,
  });

  /// Strict: null unless every field is present with the right type, `id` has
  /// 1 to 64 characters and `arrivedAtMs` is an int >= 0. Never throws.
  static IncomingMessage? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final id = raw['id'];
      final appPackage = raw['appPackage'];
      final appLabel = raw['appLabel'];
      final sender = raw['sender'];
      final arrivedAtMs = raw['arrivedAtMs'];
      final unread = raw['unread'];
      final canReply = raw['canReply'];
      if (id is! String || id.isEmpty || id.length > 64) return null;
      if (appPackage is! String) return null;
      if (appLabel is! String) return null;
      if (sender is! String) return null;
      if (arrivedAtMs is! int || arrivedAtMs < 0) return null;
      if (unread is! bool) return null;
      if (canReply is! bool) return null;
      return IncomingMessage(
        id: id,
        appPackage: appPackage,
        appLabel: appLabel,
        sender: sender,
        arrivedAtMs: arrivedAtMs,
        unread: unread,
        canReply: canReply,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'appPackage': appPackage,
        'appLabel': appLabel,
        'sender': sender,
        'arrivedAtMs': arrivedAtMs,
        'unread': unread,
        'canReply': canReply,
      };

  IncomingMessage copyWith({bool? unread}) => IncomingMessage(
        id: id,
        appPackage: appPackage,
        appLabel: appLabel,
        sender: sender,
        arrivedAtMs: arrivedAtMs,
        unread: unread ?? this.unread,
        canReply: canReply,
      );

  @override
  bool operator ==(Object other) =>
      other is IncomingMessage &&
      other.id == id &&
      other.appPackage == appPackage &&
      other.appLabel == appLabel &&
      other.sender == sender &&
      other.arrivedAtMs == arrivedAtMs &&
      other.unread == unread &&
      other.canReply == canReply;

  @override
  int get hashCode => Object.hash(
        id,
        appPackage,
        appLabel,
        sender,
        arrivedAtMs,
        unread,
        canReply,
      );

  @override
  String toString() => 'IncomingMessage(${toJson()})';
}
