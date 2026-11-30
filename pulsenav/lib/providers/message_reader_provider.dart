import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/app_constants.dart';
import '../core/clamped_index.dart';
import '../core/reader_volume_action.dart';
import '../core/summary_sanitizer.dart';
import '../datamodels/incoming_message.dart';
import '../datamodels/message_bridge_models.dart';
import '../datamodels/route_event.dart';
import '../datamodels/volume_key_event.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/keyboard_haptic_signatures.dart';
import '../ui/message_haptic_signatures.dart';
import '../ui/morse_haptic_signatures.dart';
import 'keyboard_provider.dart';
import 'message_consent_provider.dart';
import 'preferences_provider.dart';
import 'remote_config_provider.dart';
import 'telemetry_provider.dart';

/// App-side deadline of one summary request (requirement 7.16).
const Duration kSummaryDeadline = Duration(milliseconds: 12000);

/// Connectivity pre-flight budget (requirement 7.15).
const Duration kSummaryPreflightTimeout = Duration(milliseconds: 1000);

/// Longest selected-message text shown to a helper (requirement 6.4).
const int kReaderTextLimit = 500;

/// One announcement for a semantics live region. [id] changes on every call
/// so an identical text is announced again.
class ReaderAnnouncement {
  const ReaderAnnouncement(this.id, this.text);
  final int id;
  final String text;
}

class MessageReaderState {
  const MessageReaderState({
    this.messages = const [],
    this.selectedIndex,
    this.mode = ReaderMode.idle,
    this.summary,
    this.route,
    this.selectedText,
    this.accessRevoked = false,
    this.connected = true,
    this.announcement,
  });

  /// Incoming_Messages, newest first, without bodies.
  final List<IncomingMessage> messages;

  /// Index into [messages], or null when there is no selection.
  final int? selectedIndex;
  final ReaderMode mode;

  /// Summary of the selected message once available.
  final String? summary;

  /// `on_device` or `cloud` while the Summary of the selection came from the
  /// model, otherwise null (requirement 7.23).
  final String? route;

  /// Selected message text for a helper, cut to 500 characters.
  final String? selectedText;

  /// Notification_Access was revoked while the screen was shown.
  final bool accessRevoked;

  /// The Message_Listener is connected.
  final bool connected;
  final ReaderAnnouncement? announcement;

  IncomingMessage? get selected {
    final i = selectedIndex;
    if (i == null || i < 0 || i >= messages.length) return null;
    return messages[i];
  }

  int get unreadCount => messages.where((m) => m.unread).length;

  MessageReaderState copyWith({
    List<IncomingMessage>? messages,
    int? selectedIndex,
    bool clearSelection = false,
    ReaderMode? mode,
    String? summary,
    bool clearSummary = false,
    String? route,
    bool clearRoute = false,
    String? selectedText,
    bool clearSelectedText = false,
    bool? accessRevoked,
    bool? connected,
    ReaderAnnouncement? announcement,
  }) =>
      MessageReaderState(
        messages: messages ?? this.messages,
        selectedIndex:
            clearSelection ? null : (selectedIndex ?? this.selectedIndex),
        mode: mode ?? this.mode,
        summary: clearSummary ? null : (summary ?? this.summary),
        route: clearRoute ? null : (route ?? this.route),
        selectedText:
            clearSelectedText ? null : (selectedText ?? this.selectedText),
        accessRevoked: accessRevoked ?? this.accessRevoked,
        connected: connected ?? this.connected,
        announcement: announcement ?? this.announcement,
      );
}

/// Owns the Message_Reader_Screen: selection, volume keys, summaries and
/// playback. It holds no message body beyond the selected text, and caches
/// Summaries in memory only (requirement 7.18).
class MessageReaderNotifier extends Notifier<MessageReaderState> {
  bool _open = false;
  bool _covered = false;
  bool _disposed = false;
  int _playGen = 0;
  int _summaryGen = 0;
  int _textGen = 0;
  int _announceId = 0;
  bool _arrivalPending = false;

  Timer? _debounceTimer;
  Timer? _startTimer;
  Timer? _morseTimer;
  StreamSubscription<VolumeKeyEvent>? _volumeSub;
  StreamSubscription<MessageEvent>? _eventSub;
  DateTime? _lastAcceptedPressAt;

  /// Summaries by Message_Id, including Summary_Fallback results.
  final Map<String, String> _summaries = {};

  /// Ids whose model route is known, for the route chip.
  final Map<String, String> _routes = {};

  @override
  MessageReaderState build() {
    ref.onDispose(() {
      _disposed = true;
      _cancelAll();
    });
    return const MessageReaderState();
  }

  NativeBridgeService get _bridge => ref.read(nativeBridgeServiceProvider);

  /// Time of the last accepted volume key press (tests, diagnostics).
  DateTime? get lastAcceptedPressAt => _lastAcceptedPressAt;

  int get _debounceMs => ref
      .read(keyboardDebounceMsProvider)
      .clamp(kKeyboardDebounceMinMs, kKeyboardDebounceMaxMs);

  void _set(MessageReaderState next) {
    if (_disposed) return;
    state = next;
  }

  void _announce(String text) {
    _set(state.copyWith(announcement: ReaderAnnouncement(++_announceId, text)));
  }

  // ------------------------------------------------------------ lifecycle

  /// Screen shown (requirements 6.1, 6.5).
  void open() {
    _cancelAll();
    _open = true;
    _covered = false;
    _arrivalPending = false;
    _summaries.clear();
    _routes.clear();
    _set(const MessageReaderState());
    unawaited(_safe(() => _bridge.setVolumeKeysActive(true)));
    unawaited(_safe(() => _bridge.setKeepScreenOn(true)));
    _subscribe();
    _playRaw(MorseHapticSignatures.readyPattern());
    unawaited(_initialLoad());
  }

  /// Screen closed (requirement 6.2, 7.20).
  void close() {
    final wasOpen = _open;
    _cancelAll();
    _open = false;
    if (!wasOpen) return;
    unawaited(_safe(() => _bridge.setKeepScreenOn(false)));
    unawaited(_safe(() => _bridge.setVolumeKeysActive(false)));
    unawaited(_safe(_bridge.stopHaptics));
    _set(const MessageReaderState());
  }

  /// The Tactile_Keyboard_Screen covers the reader (requirement 6.2).
  void onCovered() {
    if (!_open || _covered) return;
    _covered = true;
    _cancelWork();
    _set(state.copyWith(mode: ReaderMode.idle, clearRoute: true));
    unawaited(_safe(_bridge.stopHaptics));
  }

  /// The reader is the top route again (requirement 6.2).
  void onUncovered() {
    if (!_open || !_covered) return;
    _covered = false;
    unawaited(_safe(() => _bridge.setVolumeKeysActive(true)));
    unawaited(_refresh());
  }

  /// Main_Activity onPause (requirement 6.9).
  void onAppPaused() {
    if (!_open) return;
    _cancelPendingStarts();
    _playGen++;
    if (state.mode == ReaderMode.playing) {
      _set(state.copyWith(mode: ReaderMode.idle));
    }
    unawaited(_safe(_bridge.stopHaptics));
  }

  /// Main_Activity onResume: refresh the list and the access state.
  void onAppResumed() {
    if (!_open || _covered) return;
    unawaited(_checkAccess());
    unawaited(_refresh());
  }

  void _subscribe() {
    try {
      _volumeSub =
          _bridge.volumeKeyEvents.listen(onVolumeKey, onError: (Object _) {});
    } catch (e) {
      debugPrint('volume key stream unavailable: ${e.runtimeType}');
    }
    try {
      _eventSub = _bridge.messageEvents.listen(
        _onMessageEvent,
        onError: (Object _) {},
      );
    } catch (e) {
      debugPrint('message event stream unavailable: ${e.runtimeType}');
    }
  }

  void _cancelAll() {
    _cancelWork();
    _volumeSub?.cancel();
    _volumeSub = null;
    _eventSub?.cancel();
    _eventSub = null;
  }

  /// Cancels every request, timer and playback owned by the reader.
  void _cancelWork() {
    _summaryGen++;
    _playGen++;
    _textGen++;
    _cancelPendingStarts();
  }

  void _cancelPendingStarts() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _startTimer?.cancel();
    _startTimer = null;
    _morseTimer?.cancel();
    _morseTimer = null;
  }

  bool get _active => _open && !_covered && !_disposed;

  // ---------------------------------------------------------------- load

  Future<void> _initialLoad() async {
    await _refresh();
    if (!_active) return;
    final unread = state.messages.indexWhere((m) => m.unread);
    if (unread >= 0) {
      _select(unread);
      final delay = _totalMs(MorseHapticSignatures.readyPattern()) +
          _interLetterGap().inMilliseconds;
      _startTimer = ref.read(keyboardTimerFactoryProvider)(
        Duration(milliseconds: delay),
        () {
          _startTimer = null;
          if (!_active) return;
          final id = state.selected?.id;
          if (id != null) unawaited(_startSummary(id));
        },
      );
    }
  }

  /// Re-reads `listMessages` and keeps the selection by id. When the selected
  /// message left the store, selects the new oldest and starts no summary
  /// (requirement 6.17).
  Future<void> _refresh() async {
    final List<IncomingMessage> list;
    try {
      list = await _bridge.listMessages();
    } catch (e) {
      debugPrint('listMessages failed: ${e.runtimeType}');
      return;
    }
    // While access is revoked the reader shows no messages (requirement
    // 6.18); a refresh that raced the revocation must not repopulate it.
    if (!_active || state.accessRevoked) return;

    final ids = list.map((m) => m.id).toSet();
    _summaries.removeWhere((id, _) => !ids.contains(id));
    _routes.removeWhere((id, _) => !ids.contains(id));

    final prevId = state.selected?.id;
    final wasSelected = prevId != null;
    int? index;
    var evicted = false;
    if (list.isEmpty) {
      index = null;
    } else if (wasSelected) {
      final i = list.indexWhere((m) => m.id == prevId);
      if (i >= 0) {
        index = i;
      } else {
        index = list.length - 1;
        evicted = true;
      }
    } else {
      index = 0;
    }

    if (evicted && state.mode == ReaderMode.playing) {
      _playGen++;
      unawaited(_safe(_bridge.stopHaptics));
    }
    final selectionChanged = index == null || list[index].id != prevId;
    _set(MessageReaderState(
      messages: list,
      selectedIndex: index,
      mode: evicted && state.mode == ReaderMode.playing
          ? ReaderMode.idle
          : state.mode,
      summary: selectionChanged ? null : state.summary,
      route: selectionChanged ? null : state.route,
      selectedText: selectionChanged ? null : state.selectedText,
      accessRevoked: state.accessRevoked,
      connected: state.connected,
      announcement: state.announcement,
    ));
    if (selectionChanged && index != null) _select(index);
  }

  /// Selects [index] without starting a summary.
  void _select(int index) {
    final list = state.messages;
    if (index < 0 || index >= list.length) return;
    final id = list[index].id;
    final cached = _summaries[id];
    _set(MessageReaderState(
      messages: list,
      selectedIndex: index,
      mode: state.mode,
      summary: cached,
      route: cached == null ? null : _routes[id],
      accessRevoked: state.accessRevoked,
      connected: state.connected,
      announcement: state.announcement,
    ));
    unawaited(_loadText(id));
  }

  Future<void> _loadText(String id) async {
    final gen = ++_textGen;
    try {
      final text = await _bridge.getMessageText(id);
      if (gen != _textGen || !_active || state.selected?.id != id) return;
      if (text == null) return;
      final shown = text.length > kReaderTextLimit
          ? '${text.substring(0, kReaderTextLimit)}…'
          : text;
      _set(state.copyWith(selectedText: shown));
    } catch (e) {
      debugPrint('getMessageText failed: ${e.runtimeType}');
    }
  }

  // -------------------------------------------------------------- events

  void _onMessageEvent(MessageEvent e) {
    if (!_active) return;
    switch (e) {
      case MessagePosted():
        _arrivalPending = true;
        unawaited(_refresh().then((_) => _flushArrivalCue()));
      case MessageRemoved():
        unawaited(_refresh());
      case ListenerStateChanged(:final connected):
        _set(state.copyWith(connected: connected));
        if (!connected) unawaited(_checkAccess());
    }
  }

  /// Plays one messageReady() for all arrivals of a wait, once the reader is
  /// Idle (requirement 6.6).
  void _flushArrivalCue() {
    if (!_arrivalPending || !_active) return;
    if (state.mode != ReaderMode.idle) return;
    _arrivalPending = false;
    _stopThenPlay(MessageHapticSignatures.messageReady());
  }

  Future<void> _checkAccess() async {
    try {
      final access = await _bridge.getNotificationAccessState();
      if (!_active || access == null) return;
      if (!access.granted) {
        _handleRevoked();
      } else if (state.accessRevoked) {
        _set(state.copyWith(accessRevoked: false, connected: access.connected));
        unawaited(_refresh());
      } else {
        _set(state.copyWith(connected: access.connected));
      }
    } catch (e) {
      debugPrint('getNotificationAccessState failed: ${e.runtimeType}');
    }
  }

  /// Requirement 6.18 and 16.2: cancel everything, play actionFailed() once
  /// and show no messages.
  void _handleRevoked() {
    if (state.accessRevoked) return;
    _cancelWork();
    _arrivalPending = false;
    _summaries.clear();
    _routes.clear();
    _set(MessageReaderState(
      accessRevoked: true,
      connected: false,
      announcement: ReaderAnnouncement(
        ++_announceId,
        'Notification access is off. No messages yet',
      ),
    ));
    _stopThenPlay(MessageHapticSignatures.actionFailed());
  }

  // --------------------------------------------------------- volume keys

  /// One volume key event from the bridge (requirements 6.9 to 6.12).
  void onVolumeKey(VolumeKeyEvent e) {
    if (!_active) return;
    final kind = ReaderVolumeAction.decide(
      direction: e.direction,
      repeatCount: e.repeatCount,
      otherKeyDown: e.otherKeyDown,
      mode: state.mode,
    );
    if (kind == ReaderVolumeActionKind.ignore) return;

    final length = state.messages.length;
    final current = state.selectedIndex;
    if (length == 0 || current == null) {
      _stopThenPlay(KeyboardHapticSignatures.limitPulse());
      return;
    }
    // Messages are newest first, so Older moves to a higher index.
    final delta = kind == ReaderVolumeActionKind.older ? 1 : -1;
    final next = ClampedIndex.step(current, length, delta);
    if (next == null || next == current) {
      _stopThenPlay(KeyboardHapticSignatures.limitPulse());
      return;
    }

    _lastAcceptedPressAt = ref.read(keyboardClockProvider)();
    _cancelPendingStarts();
    _playGen++;
    _summaryGen++; // a running request for the old selection is discarded
    _set(state.copyWith(mode: ReaderMode.idle, clearRoute: true));
    _select(next);
    _stopThenPlay(KeyboardHapticSignatures.scrollTick());
    _debounceTimer = ref.read(keyboardTimerFactoryProvider)(
      Duration(milliseconds: _debounceMs),
      _onDebounceElapsed,
    );
  }

  void _onDebounceElapsed() {
    _debounceTimer = null;
    if (!_active) return;
    final id = state.selected?.id;
    if (id != null) unawaited(_startSummary(id));
  }

  // -------------------------------------------------------------- gestures

  /// Single tap on the message area (requirement 6.7).
  void onSingleTap() {
    if (!_active) return;
    if (state.mode == ReaderMode.summarizing) {
      onBusyInput();
      return;
    }
    if (state.mode == ReaderMode.playing) {
      _stopPlayback();
      return;
    }
    final id = state.selected?.id;
    if (id == null) return;
    unawaited(_startSummary(id));
  }

  /// Double tap or the "Reply" Pill_Control (requirement 6.8). Returns the
  /// Reply_Target, or null when nothing opens. The screen then pushes the
  /// keyboard and calls [onCovered].
  IncomingMessage? onReply() {
    if (!_active) return null;
    if (state.mode == ReaderMode.summarizing) {
      onBusyInput();
      return null;
    }
    final target = state.selected;
    if (target == null) {
      _stopThenPlay(KeyboardHapticSignatures.limitPulse());
      return null;
    }
    if (state.mode == ReaderMode.playing) _stopPlayback();
    return target;
  }

  /// Any input that only plays busyBuzz() while Summarizing (requirement
  /// 6.14), for example a swipe.
  void onBusyInput() {
    if (!_active) return;
    _playRaw(MorseHapticSignatures.busyBuzz());
  }

  /// "Clear messages" Pill_Control (requirement 6.16).
  Future<void> onClearMessages() async {
    if (!_active) return;
    if (state.mode == ReaderMode.summarizing) {
      onBusyInput();
      return;
    }
    _cancelWork();
    _arrivalPending = false;
    _summaries.clear();
    _routes.clear();
    unawaited(_safe(_bridge.stopHaptics));
    _set(MessageReaderState(
      accessRevoked: state.accessRevoked,
      connected: state.connected,
      announcement: state.announcement,
    ));
    try {
      await _bridge.clearMessages();
    } catch (e) {
      debugPrint('clearMessages failed: ${e.runtimeType}');
    }
    if (!_active) return;
    _playRaw(KeyboardHapticSignatures.deleted());
  }

  void _stopPlayback() {
    _playGen++;
    _morseTimer?.cancel();
    _morseTimer = null;
    _set(state.copyWith(mode: ReaderMode.idle));
    unawaited(_safe(_bridge.stopHaptics));
    _flushArrivalCue();
  }

  // ------------------------------------------------------------- summary

  Future<void> _startSummary(String id) async {
    if (!_active) return;
    // A request that is still running starts no second one (7.25).
    if (state.mode == ReaderMode.summarizing) return;
    if (state.selected?.id != id) return;

    if (state.mode == ReaderMode.playing) _playGen++;
    _morseTimer?.cancel();
    _morseTimer = null;

    final cached = _summaries[id];
    if (cached != null) {
      unawaited(_safe(_bridge.stopHaptics));
      _set(state.copyWith(
        summary: cached,
        route: _routes[id],
        clearRoute: _routes[id] == null,
      ));
      await _playMorse(id, cached);
      return;
    }

    final gen = ++_summaryGen;
    bool current() => gen == _summaryGen && _active && state.selected?.id == id;

    _set(state.copyWith(
      mode: ReaderMode.summarizing,
      clearSummary: true,
      clearRoute: true,
    ));
    unawaited(_safe(_bridge.stopHaptics));

    try {
      final consent = await _consent();
      if (!current()) return;
      final mode = inferenceModeFor(consent);

      if (await _noModelPossible(consent)) {
        if (!current()) return;
        await _useFallback(id, gen);
        return;
      }
      if (!current()) return;

      final result = await _bridge
          .summarizeMessage(
            id: id,
            cloudModel: ref.read(remoteConfigProvider).cloudFallbackModel,
            inferenceMode: mode.name,
          )
          .timeout(kSummaryDeadline);
      if (!current()) return;

      final raw = result?.summary;
      final sanitized = raw == null ? null : SummarySanitizer.sanitize(raw);
      if (sanitized == null) {
        await _useFallback(id, gen);
        return;
      }
      final route = result!.route == kRouteCloud ? kRouteCloud : kRouteOnDevice;
      _summaries[id] = sanitized;
      _routes[id] = route;
      _set(state.copyWith(summary: sanitized, route: route));
      _announce('Summary ready');
      await _playMorse(id, sanitized);
    } catch (e) {
      // Failure, invalid arguments or the 12000 ms deadline. A late reply of
      // this request is ignored by the generation check.
      debugPrint('summary request failed: ${e.runtimeType}');
      if (!current()) return;
      _summaryGen++;
      await _useFallback(id, gen + 1);
    }
  }

  Future<AiSummaryConsent> _consent() async {
    try {
      await ref.read(messageConsentProvider.notifier).ready;
    } catch (_) {
      // Unanswered is the safe default.
    }
    return ref.read(messageConsentProvider).summaryConsent;
  }

  /// True when no summary can come from a model: the device is offline, or
  /// consent is not "on", and the On_Device_Model is not available
  /// (requirement 7.15).
  Future<bool> _noModelPossible(AiSummaryConsent consent) async {
    final model = ref.read(onDeviceModelProvider).value;
    final modelAvailable = model?.status == OnDeviceStatus.AVAILABLE;
    if (consent != AiSummaryConsent.on && model != null && !modelAvailable) {
      return true;
    }
    var offline = false;
    try {
      final r = await ref
          .read(connectivityCheckProvider)()
          .timeout(kSummaryPreflightTimeout);
      offline = r.isEmpty || r.every((e) => e == ConnectivityResult.none);
    } catch (_) {
      offline = false; // unknown: let the request decide
    }
    return offline && !modelAvailable;
  }

  /// Summary_Fallback path (requirements 7.16, 7.17).
  Future<void> _useFallback(String id, int gen) async {
    String body = '';
    try {
      body = await _bridge.getMessageText(id) ?? '';
    } catch (_) {
      body = '';
    }
    if (gen != _summaryGen || !_active || state.selected?.id != id) return;
    final summary = SummaryFallback.fallback(body);
    _summaries[id] = summary;
    _routes.remove(id);
    _set(state.copyWith(
      mode: ReaderMode.idle,
      summary: summary,
      clearRoute: true,
    ));
    _announce('Summary ready');

    final cue = KeyboardHapticSignatures.offlineFallback();
    _playRaw(cue);
    final playGen = ++_playGen;
    final delay = Duration(
      milliseconds: _totalMs(cue) + _interLetterGap().inMilliseconds,
    );
    _morseTimer = ref.read(keyboardTimerFactoryProvider)(delay, () {
      _morseTimer = null;
      if (playGen != _playGen || !_active || state.selected?.id != id) return;
      unawaited(_playMorse(id, summary));
    });
  }

  /// Plays [text] as Morse. Mode is Playing until it ends or is stopped
  /// (requirement 7.24). A finished playback marks the message read.
  Future<void> _playMorse(String id, String text) async {
    final gen = ++_playGen;
    _set(state.copyWith(mode: ReaderMode.playing));
    var completed = false;
    try {
      await _sendMorse(text);
      completed = true;
    } catch (e) {
      debugPrint('summary playback failed: ${e.runtimeType}');
    }
    if (gen != _playGen || !_active) return;
    _set(state.copyWith(mode: ReaderMode.idle));
    if (completed) unawaited(_markRead(id));
    _flushArrivalCue();
  }

  Future<void> _markRead(String id) async {
    try {
      await _bridge.markRead(id);
    } catch (e) {
      debugPrint('markRead failed: ${e.runtimeType}');
    }
    if (!_active) return;
    final list = [
      for (final m in state.messages)
        if (m.id == id && m.unread)
          IncomingMessage(
            id: m.id,
            appPackage: m.appPackage,
            appLabel: m.appLabel,
            sender: m.sender,
            arrivedAtMs: m.arrivedAtMs,
            unread: false,
            canReply: m.canReply,
          )
        else
          m,
    ];
    _set(state.copyWith(messages: list));
  }

  // --------------------------------------------------------------- haptics

  /// Runs a bridge call and swallows any failure so a missing vibrator never
  /// blocks a state change (requirement 8.10).
  Future<void> _safe(Future<void> Function() call) async {
    try {
      await call();
    } catch (e) {
      debugPrint('reader bridge call failed: ${e.runtimeType}');
    }
  }

  void _playRaw(HapticWaveform w) {
    unawaited(_safe(() => _bridge.pulseRawWaveform(w.timings, w.amplitudes)));
  }

  /// stopHaptics() and then the cue (requirement 8.13).
  void _stopThenPlay(HapticWaveform w) {
    unawaited(_safe(() async {
      try {
        await _bridge.stopHaptics();
      } catch (e) {
        debugPrint('stopHaptics failed: ${e.runtimeType}');
      }
      await _bridge.pulseRawWaveform(w.timings, w.amplitudes);
    }));
  }

  int _totalMs(HapticWaveform w) => w.timings.fold<int>(0, (a, b) => a + b);

  /// Inter-letter gap with the Effective_Morse_Timing.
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
}

final messageReaderProvider =
    NotifierProvider<MessageReaderNotifier, MessageReaderState>(
  MessageReaderNotifier.new,
);
