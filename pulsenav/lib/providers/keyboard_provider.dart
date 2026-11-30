import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/format_sanitizer.dart';
import '../core/keyboard_mode.dart';
import '../core/contact_volume_action.dart';
import '../core/destination_volume_action.dart';
import '../core/keyboard_volume_action.dart';
import '../datamodels/destination_option.dart';
import '../datamodels/incoming_message.dart';
import '../datamodels/keyboard_state.dart';
import '../datamodels/message_bridge_models.dart';
import '../datamodels/route_event.dart';
import '../datamodels/volume_key_event.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/keyboard_haptic_signatures.dart';
import '../ui/message_haptic_signatures.dart';
import '../ui/morse_haptic_signatures.dart';
import 'inference_override_provider.dart';
import 'preferences_provider.dart';
import 'remote_config_provider.dart';
import 'telemetry_provider.dart';

/// Default Quick_Scroll_Debounce (requirement 5.4).
const int kKeyboardDebounceDefaultMs = 400;
const int kKeyboardDebounceMinMs = 350;
const int kKeyboardDebounceMaxMs = 450;

/// Connectivity pre-flight budget (requirement 9.10).
const Duration kFormatPreflightTimeout = Duration(milliseconds: 1000);

/// App-side deadline of one Format_Request (requirement 9.11).
const Duration kFormatDeadline = Duration(milliseconds: 12000);

/// Clock used to time accepted volume key presses. Tests override it.
final keyboardClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

/// Creates the timers of the keyboard (page number debounce and delayed Morse
/// playback). Tests override it with a fake timer.
final keyboardTimerFactoryProvider =
    Provider<Timer Function(Duration, void Function())>(
  (ref) => (Duration d, void Function() cb) => Timer(d, cb),
);

/// Quick_Scroll_Debounce in ms. Any value is clamped to 350..450 ms by the
/// notifier (requirement 5.4). No Remote Config key exists for it.
final keyboardDebounceMsProvider =
    Provider<int>((ref) => kKeyboardDebounceDefaultMs);

/// Whether the phone number of a message's sender can be derived (requirement
/// 11.2). The number never reaches Dart, so the default offers Message_Sender
/// for every Reply_Target and the bridge answers `no_number` when none exists.
/// First Confirmation_Id of this app run (requirement 9.15). The Kotlin
/// ConfirmationLedger keeps used ids for the whole process, so ids must never
/// repeat across screen opens or Flutter engine restarts. Seeded from the
/// clock; tests override it with 0.
final keyboardConfirmationSeedProvider = Provider<int>(
    (ref) => DateTime.now().millisecondsSinceEpoch % 1000000000);

final senderNumberAvailableProvider =
    Provider<bool Function(IncomingMessage message)>((ref) => (_) => true);

/// One announcement for a semantics live region. [id] changes on every call
/// so an identical text is announced again.
class KeyboardAnnouncement {
  const KeyboardAnnouncement(this.id, this.text);
  final int id;
  final String text;
}

class KeyboardAnnouncementNotifier extends Notifier<KeyboardAnnouncement?> {
  int _id = 0;

  @override
  KeyboardAnnouncement? build() => null;

  void announce(String text) => state = KeyboardAnnouncement(++_id, text);

  void clear() => state = null;
}

/// The screen renders [KeyboardAnnouncement.text] inside a
/// `Semantics(liveRegion: true)` node (requirements 5.8, 9.12, 13.8, 13.9,
/// 13.15).
final keyboardAnnouncementProvider =
    NotifierProvider<KeyboardAnnouncementNotifier, KeyboardAnnouncement?>(
  KeyboardAnnouncementNotifier.new,
);

/// Keyboard_Notifier: turns [KeyboardReducer] transitions into bridge and
/// haptic calls. Holds no business rules of its own.
class KeyboardNotifier extends Notifier<KeyboardState> {
  int _formatGen = 0;
  int _playGen = 0;
  int _sendGen = 0;
  bool _handOffInFlight = false;
  bool _pausedDuringHandOff = false;
  bool _awaitingResume = false;
  bool _resumedDuringHandOff = false;
  bool _open = false;
  int _contactGen = 0;
  bool _contactListRequested = false;
  Timer? _pageNumberTimer;
  Timer? _morseTimer;
  StreamSubscription<VolumeKeyEvent>? _volumeSub;
  DateTime? _lastAcceptedPressAt;

  /// Highest Confirmation_Id used so far. Survives every state reset.
  int? _lastConfirmationId;

  int get _confirmationFloor =>
      (_lastConfirmationId ??= ref.read(keyboardConfirmationSeedProvider))!;

  @override
  KeyboardState build() {
    ref.onDispose(_cancelAll);
    return const KeyboardState();
  }

  NativeBridgeService get _bridge => ref.read(nativeBridgeServiceProvider);

  /// Time of the last accepted page key press (for tests and diagnostics).
  DateTime? get lastAcceptedPressAt => _lastAcceptedPressAt;

  int get _debounceMs => ref
      .read(keyboardDebounceMsProvider)
      .clamp(kKeyboardDebounceMinMs, kKeyboardDebounceMaxMs);

  // ------------------------------------------------------------ lifecycle

  /// Screen opened: fresh state, ready pattern once, hardware keys on
  /// (requirements 14.1, 14.4, 4.1, 4.2).
  ///
  /// [replyTarget] is the preset Reply_Target when the screen opens from the
  /// reader (requirement 2.12).
  void open({IncomingMessage? replyTarget}) {
    _cancelAll();
    _open = true;
    state = KeyboardState(
        replyTarget: replyTarget, confirmationId: _confirmationFloor);
    ref.read(keyboardAnnouncementProvider.notifier).clear();
    unawaited(_safe(() => _bridge.setVolumeKeysActive(true)));
    unawaited(_safe(() => _bridge.setKeepScreenOn(true)));
    _volumeSub = _safeVolumeStream()?.listen(onVolumeKey, onError: (Object _) {});
    _playWaveform(MorseHapticSignatures.readyPattern());
  }

  /// Screen closed: release hardware, drop everything (requirements 14.2,
  /// 14.3, 5.6, 8.13).
  void close() {
    final wasOpen = _open;
    _cancelAll();
    _open = false;
    if (!wasOpen) return;
    unawaited(_safe(() => _bridge.setKeepScreenOn(false)));
    unawaited(_safe(() => _bridge.setVolumeKeysActive(false)));
    unawaited(_safe(_bridge.stopHaptics));
    _clearContactListInKotlin();
    try {
      state = const KeyboardState();
    } catch (_) {
      // Provider already disposed or locked during unmount. Every open
      // starts from a fresh state anyway.
    }
  }

  /// Main_Activity onPause (requirements 14.5, 5.6). The buffer stays.
  void onAppPaused() {
    if (_handOffInFlight || _awaitingResume) _pausedDuringHandOff = true;
    _cancelPageDebounce();
    _cancelMorseTimer();
    _playGen++;
    unawaited(_safe(_bridge.stopHaptics));
  }

  /// Main_Activity onResume. After a hand-off that returned `launched` it
  /// plays handoffReturned() and returns to Review (requirement 11.13).
  void onAppResumed() {
    if (!_open) return;
    if (!_pausedDuringHandOff) {
      // READ_CONTACTS may have been revoked in the system settings
      // (requirement 12.22).
      if (state.mode == KeyboardMode.contactPage) {
        unawaited(_checkContactPermission());
      }
      return;
    }
    if (_awaitingResume) {
      _clearHandOffFlags();
      _dispatch(const HandOffReturned());
    } else if (_handOffInFlight) {
      // Back before the `launched` reply arrived.
      _resumedDuringHandOff = true;
    }
  }

  void _clearHandOffFlags() {
    _handOffInFlight = false;
    _pausedDuringHandOff = false;
    _awaitingResume = false;
    _resumedDuringHandOff = false;
  }

  /// "Replying to [sender]" or "No message to reply to" (requirement 2.12).
  String get replyTargetText {
    final t = state.replyTarget;
    return t == null ? 'No message to reply to' : 'Replying to ${t.sender}';
  }

  void _cancelAll() {
    _contactGen++;
    _sendGen++;
    _clearHandOffFlags();
    _formatGen++;
    _playGen++;
    _cancelPageDebounce();
    _cancelMorseTimer();
    _volumeSub?.cancel();
    _volumeSub = null;
  }

  Stream<VolumeKeyEvent>? _safeVolumeStream() {
    try {
      return _bridge.volumeKeyEvents;
    } catch (e) {
      debugPrint('volume key stream unavailable: ${e.runtimeType}');
      return null;
    }
  }

  // --------------------------------------------------------------- inputs

  void onExploreTap(int quadrant) => _dispatch(ExploreTap(quadrant));
  void onCommitTap(int quadrant) => _dispatch(CommitTap(quadrant));
  void onEmptyQuadrantTap() => _dispatch(const EmptyQuadrantTap());
  void onDeleteSwipe() => _dispatch(const DeleteSwipe());
  void onClearTwoFingerTap() => _dispatch(const ClearTwoFingerTap());
  void onLongPressAccepted() => _dispatch(const LongPressAccepted());
  void onReviewConfirm() => _dispatch(const ReviewConfirm());
  void onReviewDiscard() => _dispatch(const ReviewDiscard());
  void onReviewReplayTap() => _dispatch(const ReviewReplayTap());

  /// Long press accepted in Review: opens Destination_Mode. Without a preset
  /// Reply_Target it looks up the newest message that can be replied to.
  Future<void> onDestinationLongPress() async {
    if (state.mode != KeyboardMode.review || state.showScreenOpen) return;
    var messages = const <IncomingMessage>[];
    if (state.replyTarget == null) {
      try {
        messages = await _bridge.listMessages();
      } catch (e) {
        debugPrint('listMessages failed: ${e.runtimeType}');
      }
      if (!_open ||
          state.mode != KeyboardMode.review ||
          state.showScreenOpen) {
        return;
      }
    }
    _dispatch(DestinationLongPressAccepted(
      messages: messages,
      senderNumberAvailable: ref.read(senderNumberAvailableProvider),
    ));
  }

  void onDestinationReplayTap() => _dispatch(const DestinationReplayTap());
  void onDestinationDoubleTap() => _dispatch(const DestinationDoubleTap());
  void onDestinationSwipeLeft() {
    _dispatch(const DestinationSwipeLeft());
  }

  void onContactTap(int quadrant) => _dispatch(ContactTap(quadrant));
  void onContactDoubleTap(int quadrant) =>
      _dispatch(ContactDoubleTap(quadrant));
  void onContactEmptyQuadrantTap() =>
      _dispatch(const ContactEmptyQuadrantTap());
  void onContactSwipeLeft() => _dispatch(const ContactSwipeLeft());

  /// A volume key already evaluated by [ContactVolumeAction.decide], or a
  /// semantics "Next page" / "Previous page" action.
  void onContactVolumeKeyAccepted(ContactVolumeActionKind kind) {
    if (kind == ContactVolumeActionKind.ignore) return;
    _dispatch(ContactVolumeKeyAccepted(kind));
  }

  /// A volume key already evaluated by [KeyboardVolumeAction.decide], or a
  /// semantics "Next page" / "Previous page" action.
  void onVolumeKeyAccepted(KeyboardVolumeActionKind kind) {
    if (kind == KeyboardVolumeActionKind.ignore) return;
    if (state.mode == KeyboardMode.compose && !state.showScreenOpen) {
      _lastAcceptedPressAt = ref.read(keyboardClockProvider)();
    }
    _dispatch(VolumeKeyAccepted(kind));
  }

  /// Input that plays busyBuzz() once in Formatting (requirement 9.3).
  void onBusyInput() => _dispatch(const BusyInput());

  /// The Show_Screen was closed: fresh Compose state, page 1, empty buffer.
  void onShowScreenClosed() {
    _cancelPageDebounce();
    _cancelMorseTimer();
    _playGen++;
    _dispatch(const ShowScreenClosed());
  }

  /// Outline of the pressed quadrant (0..3), or null.
  void setPressedQuadrant(int? quadrant) {
    state = quadrant == null
        ? state.copyWith(clearPressedQuadrant: true)
        : state.copyWith(pressedQuadrant: quadrant);
  }

  /// One volume key event from the bridge (requirements 4.4, 4.13, 9.3).
  void onVolumeKey(VolumeKeyEvent e) {
    // Show_Screen: every volume key is dropped (4.13).
    if (state.showScreenOpen) return;

    // Formatting: first press plays busyBuzz() once. This runs before
    // decide(), which would drop it as Ignore (9.3).
    if (state.mode == KeyboardMode.formatting &&
        e.repeatCount == 0 &&
        !e.otherKeyDown) {
      onBusyInput();
      return;
    }

    if (state.mode == KeyboardMode.destination) {
      final dKind = DestinationVolumeAction.decide(
        direction: e.direction,
        repeatCount: e.repeatCount,
        otherKeyDown: e.otherKeyDown,
      );
      if (dKind == DestinationVolumeActionKind.ignore) return;
      _dispatch(DestinationVolumeKeyAccepted(dKind));
      return;
    }

    if (state.mode == KeyboardMode.contactPage) {
      onContactVolumeKeyAccepted(ContactVolumeAction.decide(
        direction: e.direction,
        repeatCount: e.repeatCount,
        otherKeyDown: e.otherKeyDown,
        inContactPageMode: state.mode == KeyboardMode.contactPage,
      ));
      return;
    }

    final kind = KeyboardVolumeAction.decide(
      direction: e.direction,
      repeatCount: e.repeatCount,
      otherKeyDown: e.otherKeyDown,
      mode: state.mode,
    );
    if (kind == KeyboardVolumeActionKind.ignore) return;
    onVolumeKeyAccepted(kind);
  }

  // ------------------------------------------------------------- reducing

  void _dispatch(KeyboardEvent event) {
    final prev = state;
    var (next, effects) = KeyboardReducer.reduce(prev, event);
    // A reset inside the reducer (for example ShowScreenClosed) must not
    // lower the Confirmation_Id, or the next send repeats a used id.
    if (next.confirmationId > _confirmationFloor) {
      _lastConfirmationId = next.confirmationId;
    } else if (next.confirmationId < _confirmationFloor) {
      next = next.copyWith(confirmationId: _confirmationFloor);
    }
    state = next;
    _announceChanges(prev, next, event);
    for (final effect in effects) {
      _run(effect);
    }
  }

  /// Buffer and mode announcements (requirements 13.8, 13.9, 13.15). A
  /// change that leaves the buffer unchanged announces nothing.
  void _announceChanges(
    KeyboardState prev,
    KeyboardState next,
    KeyboardEvent event,
  ) {
    final announcer = ref.read(keyboardAnnouncementProvider.notifier);
    if (prev.buffer != next.buffer) {
      final before = prev.buffer.text;
      final after = next.buffer.text;
      if (event is ClearTwoFingerTap) {
        announcer.announce('Message cleared');
      } else if (after.length > before.length) {
        announcer.announce('Added ${after[after.length - 1]}');
      } else if (after.length < before.length) {
        announcer.announce('Deleted ${before[before.length - 1]}');
      }
    }
    if (prev.mode != next.mode) {
      if (next.mode == KeyboardMode.formatting) {
        announcer.announce('Formatting');
      } else if (next.mode == KeyboardMode.compose) {
        announcer.announce('Compose');
      }
    }
  }

  void _run(KeyboardEffect effect) {
    switch (effect) {
      case PlayCue(:final cue):
        _playCue(cue);
      case StopHaptics():
        _cancelMorseTimer();
        _playGen++;
        unawaited(_safe(_bridge.stopHaptics));
      case StartFormatRequest(:final text):
        unawaited(_startFormat(text));
      case PulseMorse(:final text, :final afterCue, :final afterCueOf):
        if (afterCue) {
          // Starts one inter-letter gap after the preceding cue ends
          // (formatted-ready unless the effect names another cue).
          _scheduleMorse(
            text,
            Duration(
              milliseconds: _totalMs(
                _waveformFor(afterCueOf ?? KeyboardCue.formattedReady),
              ),
            ),
          );
        } else if (text.isNotEmpty) {
          unawaited(_safe(() => _sendMorse(text)));
        }
      case Announce(:final message):
        ref.read(keyboardAnnouncementProvider.notifier).announce(message);
      case RestartPageDebounce():
        _restartDebounce();
      case CancelPageDebounce():
        _cancelPageDebounce();
      case OpenShowScreen():
        // The screen opens the route when it sees `showScreenOpen`.
        break;
      case StartSendAttempt():
        unawaited(_runSendAttempt(effect));
      case PulseMorseAfterGap(:final text):
        _scheduleMorse(text, Duration.zero);
      case LoadContactPage(:final page):
        unawaited(_loadContactPage(page));
      case StartContactSend():
        unawaited(_runContactSend(effect));
      case ClearContactList():
        _contactGen++;
        _clearContactListInKotlin();
    }
  }

  // --------------------------------------------------------- contact page

  void _clearContactListInKotlin() {
    if (!_contactListRequested) return;
    _contactListRequested = false;
    unawaited(_safe(() async => await _bridge.clearContactList()));
  }

  /// Reads the permission on resume. A failed read counts as revoked.
  Future<void> _checkContactPermission() async {
    final gen = _contactGen;
    var granted = false;
    try {
      granted = (await _bridge.getContactPermissionState())?.granted ?? false;
    } catch (e) {
      debugPrint('contact permission check failed: ${e.runtimeType}');
    }
    if (granted ||
        !_open ||
        gen != _contactGen ||
        state.mode != KeyboardMode.contactPage) {
      return;
    }
    _dispatch(const ContactRevoked());
  }

  /// Loads [page] of the contact list while in Contact_Page_Mode.
  Future<void> _loadContactPage(int page) async {
    final gen = _contactGen;
    _contactListRequested = true;
    var result = ContactPage.failed;
    try {
      result = await _bridge.listContactPage(page);
    } catch (e) {
      debugPrint('listContactPage failed: ${e.runtimeType}');
    }
    if (!_open ||
        gen != _contactGen ||
        state.mode != KeyboardMode.contactPage ||
        state.contactPage != page) {
      return;
    }
    switch (result.status) {
      case ContactPageStatus.ok:
        if (result.total < 1) {
          _dispatch(const ContactPageFailed(ContactFailure.empty));
          return;
        }
        _dispatch(ContactPageLoaded(
          page: page,
          entries: result.entries,
          total: result.total,
          pageCount: result.pageCount,
        ));
      case ContactPageStatus.noPermission:
        _dispatch(const ContactRevoked());
      case ContactPageStatus.failed:
        _dispatch(const ContactPageFailed(ContactFailure.unreadable));
    }
  }

  /// The Contact option was selected in Destination_Mode (requirements 12.1,
  /// 11.9): with READ_CONTACTS granted it opens Contact_Page_Mode, otherwise
  /// it uses the system picker.
  Future<void> _selectContactOption(StartSendAttempt a, int gen) async {
    bool current() => gen == _sendGen && _open;
    var granted = false;
    try {
      granted = (await _bridge.getContactPermissionState())?.granted ?? false;
    } catch (e) {
      debugPrint('contact permission check failed: ${e.runtimeType}');
    }
    if (!current()) return;

    if (granted) {
      _contactListRequested = true;
      var result = ContactPage.failed;
      try {
        result = await _bridge.listContactPage(1);
      } catch (e) {
        debugPrint('listContactPage failed: ${e.runtimeType}');
      }
      if (!current()) return;
      switch (result.status) {
        case ContactPageStatus.ok:
          _dispatch(result.total >= 1
              ? ContactPageLoaded(
                  page: 1,
                  entries: result.entries,
                  total: result.total,
                  pageCount: result.pageCount,
                )
              : const ContactPageFailed(ContactFailure.empty));
          return;
        case ContactPageStatus.failed:
          _dispatch(const ContactPageFailed(ContactFailure.unreadable));
          return;
        case ContactPageStatus.noPermission:
          break; // revoked meanwhile: use the picker
      }
    }

    var pick = PickContactResult.failed;
    try {
      pick = await _bridge.pickContact();
    } catch (e) {
      debugPrint('pickContact failed: ${e.runtimeType}');
    }
    if (!current()) return;
    final token = pick.token;
    switch (pick.outcome) {
      case PickContactOutcome.picked when token != null:
        _dispatch(const ContactLoadingEnded());
        await _handOff(
          a,
          gen,
          () => _bridge.launchSmsCompose(
            recipient: SmsRecipient(SmsRecipientKind.contactToken, token),
            text: a.text,
            confirmationId: a.confirmationId,
          ),
        );
      case PickContactOutcome.cancelled:
        _dispatch(const SendAttemptFinished());
      case PickContactOutcome.picked:
      case PickContactOutcome.failed:
        _failAttempt(a);
    }
  }

  /// Double tap on a Contact_Entry (requirement 12.16): one
  /// `launchSmsCompose` with the `contactEntry` recipient.
  Future<void> _runContactSend(StartContactSend c) async {
    final gen = ++_sendGen;
    bool current() => gen == _sendGen && _open;
    final a = StartSendAttempt(
      option: DestinationOptionKind.contact,
      confirmationId: c.confirmationId,
      messageId: null,
      text: c.text,
    );
    HandOffResult? last;
    try {
      await _handOff(a, gen, () async {
        final r = await _bridge.launchSmsCompose(
          recipient: SmsRecipient(SmsRecipientKind.contactEntry, c.token),
          text: c.text,
          confirmationId: c.confirmationId,
        );
        last = r;
        return r;
      });
    } catch (e) {
      debugPrint('contact send failed: ${e.runtimeType}');
      if (current()) _failAttempt(a);
      return;
    }
    // The token left the list: ask for the current page again, which
    // rebuilds it (requirement 12.26).
    if (last == HandOffResult.noNumber &&
        current() &&
        state.mode == KeyboardMode.contactPage) {
      unawaited(_loadContactPage(state.contactPage));
    }
  }

  // ---------------------------------------------------------- send attempt

  /// Runs one Send_Attempt (requirements 10, 11). Any failure ends in
  /// [_failAttempt]; nothing here throws.
  Future<void> _runSendAttempt(StartSendAttempt a) async {
    final gen = ++_sendGen;
    bool current() => gen == _sendGen && _open;
    try {
      switch (a.option) {
        case DestinationOptionKind.reply:
          final id = a.messageId;
          if (id == null) return _failAttempt(a);
          final result = await _bridge.sendReply(
            id: id,
            text: a.text,
            confirmationId: a.confirmationId,
          );
          if (!current()) return;
          switch (result) {
            case SendReplyResult.handed:
              _dispatch(const ReplyHanded());
            case SendReplyResult.noReplyAction:
            case SendReplyResult.expired:
              _failAttempt(a, removeOption: DestinationOptionKind.reply);
            case SendReplyResult.failed:
            case SendReplyResult.duplicate:
              _failAttempt(a);
          }
        case DestinationOptionKind.messageSender:
          final id = a.messageId;
          if (id == null) return _failAttempt(a);
          await _handOff(
            a,
            gen,
            () => _bridge.launchSmsCompose(
              recipient: SmsRecipient(SmsRecipientKind.messageId, id),
              text: a.text,
              confirmationId: a.confirmationId,
            ),
          );
        case DestinationOptionKind.share:
          await _handOff(
            a,
            gen,
            () => _bridge.shareText(
              text: a.text,
              confirmationId: a.confirmationId,
            ),
          );
        case DestinationOptionKind.contact:
          await _selectContactOption(a, gen);
      }
    } catch (e) {
      debugPrint('send attempt failed: ${e.runtimeType}');
      if (current()) _failAttempt(a);
    }
  }

  /// Plays handoffLaunched(), starts the Intent once the cue has ended
  /// (requirement 11.8), then waits for the app to come back.
  Future<void> _handOff(
    StartSendAttempt a,
    int gen,
    Future<HandOffResult> Function() launch,
  ) async {
    bool current() => gen == _sendGen && _open;
    final cue = MessageHapticSignatures.handoffLaunched();
    _playWaveform(cue);
    final cueDone = Completer<void>();
    final timer = ref.read(keyboardTimerFactoryProvider)(
      Duration(milliseconds: _totalMs(cue)),
      cueDone.complete,
    );
    try {
      await cueDone.future;
    } finally {
      timer.cancel();
    }
    if (!current()) return;

    _handOffInFlight = true;
    final result = await launch();
    if (!current()) return;
    _handOffInFlight = false;
    if (result == HandOffResult.launched) {
      if (_pausedDuringHandOff && _resumedDuringHandOff) {
        _clearHandOffFlags();
        _dispatch(const HandOffReturned());
      } else {
        _awaitingResume = true;
      }
      return;
    }
    _failAttempt(a);
  }

  /// actionFailed() with the message and buffer kept (requirements 10.5, 10.13,
  /// 11.15). With [removeOption] the option leaves the list for the session
  /// and the label of the new first option plays after the cue (10.6).
  void _failAttempt(StartSendAttempt a, {DestinationOptionKind? removeOption}) {
    _clearHandOffFlags();
    _dispatch(SendAttemptFinished(removeOption: removeOption));
    _run(const StopHaptics());
    _playCue(KeyboardCue.actionFailed);
    final announcer = ref.read(keyboardAnnouncementProvider.notifier);
    if (removeOption == null) {
      announcer.announce('Message not sent');
      return;
    }
    final first = state.currentOption;
    if (first != null) {
      _scheduleMorse(
        first.label,
        Duration(
          milliseconds:
              _totalMs(MessageHapticSignatures.actionFailed()),
        ),
      );
    }
  }

  // --------------------------------------------------------------- haptics

  /// Runs a bridge call and swallows any failure so a missing vibrator or
  /// bridge never blocks a state change (requirement 12.13).
  Future<void> _safe(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      debugPrint('keyboard bridge call failed: ${e.runtimeType}');
    }
  }

  void _playWaveform(HapticWaveform w) {
    unawaited(_safe(() => _bridge.pulseRawWaveform(w.timings, w.amplitudes)));
  }

  HapticWaveform _waveformFor(KeyboardCue cue) => switch (cue) {
        KeyboardCue.pageNumberReady => KeyboardHapticSignatures.pageNumberReady(),
        KeyboardCue.scrollTick => KeyboardHapticSignatures.scrollTick(),
        KeyboardCue.limitPulse => KeyboardHapticSignatures.limitPulse(),
        KeyboardCue.committed => KeyboardHapticSignatures.committed(),
        KeyboardCue.deleted => KeyboardHapticSignatures.deleted(),
        KeyboardCue.cleared => KeyboardHapticSignatures.cleared(),
        KeyboardCue.formattedReady => KeyboardHapticSignatures.formattedReady(),
        KeyboardCue.sentShown => KeyboardHapticSignatures.sentShown(),
        KeyboardCue.offlineFallback =>
          KeyboardHapticSignatures.offlineFallback(),
        KeyboardCue.emptyBuffer => KeyboardHapticSignatures.emptyBuffer(),
        KeyboardCue.busyBuzz => MorseHapticSignatures.busyBuzz(),
        KeyboardCue.destinationOpened =>
          MessageHapticSignatures.destinationOpened(),
        KeyboardCue.actionFailed => MessageHapticSignatures.actionFailed(),
        KeyboardCue.replySent => MessageHapticSignatures.replySent(),
        KeyboardCue.handoffLaunched =>
          MessageHapticSignatures.handoffLaunched(),
        KeyboardCue.handoffReturned =>
          MessageHapticSignatures.handoffReturned(),
      };

  void _playCue(KeyboardCue cue) => _playWaveform(_waveformFor(cue));

  int _totalMs(HapticWaveform w) => w.timings.fold<int>(0, (a, b) => a + b);

  /// Inter-letter gap with the Effective_Morse_Timing (requirement 14.11).
  Duration _interLetterGap() {
    final rc = ref.read(remoteConfigProvider);
    final prefs = ref.read(preferencesProvider);
    final unit = RemoteConfigResolver.effectiveMorseUnitMs(
      rc,
      ref.read(hasStoredPreferencesProvider) ? prefs : null,
    );
    final mult = RemoteConfigResolver.effectiveInterLetterGap(rc, prefs);
    return Duration(milliseconds: (unit * mult).round());
  }

  /// Pulses [text] as Morse after the cue of [cueLength] that was just sent
  /// finishes plus one inter-letter gap (requirements 5.3, 9.9).
  void _scheduleMorse(String text, Duration cueLength) {
    _cancelMorseTimer();
    final gen = _playGen;
    final delay = cueLength + _interLetterGap();
    _morseTimer = ref.read(keyboardTimerFactoryProvider)(delay, () {
      _morseTimer = null;
      if (gen != _playGen || !_open) return;
      unawaited(_safe(() => _sendMorse(text)));
    });
  }

  Future<void> _sendMorse(String text) {
    final rc = ref.read(remoteConfigProvider);
    final p = ref.read(preferencesProvider);
    return _bridge.pulseMorse(
      text: text,
      unitMs: RemoteConfigResolver.effectiveMorseUnitMs(
        rc,
        ref.read(hasStoredPreferencesProvider) ? p : null,
      ),
      charGapMultiplier: RemoteConfigResolver.effectiveInterLetterGap(rc, p),
      wordGapMultiplier: p.wordGapMultiplier,
      dotAmplitude: p.dotAmplitude,
      dashAmplitude: p.dashAmplitude,
    );
  }

  void _cancelMorseTimer() {
    _morseTimer?.cancel();
    _morseTimer = null;
  }

  // ------------------------------------------------------------- debounce

  void _restartDebounce() {
    _pageNumberTimer?.cancel();
    _pageNumberTimer = ref.read(keyboardTimerFactoryProvider)(
      Duration(milliseconds: _debounceMs),
      _playPageNumber,
    );
  }

  void _cancelPageDebounce() {
    _pageNumberTimer?.cancel();
    _pageNumberTimer = null;
  }

  void _playPageNumber() {
    _pageNumberTimer = null;
    if (!_open || state.showScreenOpen) return;
    final inContacts = state.mode == KeyboardMode.contactPage;
    if (!inContacts && state.mode != KeyboardMode.compose) return;
    final page = inContacts ? state.contactPage : state.page;
    final pages = inContacts ? state.contactPageCount : 11;
    final cue = KeyboardHapticSignatures.pageNumberReady();
    _playWaveform(cue);
    // Contact_Page_Mode announced the page when it changed (12.23).
    if (!inContacts) {
      ref
          .read(keyboardAnnouncementProvider.notifier)
          .announce('Page $page of $pages');
    }
    _scheduleMorse('$page', Duration(milliseconds: _totalMs(cue)));
  }

  // --------------------------------------------------------- format flow

  bool _isOffline(List<ConnectivityResult> r) =>
      r.isEmpty || r.every((e) => e == ConnectivityResult.none);

  Future<void> _startFormat(String text) async {
    final gen = ++_formatGen;
    bool current() => gen == _formatGen && _open;

    RouteKind? route;
    StreamSubscription<RouteEvent>? routeSub;
    try {
      routeSub = _bridge.routeEvents.listen(
        (e) => route = e.actualRoute,
        onError: (Object _) {},
      );
    } catch (_) {
      routeSub = null;
    }

    String? sanitized;
    try {
      // Pre-flight: no network and no on-device model means no request.
      var offline = false;
      try {
        final r = await ref
            .read(connectivityCheckProvider)()
            .timeout(kFormatPreflightTimeout);
        offline = _isOffline(r);
      } catch (_) {
        offline = false; // unknown: let the request decide
      }
      if (!current()) return;
      if (offline) {
        final model = ref.read(onDeviceModelProvider).value;
        if (model?.status != OnDeviceStatus.AVAILABLE) {
          _dispatch(const FormatFailedOrOffline());
          return;
        }
      }

      final rc = ref.read(remoteConfigProvider);
      final override =
          kDebugMode ? ref.read(inferenceModeOverrideProvider) : null;
      final mode = RemoteConfigResolver.resolveInferenceMode(
        rc,
        override: override?.name,
      );
      final raw = await _bridge
          .formatMessage(
            text: text,
            cloudModel: rc.cloudFallbackModel,
            inferenceMode: mode,
          )
          .timeout(kFormatDeadline);
      if (!current()) return;
      sanitized = raw == null ? null : FormatSanitizer.sanitize(raw);
      if (sanitized == null) {
        _dispatch(const FormatFailedOrOffline());
        return;
      }
      final kind = route ??
          (mode == InferenceModeName.PREFER_IN_CLOUD.name
              ? RouteKind.inCloud
              : RouteKind.onDevice);
      _dispatch(FormatSucceeded(sanitized, kind));
    } catch (e) {
      // Failure, invalid arguments or the 12000 ms deadline. A late reply of
      // this request is ignored by the generation check.
      debugPrint('format request failed: ${e.runtimeType}');
      if (!current()) return;
      _formatGen++;
      _dispatch(const FormatFailedOrOffline());
    } finally {
      await routeSub?.cancel();
    }
  }
}

final keyboardProvider =
    NotifierProvider<KeyboardNotifier, KeyboardState>(KeyboardNotifier.new);
