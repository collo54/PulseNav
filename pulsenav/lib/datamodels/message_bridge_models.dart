import '../core/app_constants.dart';
import 'contact_entry.dart';

/// Result of `getNotificationAccessState`: `{granted: bool, connected: bool}`.
class NotificationAccessState {
  const NotificationAccessState({required this.granted, required this.connected});

  final bool granted;
  final bool connected;

  /// Strict: null unless both fields are bools. Never throws.
  static NotificationAccessState? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final granted = raw['granted'];
      final connected = raw['connected'];
      if (granted is! bool || connected is! bool) return null;
      return NotificationAccessState(granted: granted, connected: connected);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is NotificationAccessState &&
      other.granted == granted &&
      other.connected == connected;

  @override
  int get hashCode => Object.hash(granted, connected);

  @override
  String toString() =>
      'NotificationAccessState(granted: $granted, connected: $connected)';
}

/// One Messaging_Allow_List entry: `{package, label, enabled}`.
class AllowedApp {
  const AllowedApp({
    required this.package,
    required this.label,
    required this.enabled,
  });

  final String package;
  final String label;
  final bool enabled;

  static AllowedApp? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final package = raw['package'];
      final label = raw['label'];
      final enabled = raw['enabled'];
      if (package is! String || package.isEmpty) return null;
      if (label is! String) return null;
      if (enabled is! bool) return null;
      return AllowedApp(package: package, label: label, enabled: enabled);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> toJson() =>
      {'package': package, 'label': label, 'enabled': enabled};

  @override
  bool operator ==(Object other) =>
      other is AllowedApp &&
      other.package == package &&
      other.label == label &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(package, label, enabled);

  @override
  String toString() => 'AllowedApp(${toJson()})';
}

/// Result of `summarizeMessage`: `{summary: String?, route: on_device|cloud}`.
/// A null [summary] means no summary is available (a normal outcome).
class MessageSummary {
  const MessageSummary({required this.summary, required this.route});

  final String? summary;
  final String route;

  /// Strict: null unless `summary` is a String or null and `route` is one of
  /// the two known values. Never throws.
  static MessageSummary? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final summary = raw['summary'];
      final route = raw['route'];
      if (summary != null && summary is! String) return null;
      if (route != kRouteOnDevice && route != kRouteCloud) {
        // An unknown id replies `{summary: null}` without a route.
        if (summary == null && route == null) {
          return const MessageSummary(summary: null, route: kRouteOnDevice);
        }
        return null;
      }
      return MessageSummary(summary: summary as String?, route: route as String);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is MessageSummary && other.summary == summary && other.route == route;

  @override
  int get hashCode => Object.hash(summary, route);

  @override
  String toString() => 'MessageSummary(route: $route)';
}

/// One message-reader event of the telemetry EventChannel. Events carry no
/// message body, summary, number or name (requirement 14.2).
sealed class MessageEvent {
  const MessageEvent();

  /// Strict: null for anything that is not a well-formed `messagePosted`,
  /// `messageRemoved` or `listenerState` event. Never throws.
  static MessageEvent? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      switch (raw['type']) {
        case kEventMessagePosted:
          final id = raw['id'];
          final appPackage = raw['appPackage'];
          final canReply = raw['canReply'];
          final arrivedAtMs = raw['arrivedAtMs'];
          if (id is! String || id.isEmpty || id.length > 64) return null;
          if (appPackage is! String) return null;
          if (canReply is! bool) return null;
          if (arrivedAtMs is! int || arrivedAtMs < 0) return null;
          return MessagePosted(
            id: id,
            appPackage: appPackage,
            canReply: canReply,
            arrivedAtMs: arrivedAtMs,
          );
        case kEventMessageRemoved:
          final id = raw['id'];
          if (id is! String || id.isEmpty || id.length > 64) return null;
          return MessageRemoved(id: id);
        case kEventListenerState:
          final connected = raw['connected'];
          if (connected is! bool) return null;
          return ListenerStateChanged(connected: connected);
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }
}

class MessagePosted extends MessageEvent {
  const MessagePosted({
    required this.id,
    required this.appPackage,
    required this.canReply,
    required this.arrivedAtMs,
  });

  final String id;
  final String appPackage;
  final bool canReply;
  final int arrivedAtMs;

  @override
  bool operator ==(Object other) =>
      other is MessagePosted &&
      other.id == id &&
      other.appPackage == appPackage &&
      other.canReply == canReply &&
      other.arrivedAtMs == arrivedAtMs;

  @override
  int get hashCode => Object.hash(id, appPackage, canReply, arrivedAtMs);

  @override
  String toString() => 'MessagePosted(id: $id, canReply: $canReply)';
}

class MessageRemoved extends MessageEvent {
  const MessageRemoved({required this.id});

  final String id;

  @override
  bool operator ==(Object other) => other is MessageRemoved && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'MessageRemoved(id: $id)';
}

class ListenerStateChanged extends MessageEvent {
  const ListenerStateChanged({required this.connected});

  final bool connected;

  @override
  bool operator ==(Object other) =>
      other is ListenerStateChanged && other.connected == connected;

  @override
  int get hashCode => connected.hashCode;

  @override
  String toString() => 'ListenerStateChanged(connected: $connected)';
}

/// Result of `sendReply`. `handed` means only that the messenger received the
/// request, never that the reply was delivered (requirement 10.4).
enum SendReplyResult {
  handed,
  noReplyAction,
  expired,
  duplicate,
  failed;

  /// Malformed or unknown replies map to [failed]. Never throws.
  static SendReplyResult parse(Object? raw) {
    try {
      if (raw is! Map) return failed;
      return switch (raw['result']) {
        kResultHanded => handed,
        kResultNoReplyAction => noReplyAction,
        kResultExpired => expired,
        kResultDuplicate => duplicate,
        _ => failed,
      };
    } catch (_) {
      return failed;
    }
  }
}

/// Result of `launchSmsCompose` and `shareText`. `noNumber` only occurs for
/// `launchSmsCompose`.
enum HandOffResult {
  launched,
  noNumber,
  noApp,
  duplicate,
  failed;

  /// Malformed or unknown replies map to [failed]. Never throws.
  static HandOffResult parse(Object? raw) {
    try {
      if (raw is! Map) return failed;
      return switch (raw['result']) {
        kResultLaunched => launched,
        kResultNoNumber => noNumber,
        kResultNoApp => noApp,
        kResultDuplicate => duplicate,
        _ => failed,
      };
    } catch (_) {
      return failed;
    }
  }
}

/// `recipient.kind` of `launchSmsCompose`.
enum SmsRecipientKind {
  messageId(kRecipientKindMessageId),
  contactToken(kRecipientKindContactToken),
  contactEntry(kRecipientKindContactEntry);

  const SmsRecipientKind(this.wire);

  /// The string sent over the bridge.
  final String wire;
}

/// Recipient reference of `launchSmsCompose`: a kind and an opaque value of
/// 1 to 64 characters. It never holds a phone number.
class SmsRecipient {
  const SmsRecipient(this.kind, this.value);

  final SmsRecipientKind kind;
  final String value;

  @override
  bool operator ==(Object other) =>
      other is SmsRecipient && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);

  @override
  String toString() => 'SmsRecipient(${kind.name})';
}

/// Result of `getContactPermissionState`: `{granted: bool, blocked: bool}`.
class ContactPermissionState {
  const ContactPermissionState({required this.granted, required this.blocked});

  final bool granted;
  final bool blocked;

  /// Strict: null unless both fields are bools. Never throws.
  static ContactPermissionState? tryParse(Object? raw) {
    try {
      if (raw is! Map) return null;
      final granted = raw['granted'];
      final blocked = raw['blocked'];
      if (granted is! bool || blocked is! bool) return null;
      return ContactPermissionState(granted: granted, blocked: blocked);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ContactPermissionState &&
      other.granted == granted &&
      other.blocked == blocked;

  @override
  int get hashCode => Object.hash(granted, blocked);

  @override
  String toString() =>
      'ContactPermissionState(granted: $granted, blocked: $blocked)';
}

/// Result of `requestContactPermission`.
enum ContactPermissionResult {
  granted,
  denied,
  blocked;

  /// Malformed or unknown replies map to [denied]. Never throws.
  static ContactPermissionResult parse(Object? raw) {
    try {
      if (raw is! Map) return denied;
      return switch (raw['result']) {
        kResultGranted => granted,
        kResultBlocked => blocked,
        _ => denied,
      };
    } catch (_) {
      return denied;
    }
  }
}

/// Outcome of `pickContact`.
enum PickContactOutcome { picked, cancelled, failed }

/// Result of `pickContact`. [token] and [displayName] are set only for
/// [PickContactOutcome.picked]. The phone number never reaches Dart.
class PickContactResult {
  const PickContactResult._(this.outcome, this.token, this.displayName);

  const PickContactResult.picked(String token, String displayName)
      : this._(PickContactOutcome.picked, token, displayName);

  static const PickContactResult cancelled =
      PickContactResult._(PickContactOutcome.cancelled, null, null);
  static const PickContactResult failed =
      PickContactResult._(PickContactOutcome.failed, null, null);

  final PickContactOutcome outcome;
  final String? token;
  final String? displayName;

  /// Malformed or unknown replies map to [failed]. A `picked` reply needs a
  /// token of 1 to 64 characters and a String name. Never throws.
  static PickContactResult parse(Object? raw) {
    try {
      if (raw is! Map) return failed;
      switch (raw['result']) {
        case kResultPicked:
          final token = raw['token'];
          final name = raw['displayName'];
          if (token is! String || token.isEmpty || token.length > 64) {
            return failed;
          }
          if (name is! String) return failed;
          return PickContactResult.picked(token, name);
        case kResultCancelled:
          return cancelled;
        default:
          return failed;
      }
    } catch (_) {
      return failed;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PickContactResult &&
      other.outcome == outcome &&
      other.token == token &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(outcome, token, displayName);

  @override
  String toString() => 'PickContactResult(${outcome.name})';
}

/// `status` of a `listContactPage` result.
enum ContactPageStatus { ok, noPermission, failed }

/// Result of `listContactPage`: `{status, total, pageCount, entries}`.
class ContactPage {
  const ContactPage({
    required this.status,
    required this.total,
    required this.pageCount,
    required this.entries,
  });

  /// The reply for a malformed result.
  static const ContactPage failed = ContactPage(
      status: ContactPageStatus.failed, total: 0, pageCount: 0, entries: []);

  final ContactPageStatus status;
  final int total;
  final int pageCount;
  final List<ContactEntry> entries; // at most 4

  /// Malformed replies map to [failed]. Entries of a non-ok status are
  /// dropped. Never throws.
  static ContactPage parse(Object? raw) {
    try {
      if (raw is! Map) return failed;
      final status = switch (raw['status']) {
        kStatusOk => ContactPageStatus.ok,
        kStatusNoPermission => ContactPageStatus.noPermission,
        kStatusFailed => ContactPageStatus.failed,
        _ => null,
      };
      if (status == null) return failed;
      if (status != ContactPageStatus.ok) {
        return ContactPage(
            status: status, total: 0, pageCount: 0, entries: const []);
      }
      final total = raw['total'];
      final pageCount = raw['pageCount'];
      final list = raw['entries'];
      if (total is! int || total < 0) return failed;
      if (pageCount is! int || pageCount < 0) return failed;
      if (list is! List || list.length > 4) return failed;
      final entries = <ContactEntry>[];
      for (final item in list) {
        final e = ContactEntry.tryParse(item);
        if (e == null) return failed;
        entries.add(e);
      }
      return ContactPage(
        status: status,
        total: total,
        pageCount: pageCount,
        entries: List.unmodifiable(entries),
      );
    } catch (_) {
      return failed;
    }
  }

  @override
  String toString() =>
      'ContactPage(${status.name}, total: $total, pageCount: $pageCount, '
      'entries: ${entries.length})';
}
