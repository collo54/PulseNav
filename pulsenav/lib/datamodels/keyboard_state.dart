import '../core/keyboard_mode.dart';
import '../core/keyboard_pager.dart';
import '../core/keyboard_volume_action.dart';
import '../core/message_buffer.dart';
import '../core/contact_volume_action.dart';
import '../core/destination_volume_action.dart';
import 'contact_entry.dart';
import 'destination_option.dart';
import 'incoming_message.dart';
import 'route_event.dart';

/// Immutable state of the Tactile Keyboard screen.
class KeyboardState {
  const KeyboardState({
    this.page = 1,
    this.mode = KeyboardMode.compose,
    this.buffer = const MessageBuffer.empty(),
    this.formattedMessage,
    this.lastRoute,
    this.pressedQuadrant,
    this.showScreenOpen = false,
    this.replyTarget,
    this.destinationOptions = const [],
    this.currentOptionIndex = 0,
    this.confirmationId = 0,
    this.sendAttemptRunning = false,
    this.contactPage = 1,
    this.contactEntries = const [],
    this.contactTotal = 0,
    this.contactPageCount = 0,
    this.contactLoading = false,
    this.contactNotice,
  });

  final int page; // 1..11
  final KeyboardMode mode;
  final MessageBuffer buffer;

  /// Set only in Review.
  final String? formattedMessage;

  /// Null until a Format_Request completes. [RouteKind.deterministicFallback]
  /// stands for the "Raw" chip.
  final RouteKind? lastRoute;

  /// 0..3 while a quadrant is pressed (outline), else null.
  final int? pressedQuadrant;
  final bool showScreenOpen;

  /// The Reply_Target: preset by the reader, or resolved when Destination_Mode
  /// starts (newest message with can-reply true). Null when none exists.
  final IncomingMessage? replyTarget;

  /// Available Destination_Options, in fixed order. Empty outside
  /// Destination_Mode.
  final List<DestinationOption> destinationOptions;

  /// Index into [destinationOptions], always within its range while the list
  /// is non-empty (requirement 9.20).
  final int currentOptionIndex;

  /// Incremented once per selected option, never reset (requirement 9.15).
  final int confirmationId;

  /// True from a Send_Attempt effect until [SendAttemptFinished].
  final bool sendAttemptRunning;

  /// Contact_Page_Mode: the visible page (1-based), its entries (at most 4),
  /// and the size of the whole list. Empty outside Contact_Page_Mode.
  final int contactPage;
  final List<ContactEntry> contactEntries;
  final int contactTotal;
  final int contactPageCount;

  /// True while the Contact option of Destination_Mode is being resolved
  /// (permission check, first page or picker). All input is ignored then
  /// (requirement 12.1).
  final bool contactLoading;

  /// Visible text of a failed contact selection, shown in Destination_Mode.
  final String? contactNotice;

  /// The current option, or null when there are none.
  DestinationOption? get currentOption =>
      currentOptionIndex >= 0 && currentOptionIndex < destinationOptions.length
          ? destinationOptions[currentOptionIndex]
          : null;

  KeyboardState copyWith({
    int? page,
    KeyboardMode? mode,
    MessageBuffer? buffer,
    String? formattedMessage,
    bool clearFormattedMessage = false,
    RouteKind? lastRoute,
    bool clearLastRoute = false,
    int? pressedQuadrant,
    bool clearPressedQuadrant = false,
    bool? showScreenOpen,
    IncomingMessage? replyTarget,
    bool clearReplyTarget = false,
    List<DestinationOption>? destinationOptions,
    int? currentOptionIndex,
    int? confirmationId,
    bool? sendAttemptRunning,
    int? contactPage,
    List<ContactEntry>? contactEntries,
    int? contactTotal,
    int? contactPageCount,
    bool? contactLoading,
    String? contactNotice,
    bool clearContactNotice = false,
  }) {
    return KeyboardState(
      contactPage: contactPage ?? this.contactPage,
      contactEntries: contactEntries ?? this.contactEntries,
      contactTotal: contactTotal ?? this.contactTotal,
      contactPageCount: contactPageCount ?? this.contactPageCount,
      contactLoading: contactLoading ?? this.contactLoading,
      contactNotice:
          clearContactNotice ? null : (contactNotice ?? this.contactNotice),
      replyTarget: clearReplyTarget ? null : (replyTarget ?? this.replyTarget),
      destinationOptions: destinationOptions ?? this.destinationOptions,
      currentOptionIndex: currentOptionIndex ?? this.currentOptionIndex,
      confirmationId: confirmationId ?? this.confirmationId,
      sendAttemptRunning: sendAttemptRunning ?? this.sendAttemptRunning,
      page: page ?? this.page,
      mode: mode ?? this.mode,
      buffer: buffer ?? this.buffer,
      formattedMessage: clearFormattedMessage
          ? null
          : (formattedMessage ?? this.formattedMessage),
      lastRoute: clearLastRoute ? null : (lastRoute ?? this.lastRoute),
      pressedQuadrant: clearPressedQuadrant
          ? null
          : (pressedQuadrant ?? this.pressedQuadrant),
      showScreenOpen: showScreenOpen ?? this.showScreenOpen,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KeyboardState &&
      other.page == page &&
      other.mode == mode &&
      other.buffer == buffer &&
      other.formattedMessage == formattedMessage &&
      other.lastRoute == lastRoute &&
      other.pressedQuadrant == pressedQuadrant &&
      other.showScreenOpen == showScreenOpen &&
      other.replyTarget == replyTarget &&
      _sameOptions(other.destinationOptions, destinationOptions) &&
      other.currentOptionIndex == currentOptionIndex &&
      other.confirmationId == confirmationId &&
      other.sendAttemptRunning == sendAttemptRunning &&
      other.contactPage == contactPage &&
      _sameEntries(other.contactEntries, contactEntries) &&
      other.contactTotal == contactTotal &&
      other.contactPageCount == contactPageCount &&
      other.contactLoading == contactLoading &&
      other.contactNotice == contactNotice;

  @override
  int get hashCode => Object.hash(
        page,
        mode,
        buffer,
        formattedMessage,
        lastRoute,
        pressedQuadrant,
        showScreenOpen,
        replyTarget,
        Object.hashAll(destinationOptions),
        currentOptionIndex,
        confirmationId,
        sendAttemptRunning,
        contactPage,
        Object.hashAll(contactEntries),
        contactTotal,
        contactPageCount,
        contactLoading,
        contactNotice,
      );

  static bool _sameEntries(List<ContactEntry> a, List<ContactEntry> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameOptions(List<DestinationOption> a, List<DestinationOption> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

// ---------------------------------------------------------------- events

sealed class KeyboardEvent {
  const KeyboardEvent();
}

/// Single tap on a quadrant (0..3) after the double-tap window expired.
class ExploreTap extends KeyboardEvent {
  const ExploreTap(this.quadrant);
  final int quadrant;
}

/// Double tap on a quadrant (0..3).
class CommitTap extends KeyboardEvent {
  const CommitTap(this.quadrant);
  final int quadrant;
}

class EmptyQuadrantTap extends KeyboardEvent {
  const EmptyQuadrantTap();
}

class DeleteSwipe extends KeyboardEvent {
  const DeleteSwipe();
}

class ClearTwoFingerTap extends KeyboardEvent {
  const ClearTwoFingerTap();
}

class LongPressAccepted extends KeyboardEvent {
  const LongPressAccepted();
}

/// A volume key that [KeyboardVolumeAction.decide] already evaluated.
class VolumeKeyAccepted extends KeyboardEvent {
  const VolumeKeyAccepted(this.kind);
  final KeyboardVolumeActionKind kind;
}

/// Input that must play busyBuzz() once in Formatting (design: notifier
/// `onBusyInput`, used for volume keys with repeatCount 0).
class BusyInput extends KeyboardEvent {
  const BusyInput();
}

class FormatSucceeded extends KeyboardEvent {
  const FormatSucceeded(this.sanitized, this.route);
  final String sanitized;
  final RouteKind route;
}

class FormatFailedOrOffline extends KeyboardEvent {
  const FormatFailedOrOffline();
}

class ReviewConfirm extends KeyboardEvent {
  const ReviewConfirm();
}

class ReviewDiscard extends KeyboardEvent {
  const ReviewDiscard();
}

class ReviewReplayTap extends KeyboardEvent {
  const ReviewReplayTap();
}

/// The Show_Screen was closed: fresh Compose state (navigation diagram).
class ShowScreenClosed extends KeyboardEvent {
  const ShowScreenClosed();
}

/// Long press accepted in Review (requirement 9.2). [messages] is the
/// reader's list, newest first; it is used only when the state has no preset
/// Reply_Target. [senderNumberAvailable] says whether the sender's phone
/// number can be derived (requirement 11.2); null means never.
class DestinationLongPressAccepted extends KeyboardEvent {
  const DestinationLongPressAccepted({
    this.messages = const [],
    this.senderNumberAvailable,
  });
  final List<IncomingMessage> messages;
  final bool Function(IncomingMessage message)? senderNumberAvailable;
}

/// A volume key that [DestinationVolumeAction.decide] already evaluated.
class DestinationVolumeKeyAccepted extends KeyboardEvent {
  const DestinationVolumeKeyAccepted(this.kind);
  final DestinationVolumeActionKind kind;
}

/// Single tap in Destination_Mode: replay the Destination_Label.
class DestinationReplayTap extends KeyboardEvent {
  const DestinationReplayTap();
}

/// Double tap in Destination_Mode: select the current option.
class DestinationDoubleTap extends KeyboardEvent {
  const DestinationDoubleTap();
}

class DestinationSwipeLeft extends KeyboardEvent {
  const DestinationSwipeLeft();
}

/// The Send_Attempt ended without leaving Destination_Mode. With
/// [removeOption] the option is dropped for the rest of the session
/// (requirement 10.6) and the first remaining option becomes current.
class SendAttemptFinished extends KeyboardEvent {
  const SendAttemptFinished({this.removeOption});
  final DestinationOptionKind? removeOption;
}

/// `sendReply` returned `handed` (requirement 10.3): back to Compose on page 1
/// with an empty buffer and no Formatted_Message.
class ReplyHanded extends KeyboardEvent {
  const ReplyHanded();
}

/// The app returned to the foreground after a hand-off that returned
/// `launched` (requirement 11.13): back to Review, message unchanged.
class HandOffReturned extends KeyboardEvent {
  const HandOffReturned();
}

/// A volume key that [ContactVolumeAction.decide] already evaluated.
class ContactVolumeKeyAccepted extends KeyboardEvent {
  const ContactVolumeKeyAccepted(this.kind);
  final ContactVolumeActionKind kind;
}

/// Single tap on a quadrant (0..3) in Contact_Page_Mode.
class ContactTap extends KeyboardEvent {
  const ContactTap(this.quadrant);
  final int quadrant;
}

/// Double tap on a quadrant (0..3) in Contact_Page_Mode.
class ContactDoubleTap extends KeyboardEvent {
  const ContactDoubleTap(this.quadrant);
  final int quadrant;
}

class ContactEmptyQuadrantTap extends KeyboardEvent {
  const ContactEmptyQuadrantTap();
}

class ContactSwipeLeft extends KeyboardEvent {
  const ContactSwipeLeft();
}

/// `listContactPage` returned `ok`. From Destination_Mode this enters
/// Contact_Page_Mode on [page] (1); in Contact_Page_Mode it replaces the
/// visible page when [page] is still the current one.
class ContactPageLoaded extends KeyboardEvent {
  const ContactPageLoaded({
    required this.page,
    required this.entries,
    required this.total,
    required this.pageCount,
  });
  final int page;
  final List<ContactEntry> entries;
  final int total;
  final int pageCount;
}

enum ContactFailure { unreadable, empty }

/// The contact list could not be read or holds no entry (requirements 12.20,
/// 12.21). Ends the selection in Destination_Mode.
class ContactPageFailed extends KeyboardEvent {
  const ContactPageFailed(this.failure);
  final ContactFailure failure;
}

/// READ_CONTACTS was revoked while Contact_Page_Mode is open (requirement
/// 12.22).
class ContactRevoked extends KeyboardEvent {
  const ContactRevoked();
}

/// The contact lookup ended and the selection goes on as a hand-off (the
/// picker path): input is no longer ignored, but the Send_Attempt still runs.
class ContactLoadingEnded extends KeyboardEvent {
  const ContactLoadingEnded();
}

// --------------------------------------------------------------- effects

enum KeyboardCue {
  pageNumberReady,
  scrollTick,
  limitPulse,
  committed,
  deleted,
  cleared,
  formattedReady,
  sentShown,
  offlineFallback,
  emptyBuffer,
  busyBuzz,

  /// Message_Cues (incoming-message-reader requirement 8).
  destinationOpened,
  actionFailed,
  replySent,
  handoffLaunched,
  handoffReturned,
}

sealed class KeyboardEffect {
  const KeyboardEffect();
}

class PlayCue extends KeyboardEffect {
  const PlayCue(this.cue);
  final KeyboardCue cue;
  @override
  bool operator ==(Object other) => other is PlayCue && other.cue == cue;
  @override
  int get hashCode => cue.hashCode;
}

class StopHaptics extends KeyboardEffect {
  const StopHaptics();
  @override
  bool operator ==(Object other) => other is StopHaptics;
  @override
  int get hashCode => 0;
}

/// Start exactly one Format_Request with [text] (the buffer text).
class StartFormatRequest extends KeyboardEffect {
  const StartFormatRequest(this.text);
  final String text;
  @override
  bool operator ==(Object other) =>
      other is StartFormatRequest && other.text == text;
  @override
  int get hashCode => text.hashCode;
}

/// Pulse [text] as Morse. With [afterCue] it starts one inter-letter gap
/// after the preceding cue ends (requirement 9.9).
class PulseMorse extends KeyboardEffect {
  const PulseMorse(this.text, {this.afterCue = false, this.afterCueOf});
  final String text;
  final bool afterCue;

  /// The cue that [afterCue] waits for. Null means formattedReady.
  final KeyboardCue? afterCueOf;
  @override
  bool operator ==(Object other) =>
      other is PulseMorse &&
      other.text == text &&
      other.afterCue == afterCue &&
      other.afterCueOf == afterCueOf;
  @override
  int get hashCode => Object.hash(text, afterCue, afterCueOf);
}

/// Start exactly one Send_Attempt for [option] (requirement 9.15). The
/// Confirmation_Id is already incremented in the new state.
class StartSendAttempt extends KeyboardEffect {
  const StartSendAttempt({
    required this.option,
    required this.confirmationId,
    required this.messageId,
    required this.text,
  });
  final DestinationOptionKind option;
  final int confirmationId;

  /// Message_Id of the Reply_Target, or null when there is none.
  final String? messageId;

  /// The Formatted_Message to send.
  final String text;
  @override
  bool operator ==(Object other) =>
      other is StartSendAttempt &&
      other.option == option &&
      other.confirmationId == confirmationId &&
      other.messageId == messageId &&
      other.text == text;
  @override
  int get hashCode => Object.hash(option, confirmationId, messageId, text);
}

/// Pulse [text] as Morse one inter-letter gap from now (requirement 12.12).
class PulseMorseAfterGap extends KeyboardEffect {
  const PulseMorseAfterGap(this.text);
  final String text;
  @override
  bool operator ==(Object other) =>
      other is PulseMorseAfterGap && other.text == text;
  @override
  int get hashCode => text.hashCode ^ 0x5a;
}

/// Load [page] (1-based) of the contact list.
class LoadContactPage extends KeyboardEffect {
  const LoadContactPage(this.page);
  final int page;
  @override
  bool operator ==(Object other) =>
      other is LoadContactPage && other.page == page;
  @override
  int get hashCode => page ^ 0x3c;
}

/// Start exactly one `launchSmsCompose` for a contact entry (requirement
/// 12.16). The Confirmation_Id is already incremented in the new state.
class StartContactSend extends KeyboardEffect {
  const StartContactSend({
    required this.token,
    required this.confirmationId,
    required this.text,
  });
  final String token;
  final int confirmationId;
  final String text;
  @override
  bool operator ==(Object other) =>
      other is StartContactSend &&
      other.token == token &&
      other.confirmationId == confirmationId &&
      other.text == text;
  @override
  int get hashCode => Object.hash(token, confirmationId, text);
}

/// Drop the Kotlin-side contact list (requirement 12.26).
class ClearContactList extends KeyboardEffect {
  const ClearContactList();
  @override
  bool operator ==(Object other) => other is ClearContactList;
  @override
  int get hashCode => 4;
}

class Announce extends KeyboardEffect {
  const Announce(this.message);
  final String message;
  @override
  bool operator ==(Object other) =>
      other is Announce && other.message == message;
  @override
  int get hashCode => message.hashCode;
}

/// (Re)start the Quick_Scroll_Debounce timer.
class RestartPageDebounce extends KeyboardEffect {
  const RestartPageDebounce();
  @override
  bool operator ==(Object other) => other is RestartPageDebounce;
  @override
  int get hashCode => 1;
}

/// Cancel a pending page number playback (requirement 5.6).
class CancelPageDebounce extends KeyboardEffect {
  const CancelPageDebounce();
  @override
  bool operator ==(Object other) => other is CancelPageDebounce;
  @override
  int get hashCode => 2;
}

class OpenShowScreen extends KeyboardEffect {
  const OpenShowScreen();
  @override
  bool operator ==(Object other) => other is OpenShowScreen;
  @override
  int get hashCode => 3;
}

typedef KeyboardTransition = (KeyboardState, List<KeyboardEffect>);

// --------------------------------------------------------------- reducer

abstract final class KeyboardReducer {
  static const String announceFormatted = 'Formatted message ready';
  static const String announceRaw = 'Formatting unavailable, raw message ready';

  /// Pure transition function following the design's transition table.
  static KeyboardTransition reduce(KeyboardState state, KeyboardEvent event) {
    if (event is ShowScreenClosed) {
      return (const KeyboardState(), const []);
    }
    // While the Show_Screen is open nothing else changes (4.13, 10.8).
    if (state.showScreenOpen) return _noop(state);

    return switch (state.mode) {
      KeyboardMode.compose => _compose(state, event),
      KeyboardMode.formatting => _formatting(state, event),
      KeyboardMode.review => _review(state, event),
      KeyboardMode.destination => _destination(state, event),
      KeyboardMode.contactPage => _contactPage(state, event),
    };
  }

  static KeyboardTransition _noop(KeyboardState s) => (s, const []);

  // ------------------------------------------------------------- Compose

  static KeyboardTransition _compose(KeyboardState s, KeyboardEvent e) {
    switch (e) {
      case ExploreTap(:final quadrant):
        final ch = _char(s, quadrant);
        if (ch.isEmpty) return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        return (s, [const StopHaptics(), PulseMorse(ch)]);
      case CommitTap(:final quadrant):
        final ch = _char(s, quadrant);
        if (ch.isEmpty) return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        if (s.buffer.isFull) {
          return (
            s,
            const [StopHaptics(), PlayCue(KeyboardCue.limitPulse)],
          );
        }
        return (
          s.copyWith(buffer: s.buffer.commit(ch)),
          const [StopHaptics(), PlayCue(KeyboardCue.committed)],
        );
      case EmptyQuadrantTap():
        return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
      case DeleteSwipe():
        if (s.buffer.isEmpty) {
          return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        }
        return (
          s.copyWith(buffer: s.buffer.deleteLast()),
          const [PlayCue(KeyboardCue.deleted)],
        );
      case ClearTwoFingerTap():
        if (s.buffer.isEmpty) {
          return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        }
        return (
          s.copyWith(buffer: s.buffer.clear()),
          const [PlayCue(KeyboardCue.cleared)],
        );
      case VolumeKeyAccepted(:final kind):
        return _page(s, kind);
      case LongPressAccepted():
        if (s.buffer.isEmpty) {
          return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        }
        return (
          s.copyWith(
            mode: KeyboardMode.formatting,
            clearPressedQuadrant: true,
          ),
          [
            const StopHaptics(),
            const CancelPageDebounce(),
            StartFormatRequest(s.buffer.text),
          ],
        );
      // Events that only apply in other modes.
      case BusyInput():
      case FormatSucceeded():
      case FormatFailedOrOffline():
      case ReviewConfirm():
      case ReviewDiscard():
      case ReviewReplayTap():
      case ShowScreenClosed():
      case DestinationLongPressAccepted():
      case DestinationVolumeKeyAccepted():
      case DestinationReplayTap():
      case DestinationDoubleTap():
      case DestinationSwipeLeft():
      case SendAttemptFinished():
      case ReplyHanded():
      case HandOffReturned():
      case ContactVolumeKeyAccepted():
      case ContactTap():
      case ContactDoubleTap():
      case ContactEmptyQuadrantTap():
      case ContactSwipeLeft():
      case ContactPageLoaded():
      case ContactPageFailed():
      case ContactRevoked():
      case ContactLoadingEnded():
        return _noop(s);
    }
  }

  static KeyboardTransition _page(KeyboardState s, KeyboardVolumeActionKind k) {
    final (int next, PageStepResult result) = switch (k) {
      KeyboardVolumeActionKind.pageNext => KeyboardPager.next(s.page),
      KeyboardVolumeActionKind.pagePrevious => KeyboardPager.previous(s.page),
      KeyboardVolumeActionKind.ignore => (s.page, PageStepResult.limit),
    };
    if (k == KeyboardVolumeActionKind.ignore) return _noop(s);
    return (
      s.copyWith(page: next),
      [
        const StopHaptics(),
        PlayCue(result == PageStepResult.changed
            ? KeyboardCue.scrollTick
            : KeyboardCue.limitPulse),
        const RestartPageDebounce(),
      ],
    );
  }

  static String _char(KeyboardState s, int quadrant) {
    final page = KeyboardPager.pageAt(s.page);
    if (page == null || quadrant < 0 || quadrant > 3) return '';
    return page.quadrants[quadrant];
  }

  // ---------------------------------------------------------- Formatting

  static KeyboardTransition _formatting(KeyboardState s, KeyboardEvent e) {
    switch (e) {
      case FormatSucceeded(:final sanitized, :final route):
        return (
          s.copyWith(
            mode: KeyboardMode.review,
            formattedMessage: sanitized,
            lastRoute: route,
          ),
          [
            const PlayCue(KeyboardCue.formattedReady),
            PulseMorse(sanitized, afterCue: true),
            const Announce(announceFormatted),
          ],
        );
      case FormatFailedOrOffline():
        // No automatic Morse of the raw text (9.15).
        return (
          s.copyWith(
            mode: KeyboardMode.review,
            formattedMessage: s.buffer.text,
            lastRoute: RouteKind.deterministicFallback,
          ),
          const [
            PlayCue(KeyboardCue.offlineFallback),
            Announce(announceRaw),
          ],
        );
      case VolumeKeyAccepted(:final kind):
        // The notifier filters repeatCount > 0 / otherKeyDown to Ignore,
        // which plays nothing (9.4).
        if (kind == KeyboardVolumeActionKind.ignore) return _noop(s);
        return (s, const [PlayCue(KeyboardCue.busyBuzz)]);
      case ExploreTap():
      case CommitTap():
      case EmptyQuadrantTap():
      case DeleteSwipe():
      case ClearTwoFingerTap():
      case LongPressAccepted():
      case BusyInput():
        return (s, const [PlayCue(KeyboardCue.busyBuzz)]);
      case ReviewConfirm():
      case ReviewDiscard():
      case ReviewReplayTap():
      case ShowScreenClosed():
      case DestinationLongPressAccepted():
      case DestinationVolumeKeyAccepted():
      case DestinationReplayTap():
      case DestinationDoubleTap():
      case DestinationSwipeLeft():
      case SendAttemptFinished():
      case ReplyHanded():
      case HandOffReturned():
      case ContactVolumeKeyAccepted():
      case ContactTap():
      case ContactDoubleTap():
      case ContactEmptyQuadrantTap():
      case ContactSwipeLeft():
      case ContactPageLoaded():
      case ContactPageFailed():
      case ContactRevoked():
      case ContactLoadingEnded():
        return _noop(s);
    }
  }

  // -------------------------------------------------------------- Review

  static KeyboardTransition _review(KeyboardState s, KeyboardEvent e) {
    switch (e) {
      case ReviewConfirm():
        return (
          s.copyWith(showScreenOpen: true),
          const [
            StopHaptics(),
            PlayCue(KeyboardCue.sentShown),
            OpenShowScreen(),
          ],
        );
      case ReviewDiscard():
        return (
          s.copyWith(
            mode: KeyboardMode.compose,
            clearFormattedMessage: true,
            clearLastRoute: true,
          ),
          const [StopHaptics(), PlayCue(KeyboardCue.deleted)],
        );
      case ReviewReplayTap():
        final text = s.formattedMessage;
        if (text == null || text.isEmpty) return _noop(s);
        return (s, [PulseMorse(text)]);
      // Ignore rules (10.5): no cue, no state change, no request.
      case ExploreTap():
      case CommitTap():
      case EmptyQuadrantTap():
      case DeleteSwipe():
      case ClearTwoFingerTap():
      case LongPressAccepted():
      case VolumeKeyAccepted():
      case BusyInput():
      case FormatSucceeded():
      case FormatFailedOrOffline():
      case ShowScreenClosed():
      case DestinationVolumeKeyAccepted():
      case DestinationReplayTap():
      case DestinationDoubleTap():
      case DestinationSwipeLeft():
      case SendAttemptFinished():
      case ReplyHanded():
      case HandOffReturned():
      case ContactVolumeKeyAccepted():
      case ContactTap():
      case ContactDoubleTap():
      case ContactEmptyQuadrantTap():
      case ContactSwipeLeft():
      case ContactPageLoaded():
      case ContactPageFailed():
      case ContactRevoked():
      case ContactLoadingEnded():
        return _noop(s);
      case DestinationLongPressAccepted(
          :final messages,
          :final senderNumberAvailable,
        ):
        return _openDestination(s, messages, senderNumberAvailable);
    }
  }

  // --------------------------------------------------------- Destination

  /// Builds the option list by the availability rules (requirement 9.7).
  static List<DestinationOption> buildOptions(IncomingMessage? target,
      {required bool senderNumberAvailable}) {
    final options = <DestinationOption>[];
    if (target != null && target.canReply) {
      options.add(DestinationOption(
        kind: DestinationOptionKind.reply,
        label: DestinationLabel.build(DestinationOptionKind.reply,
            senderName: target.sender),
        name: 'Reply to ${target.sender}',
      ));
    }
    if (target != null && senderNumberAvailable) {
      options.add(DestinationOption(
        kind: DestinationOptionKind.messageSender,
        label: DestinationLabel.build(DestinationOptionKind.messageSender,
            senderName: target.sender),
        name: 'Message ${target.sender}',
      ));
    }
    options.add(DestinationOption(
      kind: DestinationOptionKind.contact,
      label: DestinationLabel.build(DestinationOptionKind.contact),
      name: 'Choose contact',
    ));
    options.add(DestinationOption(
      kind: DestinationOptionKind.share,
      label: DestinationLabel.build(DestinationOptionKind.share),
      name: 'Share',
    ));
    return options;
  }

  static KeyboardTransition _openDestination(
    KeyboardState s,
    List<IncomingMessage> messages,
    bool Function(IncomingMessage)? senderNumberAvailable,
  ) {
    var target = s.replyTarget;
    if (target == null) {
      for (final m in messages) {
        if (m.canReply) {
          target = m;
          break;
        }
      }
    }
    final options = buildOptions(
      target,
      senderNumberAvailable:
          target != null && (senderNumberAvailable?.call(target) ?? false),
    );
    return (
      s.copyWith(
        mode: KeyboardMode.destination,
        replyTarget: target,
        destinationOptions: options,
        currentOptionIndex: 0,
        sendAttemptRunning: false,
        clearPressedQuadrant: true,
      ),
      [
        const StopHaptics(),
        const PlayCue(KeyboardCue.destinationOpened),
        PulseMorse(options.first.label,
            afterCue: true, afterCueOf: KeyboardCue.destinationOpened),
        Announce('Destination, ${options.first.name}'),
      ],
    );
  }

  static KeyboardTransition _destination(KeyboardState s, KeyboardEvent e) {
    KeyboardTransition busyBuzz() =>
        (s, const [PlayCue(KeyboardCue.busyBuzz)]);

    // While the Contact option resolves nothing changes and no cue plays
    // (requirement 12.1).
    if (s.contactLoading &&
        e is! ContactPageLoaded &&
        e is! ContactPageFailed &&
        e is! ContactLoadingEnded &&
        e is! SendAttemptFinished) {
      return _noop(s);
    }

    switch (e) {
      case ContactPageLoaded():
        return _enterContactPage(s, e);
      case ContactPageFailed(:final failure):
        final notice = failure == ContactFailure.empty
            ? noticeNoContacts
            : noticeContactsUnreadable;
        return (
          s.copyWith(
            sendAttemptRunning: false,
            contactLoading: false,
            contactNotice: notice,
          ),
          [
            const StopHaptics(),
            const PlayCue(KeyboardCue.actionFailed),
            Announce(notice),
          ],
        );
      case ContactLoadingEnded():
        return (s.copyWith(contactLoading: false), const []);
      case SendAttemptFinished(:final removeOption):
        if (removeOption == null) {
          return (
            s.copyWith(sendAttemptRunning: false, contactLoading: false),
            const [],
          );
        }
        final remaining = [
          for (final o in s.destinationOptions)
            if (o.kind != removeOption) o,
        ];
        return (
          s.copyWith(
            sendAttemptRunning: false,
            contactLoading: false,
            destinationOptions: remaining,
            currentOptionIndex: 0,
          ),
          [
            if (remaining.isNotEmpty) Announce(remaining.first.name),
          ],
        );
      case ReplyHanded():
        // Compose on page 1, empty buffer. The Confirmation_Id and the
        // Reply_Target stay (requirements 9.15, 10.3).
        final label = s.replyTarget?.appLabel ?? '';
        return (
          KeyboardState(
            replyTarget: s.replyTarget,
            confirmationId: s.confirmationId,
          ),
          [
            const StopHaptics(),
            const CancelPageDebounce(),
            const PlayCue(KeyboardCue.replySent),
            Announce(label.isEmpty
                ? 'Reply handed over'
                : 'Reply handed to $label'),
          ],
        );
      case HandOffReturned():
        // Review with the Formatted_Message unchanged (11.13). Nothing here
        // claims that the message was sent.
        return (
          s.copyWith(
            mode: KeyboardMode.review,
            destinationOptions: const [],
            currentOptionIndex: 0,
            sendAttemptRunning: false,
          ),
          const [
            StopHaptics(),
            PlayCue(KeyboardCue.handoffReturned),
            Announce('Back in PulseNav. Message not sent yet'),
          ],
        );
      // Input while a Send_Attempt runs plays busyBuzz() once (9.17).
      case ExploreTap():
      case CommitTap():
      case EmptyQuadrantTap():
      case DeleteSwipe():
      case ClearTwoFingerTap():
      case LongPressAccepted():
      case BusyInput():
      case DestinationReplayTap():
      case DestinationDoubleTap():
      case DestinationSwipeLeft():
      case DestinationLongPressAccepted():
        if (s.sendAttemptRunning) return busyBuzz();
        return _destinationIdle(s, e);
      case DestinationVolumeKeyAccepted(:final kind):
        if (kind == DestinationVolumeActionKind.ignore) return _noop(s);
        if (s.sendAttemptRunning) return busyBuzz();
        return _destinationIdle(s, e);
      // Review and Compose events, and results from other modes (9.16).
      case VolumeKeyAccepted():
      case FormatSucceeded():
      case FormatFailedOrOffline():
      case ReviewConfirm():
      case ReviewDiscard():
      case ReviewReplayTap():
      case ShowScreenClosed():
      // Contact_Page_Mode events and results that arrive late.
      case ContactVolumeKeyAccepted():
      case ContactTap():
      case ContactDoubleTap():
      case ContactEmptyQuadrantTap():
      case ContactSwipeLeft():
      case ContactRevoked():
        return _noop(s);
    }
  }

  static const String noticeContactsUnreadable = 'Contacts could not be read';
  static const String noticeNoContacts = 'No contacts with phone numbers';

  /// Enters Contact_Page_Mode on page 1 (requirement 12.12). The page number
  /// plays as Morse one inter-letter gap later and no other cue plays.
  static KeyboardTransition _enterContactPage(
      KeyboardState s, ContactPageLoaded e) {
    return (
      s.copyWith(
        mode: KeyboardMode.contactPage,
        contactPage: e.page,
        contactEntries: e.entries,
        contactTotal: e.total,
        contactPageCount: e.pageCount,
        contactLoading: false,
        sendAttemptRunning: false,
        clearContactNotice: true,
        clearPressedQuadrant: true,
      ),
      [
        const StopHaptics(),
        const CancelPageDebounce(),
        PulseMorseAfterGap('${e.page}'),
        Announce('Contacts, page ${e.page} of ${e.pageCount}'),
      ],
    );
  }

  /// Back to Destination_Mode with the contact list cleared.
  static KeyboardState _leaveContactPage(KeyboardState s) => s.copyWith(
        mode: KeyboardMode.destination,
        contactPage: 1,
        contactEntries: const [],
        contactTotal: 0,
        contactPageCount: 0,
        contactLoading: false,
        sendAttemptRunning: false,
      );

  // ------------------------------------------------------- Contact page

  static KeyboardTransition _contactPage(KeyboardState s, KeyboardEvent e) {
    KeyboardTransition busyBuzz() =>
        (s, const [PlayCue(KeyboardCue.busyBuzz)]);
    ContactEntry? entryAt(int q) =>
        q >= 0 && q < s.contactEntries.length ? s.contactEntries[q] : null;
    final KeyboardTransition emptyBuffer =
        (s, const [PlayCue(KeyboardCue.emptyBuffer)]);

    switch (e) {
      case ContactPageLoaded(:final page, :final entries, :final total, :final pageCount):
        if (page != s.contactPage) return _noop(s);
        return (
          s.copyWith(
            contactEntries: entries,
            contactTotal: total,
            contactPageCount: pageCount,
          ),
          const [],
        );
      case ContactPageFailed(:final failure):
        final notice = failure == ContactFailure.empty
            ? noticeNoContacts
            : noticeContactsUnreadable;
        return (
          _leaveContactPage(s).copyWith(contactNotice: notice),
          [
            const StopHaptics(),
            const CancelPageDebounce(),
            const ClearContactList(),
            const PlayCue(KeyboardCue.actionFailed),
            Announce(notice),
          ],
        );
      case ContactRevoked():
        return (
          _leaveContactPage(s),
          const [
            StopHaptics(),
            CancelPageDebounce(),
            ClearContactList(),
            PlayCue(KeyboardCue.actionFailed),
          ],
        );
      case SendAttemptFinished():
        return (s.copyWith(sendAttemptRunning: false), const []);
      case HandOffReturned():
        // The hand-off ended Contact_Page_Mode (requirement 12.26).
        return (
          _leaveContactPage(s),
          const [
            StopHaptics(),
            CancelPageDebounce(),
            ClearContactList(),
            PlayCue(KeyboardCue.handoffReturned),
            Announce('Back in PulseNav. Message not sent yet'),
          ],
        );
      case ContactVolumeKeyAccepted(:final kind):
        if (kind == ContactVolumeActionKind.ignore) return _noop(s);
        if (s.sendAttemptRunning) return busyBuzz();
        final next = s.contactPage +
            (kind == ContactVolumeActionKind.nextPage ? 1 : -1);
        if (next < 1 || next > s.contactPageCount) {
          return (
            s,
            const [
              StopHaptics(),
              PlayCue(KeyboardCue.limitPulse),
              RestartPageDebounce(),
            ],
          );
        }
        return (
          s.copyWith(contactPage: next, contactEntries: const []),
          [
            const StopHaptics(),
            const PlayCue(KeyboardCue.scrollTick),
            const RestartPageDebounce(),
            LoadContactPage(next),
            Announce('Page $next of ${s.contactPageCount}'),
          ],
        );
      case ContactTap(:final quadrant):
        if (s.sendAttemptRunning) return busyBuzz();
        final entry = entryAt(quadrant);
        if (entry == null) return emptyBuffer;
        if (entry.label.isEmpty) return _noop(s);
        return (s, [const StopHaptics(), PulseMorse(entry.label)]);
      case ContactEmptyQuadrantTap():
        if (s.sendAttemptRunning) return busyBuzz();
        return emptyBuffer;
      case ContactDoubleTap(:final quadrant):
        if (s.sendAttemptRunning) return busyBuzz();
        final entry = entryAt(quadrant);
        if (entry == null) return emptyBuffer;
        final id = s.confirmationId + 1;
        return (
          s.copyWith(confirmationId: id, sendAttemptRunning: true),
          [
            const StopHaptics(),
            const CancelPageDebounce(),
            StartContactSend(
              token: entry.token,
              confirmationId: id,
              text: s.formattedMessage ?? s.buffer.text,
            ),
          ],
        );
      case ContactSwipeLeft():
        if (s.sendAttemptRunning) return busyBuzz();
        return (
          _leaveContactPage(s),
          const [
            StopHaptics(),
            CancelPageDebounce(),
            ClearContactList(),
            PlayCue(KeyboardCue.deleted),
          ],
        );
      // Input of other modes: nothing, or one busy buzz while a Send_Attempt
      // runs (requirements 12.17, 12.19).
      case ExploreTap():
      case CommitTap():
      case EmptyQuadrantTap():
      case DeleteSwipe():
      case ClearTwoFingerTap():
      case LongPressAccepted():
      case BusyInput():
      case DestinationLongPressAccepted():
      case DestinationReplayTap():
      case DestinationDoubleTap():
      case DestinationSwipeLeft():
      case VolumeKeyAccepted():
      case DestinationVolumeKeyAccepted():
        return s.sendAttemptRunning ? busyBuzz() : _noop(s);
      case FormatSucceeded():
      case FormatFailedOrOffline():
      case ReviewConfirm():
      case ReviewDiscard():
      case ReviewReplayTap():
      case ShowScreenClosed():
      case ReplyHanded():
      case ContactLoadingEnded():
        return _noop(s);
    }
  }

  static KeyboardTransition _destinationIdle(KeyboardState s, KeyboardEvent e) {
    final options = s.destinationOptions;
    final index = s.currentOptionIndex;
    final current = s.currentOption;
    switch (e) {
      case DestinationVolumeKeyAccepted(:final kind):
        final step = switch (kind) {
          DestinationVolumeActionKind.nextOption => 1,
          DestinationVolumeActionKind.previousOption => -1,
          DestinationVolumeActionKind.ignore => 0,
        };
        if (step == 0 || options.isEmpty) return _noop(s);
        final next = index + step;
        if (next < 0 || next >= options.length) {
          return (
            s,
            const [StopHaptics(), PlayCue(KeyboardCue.limitPulse)],
          );
        }
        return (
          s.copyWith(currentOptionIndex: next, clearContactNotice: true),
          [
            const StopHaptics(),
            const PlayCue(KeyboardCue.scrollTick),
            const RestartPageDebounce(),
            Announce(options[next].name),
          ],
        );
      case DestinationReplayTap():
        if (current == null) return _noop(s);
        return (s, [PulseMorse(current.label)]);
      case DestinationSwipeLeft():
        return (
          s.copyWith(
            mode: KeyboardMode.review,
            destinationOptions: const [],
            currentOptionIndex: 0,
            clearContactNotice: true,
          ),
          const [
            StopHaptics(),
            CancelPageDebounce(),
            PlayCue(KeyboardCue.deleted),
          ],
        );
      case DestinationDoubleTap():
        if (current == null || !_available(s, current.kind)) {
          return (s, const [PlayCue(KeyboardCue.actionFailed)]);
        }
        final id = s.confirmationId + 1;
        return (
          s.copyWith(
            confirmationId: id,
            sendAttemptRunning: true,
            contactLoading: current.kind == DestinationOptionKind.contact,
            clearContactNotice: true,
          ),
          [
            const StopHaptics(),
            const CancelPageDebounce(),
            StartSendAttempt(
              option: current.kind,
              confirmationId: id,
              messageId: s.replyTarget?.id,
              text: s.formattedMessage ?? s.buffer.text,
            ),
          ],
        );
      // Ignored, no cue (9.16).
      default:
        return _noop(s);
    }
  }

  /// Whether the option can still run (requirement 9.23).
  static bool _available(KeyboardState s, DestinationOptionKind kind) =>
      switch (kind) {
        DestinationOptionKind.reply => s.replyTarget?.canReply ?? false,
        DestinationOptionKind.messageSender => s.replyTarget != null,
        DestinationOptionKind.contact || DestinationOptionKind.share => true,
      };
}
