import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/format_sanitizer.dart';
import '../core/keyboard_mode.dart';
import '../core/keyboard_volume_action.dart';
import '../datamodels/keyboard_state.dart';
import '../datamodels/route_event.dart';
import '../datamodels/volume_key_event.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/keyboard_haptic_signatures.dart';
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
  bool _open = false;
  Timer? _pageNumberTimer;
  Timer? _morseTimer;
  StreamSubscription<VolumeKeyEvent>? _volumeSub;
  DateTime? _lastAcceptedPressAt;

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
  void open() {
    _cancelAll();
    _open = true;
    state = const KeyboardState();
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
    try {
      state = const KeyboardState();
    } catch (_) {
      // Provider already disposed or locked during unmount. Every open
      // starts from a fresh state anyway.
    }
  }

  /// Main_Activity onPause (requirements 14.5, 5.6). The buffer stays.
  void onAppPaused() {
    _cancelPageDebounce();
    _cancelMorseTimer();
    _playGen++;
    unawaited(_safe(_bridge.stopHaptics));
  }

  void _cancelAll() {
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
    final (next, effects) = KeyboardReducer.reduce(prev, event);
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
      case PulseMorse(:final text, :final afterCue):
        if (afterCue) {
          // Starts one inter-letter gap after the formatted-ready cue ends.
          _scheduleMorse(
            text,
            Duration(
              milliseconds:
                  _totalMs(KeyboardHapticSignatures.formattedReady()),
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
    if (!_open || state.mode != KeyboardMode.compose || state.showScreenOpen) {
      return;
    }
    final page = state.page;
    final cue = KeyboardHapticSignatures.pageNumberReady();
    _playWaveform(cue);
    ref.read(keyboardAnnouncementProvider.notifier).announce('Page $page of 11');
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
