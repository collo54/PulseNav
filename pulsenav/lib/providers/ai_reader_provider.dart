import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/app_exceptions.dart';
import '../core/low_confidence.dart';
import '../core/morse_codec.dart';
import '../core/playback_gate.dart';
import '../core/volume_key_action.dart';
import '../datamodels/app_remote_config.dart';
import '../datamodels/route_event.dart';
import '../datamodels/scan_session_record.dart';
import '../datamodels/tactile_category.dart';
import '../datamodels/tactile_preferences.dart';
import '../datamodels/tactile_read_result.dart';
import '../datamodels/volume_key_event.dart';
import '../services/document_paths.dart';
import '../services/firestore_service.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/morse_haptic_signatures.dart';
import 'auth_provider.dart';
import 'inference_override_provider.dart';
import 'preferences_provider.dart';
import 'remote_config_provider.dart';
import 'telemetry_provider.dart';

/// Hold time for a locked finger to trigger a Spell pulse (requirement 7.16).
const Duration kSpellHoldDuration = Duration(milliseconds: 800);

/// Movement budget for a Spell hold, in logical pixels (requirement 7.16).
const double kSpellHoldMaxMovementPx = 10;

/// Clock used to time the playback gate after a volume key press. Tests
/// override it with a fake clock.
final aiReaderClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

/// Waits for a duration before gated playback. Tests override it to record
/// the requested delay without waiting.
final aiReaderSleepProvider = Provider<Future<void> Function(Duration)>(
  (ref) =>
      (Duration d) => Future<void>.delayed(d),
);

/// State of the reader.
class ReaderState {
  const ReaderState({
    this.mode = ReadingMode.smartGlance,
    this.playing = false,
    this.busy = false,
    this.deepVerifyBusy = false,
    this.lastResult,
    this.lastError,
    this.lowConfidence = false,
  });

  /// True when the last Smart Glance result was low confidence (requirement
  /// 2.29). The card then shows "Could not read. Try Deep Verify".
  final bool lowConfidence;

  /// Spell or Smart Glance.
  final ReadingMode mode;

  /// True while a prefix or Morse pattern is being played.
  final bool playing;

  /// True while a Smart Glance or Deep Verify request is running.
  final bool busy;

  /// True only while a Deep Verify request runs (drives the DEEP VERIFY pill).
  final bool deepVerifyBusy;

  /// Last distilled result, or null.
  final TactileReadResult? lastResult;

  /// Message of the last bridge failure, or null.
  final String? lastError;

  ReaderState copyWith({
    ReadingMode? mode,
    bool? playing,
    bool? busy,
    bool? deepVerifyBusy,
    TactileReadResult? lastResult,
    String? lastError,
    bool? lowConfidence,
    bool clearError = false,
  }) =>
      ReaderState(
        lowConfidence: lowConfidence ?? this.lowConfidence,
        mode: mode ?? this.mode,
        playing: playing ?? this.playing,
        busy: busy ?? this.busy,
        deepVerifyBusy: deepVerifyBusy ?? this.deepVerifyBusy,
        lastResult: lastResult ?? this.lastResult,
        lastError: clearError ? null : (lastError ?? this.lastError),
      );
}

/// AI_Reader_Provider: Spell, Smart Glance and Deep Verify triggers, category
/// prefix, Morse playback, session recording and tap-to-stop.
///
/// Reads every service through providers, so tests override them with fakes.
/// All bridge calls catch [PulseNavException]s from `app_exceptions.dart`.
class AiReaderNotifier extends Notifier<ReaderState> {
  int _generation = 0;
  int _idCounter = 0;

  @override
  ReaderState build() => const ReaderState();

  NativeBridgeService get _bridge => ref.read(nativeBridgeServiceProvider);

  /// Switches between Spell and Smart Glance and tells the native side.
  Future<void> setMode(ReadingMode mode) async {
    state = state.copyWith(mode: mode);
    try {
      await _bridge.setReadingMode(mode == ReadingMode.spell ? 'spell' : 'glance');
    } on PulseNavException catch (e) {
      state = state.copyWith(lastError: e.message);
    }
  }

  /// Spell mode single tap. While playback is active the tap stops it
  /// instead (requirement 7.17); the next tap plays again.
  Future<void> onSpellTap(String word) async {
    if (state.playing) {
      await stopPlayback();
      return;
    }
    await pulseWord(word);
  }

  /// Spell mode hold. Pulses [word] only when the finger stayed locked for
  /// [kSpellHoldDuration] with under [kSpellHoldMaxMovementPx] of movement.
  Future<void> onSpellHold(
    String word, {
    required Duration held,
    required double movementPx,
  }) async {
    if (held < kSpellHoldDuration || movementPx >= kSpellHoldMaxMovementPx) {
      return;
    }
    await onSpellTap(word);
  }

  /// Pulses [word] in Morse using the current preferences and Remote Config.
  Future<void> pulseWord(String word, {TactileCategory? category}) async {
    final text = word.trim();
    if (text.isEmpty) return;
    final gen = ++_generation;
    await _play(gen, text, category: category);
  }

  /// Stops haptics at once and allows playback again (requirement 7.17).
  Future<void> stopPlayback() async {
    _generation++;
    state = state.copyWith(playing: false);
    try {
      await _bridge.stopHaptics();
    } on PulseNavException catch (e) {
      state = state.copyWith(lastError: e.message);
    }
  }

  /// Smart Glance trigger (two-finger double tap).
  /// With [deepVerify] true this is a Deep Verify request. Ignored while
  /// another request is running.
  Future<void> runSmartGlance({bool deepVerify = false}) =>
      _runGlance(deepVerify: deepVerify);

  /// Deep Verify trigger (72dp button or two-finger 800 ms press). Ignored
  /// while another Smart Glance or Deep Verify request is running.
  Future<void> triggerDeepVerify() => _runGlance(deepVerify: true);

  /// Time of the last accepted volume key press whose result has not started
  /// playing yet. Set only for SmartGlance and DeepVerify decisions.
  DateTime? _pressAt;

  /// One volume key press (requirements 7.26 to 7.30). Volume Up runs Smart
  /// Glance and Volume Down runs Deep Verify, in Spell and Smart Glance mode.
  Future<void> onVolumeKey(VolumeKeyEvent event) async {
    final action = VolumeKeyAction.decide(
      direction: event.direction,
      repeatCount: event.repeatCount,
      otherKeyDown: event.otherKeyDown,
      playing: state.playing,
      busy: state.busy,
    );
    switch (action) {
      case VolumeKeyActionKind.ignore:
        return;
      case VolumeKeyActionKind.stopPlayback:
        await stopPlayback();
      case VolumeKeyActionKind.busy:
        unawaited(_playRaw(MorseHapticSignatures.busyBuzz()));
      case VolumeKeyActionKind.smartGlance:
      case VolumeKeyActionKind.deepVerify:
        _pressAt = ref.read(aiReaderClockProvider)();
        // Sent before the request, so the tick starts within 50 ms.
        unawaited(_playRaw(MorseHapticSignatures.pressConfirm()));
        await _runGlance(deepVerify: action == VolumeKeyActionKind.deepVerify);
    }
  }

  /// Plays a short pattern without waiting for it. Never throws.
  Future<void> _playRaw(HapticWaveform w) async {
    try {
      await _bridge.pulseRawWaveform(w.timings, w.amplitudes);
    } on PulseNavException catch (e) {
      state = state.copyWith(lastError: e.message);
    } catch (e) {
      debugPrint('haptic failed: ${e.runtimeType}');
    }
  }

  /// Waits out the playback gate for a result that follows a volume key
  /// press. Returns false when a newer action replaced this one meanwhile.
  Future<bool> _passGate(int gen, DateTime? pressAt) async {
    if (pressAt == null) return true;
    final delay = PlaybackGate.delayBeforePlayback(
      pressAt,
      ref.read(aiReaderClockProvider)(),
    );
    if (delay > Duration.zero) await ref.read(aiReaderSleepProvider)(delay);
    return gen == _generation;
  }

  Future<void> _runGlance({required bool deepVerify}) async {
    // Taken at once so a failed or ignored request never leaves a stale gate.
    final pressAt = _pressAt;
    _pressAt = null;
    if (state.busy) return;
    if (state.playing) await stopPlayback();
    final gen = ++_generation;
    state = state.copyWith(
      busy: true,
      deepVerifyBusy: deepVerify,
      clearError: true,
    );
    try {
      final rc = ref.read(remoteConfigProvider);
      final prefs = ref.read(preferencesProvider);
      final override =
          kDebugMode ? ref.read(inferenceModeOverrideProvider) : null;
      final Map<String, dynamic> raw;
      try {
        raw = await _bridge.runSmartGlance(
          useCloudFallback: rc.enableCloudFallback,
          maxWords: rc.maxDistilledWords,
          deepVerify: deepVerify,
          cloudModel: deepVerify ? rc.deepVerifyModel : rc.cloudFallbackModel,
          inferenceMode: deepVerify
              ? InferenceModeName.PREFER_IN_CLOUD.name
              : RemoteConfigResolver.resolveInferenceMode(
                  rc,
                  override: override?.name,
                ),
          // Deep Verify always ignores the override (requirement 6.22).
          inferenceModeOverride: deepVerify ? null : override?.name,
        );
      } on PulseNavException catch (e) {
        state = state.copyWith(lastError: e.message);
        return;
      }
      final result = _toResult(raw, rc);
      final low =
          !deepVerify && LowConfidence.isLowConfidence(result.distilledText, result.confidence);
      state = state.copyWith(lastResult: result, lowConfidence: low);
      if (await _passGate(gen, pressAt)) {
        if (low) {
          await _playHint(gen);
        } else {
          await _play(gen, result.distilledText,
              category: result.category, prefs: prefs, rc: rc);
        }
      }
      _record(result);
    } finally {
      state = state.copyWith(busy: false, deepVerifyBusy: false);
    }
  }

  TactileReadResult _toResult(Map<String, dynamic> raw, AppRemoteConfig rc) {
    final now = DateTime.now().toUtc();
    final frame = ref.read(telemetryProvider).value;
    // Prefer the request-time text from native; fall back to telemetry.
    final nativeSnippet = raw['rawOcrSnippet'];
    final json = <String, dynamic>{
      ...raw,
      'id': 'scan_${now.microsecondsSinceEpoch}_${_idCounter++}',
      'readingMode': ReadingMode.smartGlance.name,
      'rawOcrSnippet': (nativeSnippet is String && nativeSnippet.isNotEmpty)
          ? nativeSnippet
          : (frame?.ocrSnippet ?? ''),
      'createdAt': now.toIso8601String(),
    };
    final parsed = TactileReadResult.fromJson(json);
    return parsed.copyWith(
      morsePreview: MorseCodec.toMorseString(parsed.distilledText),
    );
  }

  /// Plays the "try Deep Verify" hint instead of prefix and Morse.
  Future<void> _playHint(int gen) async {
    state = state.copyWith(playing: true);
    try {
      final hint = MorseHapticSignatures.tryDeepVerifyHint();
      await _bridge.pulseRawWaveform(hint.timings, hint.amplitudes);
      await Future<void>.delayed(
        Duration(milliseconds: hint.timings.fold<int>(0, (a, b) => a + b)),
      );
    } on PulseNavException catch (e) {
      if (gen == _generation) state = state.copyWith(lastError: e.message);
    } finally {
      if (gen == _generation) state = state.copyWith(playing: false);
    }
  }

  /// Category_Prefix (when enabled), then Morse. Stops quietly when a newer
  /// action (a stop or a new request) replaced this one.
  Future<void> _play(
    int gen,
    String text, {
    TactileCategory? category,
    TactilePreferences? prefs,
    AppRemoteConfig? rc,
  }) async {
    final TactilePreferences p = prefs ?? ref.read(preferencesProvider);
    final AppRemoteConfig cfg = rc ?? ref.read(remoteConfigProvider);
    state = state.copyWith(playing: true);
    try {
      if (category != null && p.categoryPrefixEnabled) {
        final prefix = MorseHapticSignatures.categoryPrefix(category);
        if (prefix.timings.isNotEmpty) {
          await _bridge.pulseRawWaveform(prefix.timings, prefix.amplitudes);
          // Native pulses return at once; wait so Morse does not cut it off.
          await Future<void>.delayed(
            Duration(milliseconds: prefix.timings.fold<int>(0, (a, b) => a + b)),
          );
          if (gen != _generation) return;
        }
      }
      await _bridge.pulseMorse(
        text: text,
        // No stored prefs (guest or first run): Remote Config supplies the unit.
        unitMs: RemoteConfigResolver.effectiveMorseUnitMs(
          cfg,
          ref.read(hasStoredPreferencesProvider) ? p : null,
        ),
        charGapMultiplier: RemoteConfigResolver.effectiveInterLetterGap(cfg, p),
        wordGapMultiplier: p.wordGapMultiplier,
        dotAmplitude: p.dotAmplitude,
        dashAmplitude: p.dashAmplitude,
      );
    } on PulseNavException catch (e) {
      if (gen == _generation) state = state.copyWith(lastError: e.message);
    } finally {
      if (gen == _generation) state = state.copyWith(playing: false);
    }
  }

  /// Replays the last result (category prefix, then Morse) without a new AI
  /// request, and increments `replayCount` of the stored session. Does
  /// nothing when there is no result. Tapping while playing stops playback.
  Future<void> replayLast() async {
    final last = state.lastResult;
    if (last == null) return;
    if (state.playing) {
      await stopPlayback();
      return;
    }
    final updated = last.copyWith(replayCount: last.replayCount + 1);
    state = state.copyWith(lastResult: updated);
    _recordReplay(updated);
    final gen = ++_generation;
    if (state.lowConfidence) {
      await _playHint(gen);
      return;
    }
    await _play(gen, last.distilledText, category: last.category);
  }

  /// Writes the new replay count. Skipped for guests; never awaited and
  /// never throws.
  void _recordReplay(TactileReadResult result) {
    final uid = ref.read(authProvider).value?.uid;
    if (uid == null) return;
    try {
      unawaited(
        ref
            .read(firestoreServiceProvider)
            .updateDocument(
              DocumentPaths.scanSession(uid, result.id),
              {'replayCount': result.replayCount},
            )
            .catchError((Object e) {
          debugPrint('replayCount update failed: $e');
        }),
      );
    } catch (e) {
      debugPrint('replayCount update failed: $e');
    }
  }

  /// Saves the session. Skipped for guests (no uid). Never awaited and never
  /// throws, so offline writes and failures do not block playback.
  void _record(TactileReadResult result) {
    final uid = ref.read(authProvider).value?.uid;
    if (uid == null) return;
    try {
      unawaited(
        ref
            .read(firestoreServiceProvider)
            .recordScanSession(uid, ScanSessionRecord(result))
            .catchError((Object e) {
          debugPrint('recordScanSession failed: $e');
        }),
      );
    } catch (e) {
      debugPrint('recordScanSession failed: $e');
    }
  }
}

final aiReaderProvider =
    NotifierProvider<AiReaderNotifier, ReaderState>(AiReaderNotifier.new);
