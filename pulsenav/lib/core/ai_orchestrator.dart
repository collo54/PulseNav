import '../datamodels/app_remote_config.dart';
import '../datamodels/practice_deck.dart';
import '../datamodels/tactile_preferences.dart';
import 'app_exceptions.dart';


/// Dart-side policy only; inference runs in Kotlin. Pure, no Flutter or
/// Firebase imports.
class RemoteConfigResolver {
  const RemoteConfigResolver._();

  /// `ai_inference_mode` actually used for Smart Glance. ONLY_ON_DEVICE when
  /// cloud fallback is disabled (requirement 5.8).
  static String effectiveInferenceMode(AppRemoteConfig rc) =>
      rc.enableCloudFallback ? rc.aiInferenceMode : 'ONLY_ON_DEVICE';

  /// A debug override wins when set (requirement 6.11); otherwise
  /// [effectiveInferenceMode]. Never persists anything.
  static String resolveInferenceMode(AppRemoteConfig rc, {String? override}) =>
      override ?? effectiveInferenceMode(rc);

  /// Preferences win over Remote Config (5.9), then clamp to at least
  /// `morse_min_perceptible_ms` (5.10).
  static int effectiveMorseUnitMs(
    AppRemoteConfig rc,
    TactilePreferences? prefs,
  ) {
    final unit = prefs?.morseUnitMs ?? seedMorseUnitMs(rc);
    return unit < rc.morseMinPerceptibleMs ? rc.morseMinPerceptibleMs : unit;
  }

  /// The Remote Config unit clamped to 60..250 and to at least
  /// `morse_min_perceptible_ms`. Used for seeding and for users without
  /// stored preferences.
  static int seedMorseUnitMs(AppRemoteConfig rc) {
    final unit = rc.morseUnitMs.clamp(
      TactilePreferences.morseUnitMsMin,
      TactilePreferences.morseUnitMsMax,
    );
    final floored =
        unit < rc.morseMinPerceptibleMs ? rc.morseMinPerceptibleMs : unit;
    return floored.clamp(
      TactilePreferences.morseUnitMsMin,
      TactilePreferences.morseUnitMsMax,
    );
  }

  /// The preferences value when present, otherwise the default 6.0 (there is
  /// no Remote Config key for it).
  static double effectiveInterLetterGap(
    AppRemoteConfig rc,
    TactilePreferences? prefs,
  ) =>
      prefs?.interLetterGapMultiplier ??
      const TactilePreferences().interLetterGapMultiplier;
}

/// Why a deck failed validation. [promptIndex] is the zero-based index of the
/// lowest invalid prompt, or null for a prompt count error.
class DeckValidationError {
  const DeckValidationError(this.message, [this.promptIndex]);
  final String message;
  final int? promptIndex;

  DeckValidationException toException() =>
      DeckValidationException(message, promptIndex);

  @override
  bool operator ==(Object other) =>
      other is DeckValidationError &&
      other.message == message &&
      other.promptIndex == promptIndex;

  @override
  int get hashCode => Object.hash(message, promptIndex);

  @override
  String toString() => 'DeckValidationError($message, $promptIndex)';
}

/// Brings deck prompts into the exact shape the Security Rules require
/// (`^[A-Z0-9]+( [A-Z0-9]+){0,2}$`): uppercase, trimmed, runs of whitespace
/// collapsed to one space. Pure. Does not judge validity; [DeckValidator]
/// does that.
class DeckPromptNormalizer {
  const DeckPromptNormalizer._();

  static final RegExp _whitespace = RegExp(r'\s+');

  static String normalize(String prompt) =>
      prompt.trim().replaceAll(_whitespace, ' ').toUpperCase();

  static List<String> normalizePrompts(Iterable<String> prompts) =>
      [for (final p in prompts) normalize(p)];
}

/// Requirements 9.8 and 9.9. Same rules as
/// `FirestoreService.validateSharedPrompts`.
class DeckValidator {
  const DeckValidator._();

  static const int minPrompts = 1;
  static const int maxPrompts = 20;
  static final RegExp _word = RegExp(r'^[A-Z0-9]+$');

  /// Null when valid, otherwise the lowest invalid prompt index (or a count
  /// error when the list size is out of range). Never throws.
  static DeckValidationError? validate(List<String> prompts) {
    if (prompts.length < minPrompts || prompts.length > maxPrompts) {
      return const DeckValidationError(
          'A deck needs 1 to $maxPrompts prompts');
    }
    for (var i = 0; i < prompts.length; i++) {
      final words = prompts[i]
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final ok = words.isNotEmpty &&
          words.length <= PracticeDeck.maxPromptWords &&
          words.every(_word.hasMatch);
      if (!ok) return DeckValidationError('Prompt ${i + 1} is invalid', i);
    }
    return null;
  }

  /// Throws [DeckValidationException] when [validate] reports an error.
  static void validateOrThrow(List<String> prompts) {
    final error = validate(prompts);
    if (error != null) throw error.toException();
  }
}

/// One recorded press: held for [onMs], then released for [offMs] before the
/// next press (or the end of the recording).
class RawPress {
  const RawPress({required this.onMs, this.offMs = 0});
  final int onMs;
  final int offMs;
}

/// A quantized vibration pulse: on for [onMs], then off for [offMs].
class TouchPulse {
  const TouchPulse({required this.onMs, required this.offMs});
  final int onMs;
  final int offMs;

  @override
  bool operator ==(Object other) =>
      other is TouchPulse && other.onMs == onMs && other.offMs == offMs;

  @override
  int get hashCode => Object.hash(onMs, offMs);

  @override
  String toString() => 'TouchPulse($onMs, $offMs)';
}

/// Requirement 8.18: 10 ms resolution, at most 60 seconds, order preserved.
class TouchRecorder {
  const TouchRecorder._();

  static const int resolutionMs = 10;
  static const int maxTotalMs = 60000;

  /// Rounds each duration to the nearest 10 ms (negatives become 0) and cuts
  /// the sequence once the total reaches [maxTotalMs]; the pulse that crosses
  /// the limit is shortened. Presses that start after the limit are dropped.
  static List<TouchPulse> quantize(List<RawPress> presses) {
    final result = <TouchPulse>[];
    var remaining = maxTotalMs;
    for (final p in presses) {
      if (remaining <= 0) break;
      final on = _round(p.onMs).clamp(0, remaining);
      final off = _round(p.offMs).clamp(0, remaining - on);
      result.add(TouchPulse(onMs: on, offMs: off));
      remaining -= on + off;
    }
    return result;
  }

  static int _round(int ms) =>
      ms <= 0 ? 0 : ((ms + resolutionMs ~/ 2) ~/ resolutionMs) * resolutionMs;
}
