import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/message_disclosures.dart';
import '../datamodels/route_event.dart';

/// AI_Summary_Consent (requirement 3.14): unanswered until the user presses
/// "Use AI summaries" / "Keep messages on this phone" or the "AI summaries"
/// switch.
enum AiSummaryConsent { unanswered, on, off }

/// Inference_Mode for summary requests: only an explicit `on` allows the
/// cloud fallback (requirement 15.10, 15.13).
InferenceModeName inferenceModeFor(AiSummaryConsent consent) =>
    consent == AiSummaryConsent.on
        ? InferenceModeName.PREFER_ON_DEVICE
        : InferenceModeName.ONLY_ON_DEVICE;

class MessageConsentState {
  final AiSummaryConsent summaryConsent;

  /// Hash of the Prominent_Disclosure the answer was given under.
  final String? disclosureVersion;

  /// STRETCH "AI recipient assist" switch, off by default.
  final bool recipientAssist;

  const MessageConsentState({
    this.summaryConsent = AiSummaryConsent.unanswered,
    this.disclosureVersion,
    this.recipientAssist = false,
  });

  MessageConsentState copyWith({
    AiSummaryConsent? summaryConsent,
    String? disclosureVersion,
    bool? recipientAssist,
  }) =>
      MessageConsentState(
        summaryConsent: summaryConsent ?? this.summaryConsent,
        disclosureVersion: disclosureVersion ?? this.disclosureVersion,
        recipientAssist: recipientAssist ?? this.recipientAssist,
      );

  @override
  bool operator ==(Object other) =>
      other is MessageConsentState &&
      other.summaryConsent == summaryConsent &&
      other.disclosureVersion == disclosureVersion &&
      other.recipientAssist == recipientAssist;

  @override
  int get hashCode =>
      Object.hash(summaryConsent, disclosureVersion, recipientAssist);
}

/// Source of the preferences store. Tests override it.
final messageConsentPrefsProvider = Provider<Future<SharedPreferences>>(
  (ref) => SharedPreferences.getInstance(),
);

/// Owns AI_Summary_Consent and the recipient-assist switch in local
/// `SharedPreferences` (settings only; no message or contact content).
///
/// State is `unanswered` until [load] completes. A stored answer made under a
/// different Prominent_Disclosure version resets to unanswered with the
/// recipient-assist switch off, and that reset is persisted (requirement
/// 15.10).
class MessageConsentNotifier extends Notifier<MessageConsentState> {
  static const String consentKey = 'message_consent.ai_summary';
  static const String versionKey = 'message_consent.disclosure_version';
  static const String assistKey = 'message_consent.recipient_assist';

  late final Future<void> _ready;

  /// Completes once the stored value has been read and version-checked.
  Future<void> get ready => _ready;

  @override
  MessageConsentState build() {
    _ready = load();
    return const MessageConsentState();
  }

  /// Reads the stored value and applies the disclosure-version check. Call on
  /// every screen open as well.
  Future<void> load() async {
    final SharedPreferences prefs;
    try {
      prefs = await ref.read(messageConsentPrefsProvider);
    } catch (_) {
      return; // Stay unanswered: the safe default.
    }
    final storedVersion = prefs.getString(versionKey);
    final storedConsent = _parse(prefs.getString(consentKey));
    if (storedVersion != ProminentDisclosure.version) {
      final hadAnswer = storedConsent != AiSummaryConsent.unanswered ||
          (prefs.getBool(assistKey) ?? false);
      state = const MessageConsentState();
      if (hadAnswer || storedVersion != null) {
        await _persist(prefs, state);
      }
      return;
    }
    state = MessageConsentState(
      summaryConsent: storedConsent,
      disclosureVersion: storedVersion,
      recipientAssist: prefs.getBool(assistKey) ?? false,
    );
  }

  /// Stores an answer (button or switch) under the current disclosure version.
  Future<void> setConsent(AiSummaryConsent consent) async {
    if (consent == AiSummaryConsent.unanswered) return;
    state = state.copyWith(
      summaryConsent: consent,
      disclosureVersion: ProminentDisclosure.version,
    );
    await _writeCurrent();
  }

  /// STRETCH "AI recipient assist" switch.
  Future<void> setRecipientAssist(bool value) async {
    state = state.copyWith(
      recipientAssist: value,
      disclosureVersion: ProminentDisclosure.version,
    );
    await _writeCurrent();
  }

  Future<void> _writeCurrent() async {
    try {
      await _persist(await ref.read(messageConsentPrefsProvider), state);
    } catch (_) {
      // Keep the in-memory value; persistence is retried on the next write.
    }
  }

  static Future<void> _persist(
    SharedPreferences prefs,
    MessageConsentState s,
  ) async {
    if (s.summaryConsent == AiSummaryConsent.unanswered) {
      await prefs.remove(consentKey);
    } else {
      await prefs.setString(consentKey, s.summaryConsent.name);
    }
    final version = s.disclosureVersion;
    if (version == null) {
      await prefs.remove(versionKey);
    } else {
      await prefs.setString(versionKey, version);
    }
    await prefs.setBool(assistKey, s.recipientAssist);
  }

  static AiSummaryConsent _parse(String? raw) {
    for (final c in AiSummaryConsent.values) {
      if (c.name == raw) return c;
    }
    return AiSummaryConsent.unanswered;
  }
}

final messageConsentProvider =
    NotifierProvider<MessageConsentNotifier, MessageConsentState>(
  MessageConsentNotifier.new,
);
