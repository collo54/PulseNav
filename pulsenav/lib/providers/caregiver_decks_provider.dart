import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/app_exceptions.dart';
import '../core/week_track.dart';
import '../core/weekly_summary_calculator.dart';
import '../datamodels/drill_attempt.dart';
import '../datamodels/practice_deck.dart';
import '../services/document_paths.dart';
import '../services/firestore_service.dart';
import 'auth_provider.dart';
import 'learning_session_provider.dart';

/// Practice decks of the signed-in user (empty while signed out).
final practiceDecksProvider = StreamProvider<List<PracticeDeck>>((ref) {
  final uid = ref.watch(authProvider.select((a) => a.value?.uid));
  if (uid == null) return Stream.value(const <PracticeDeck>[]);
  return ref.watch(firestoreServiceProvider).watchCollection<PracticeDeck>(
        DocumentPaths.practiceDecks(uid),
        PracticeDeck.fromJson,
      );
});

/// Collapses a shared deck that is listed twice. A deck you published
/// (`custom_*` id, with a share code) and the copy made by importing that same
/// code (`shared_<code>` id) carry one share code. The first deck of each
/// share code is kept, preferring the original over the `shared_` copy. Decks
/// without a share code are never merged. Display only: no data changes.
List<PracticeDeck> dedupeDecks(List<PracticeDeck> decks) {
  final out = <PracticeDeck>[];
  final indexByCode = <String, int>{};
  for (final d in decks) {
    final code = d.shareCode;
    if (code == null) {
      out.add(d);
      continue;
    }
    final at = indexByCode[code];
    if (at == null) {
      indexByCode[code] = out.length;
      out.add(d);
    } else if (out[at].id.startsWith('shared_') &&
        !d.id.startsWith('shared_')) {
      out[at] = d;
    }
  }
  return out;
}

/// Outcome message shown by the Caregiver Decks screen.
@immutable
class CaregiverDecksState {
  const CaregiverDecksState({
    this.busy = false,
    this.message,
    this.isError = false,
    this.invalidPromptIndex,
    this.lastShareCode,
    this.summary,
    this.weekPracticed,
  });

  final bool busy;
  final String? message;
  final bool isError;

  /// Zero-based index (among the non-blank editor lines) of the first invalid
  /// prompt, or null.
  final int? invalidPromptIndex;
  final String? lastShareCode;
  final WeeklySummary? summary;

  /// Monday-first flags of the days of the current local calendar week with
  /// at least one drill attempt. A read-only derivation of local attempts;
  /// never persisted.
  final List<bool>? weekPracticed;

  CaregiverDecksState copyWith({
    bool? busy,
    Object? message = _unset,
    bool? isError,
    Object? invalidPromptIndex = _unset,
    Object? lastShareCode = _unset,
    Object? summary = _unset,
    Object? weekPracticed = _unset,
  }) =>
      CaregiverDecksState(
        busy: busy ?? this.busy,
        message: identical(message, _unset) ? this.message : message as String?,
        isError: isError ?? this.isError,
        invalidPromptIndex: identical(invalidPromptIndex, _unset)
            ? this.invalidPromptIndex
            : invalidPromptIndex as int?,
        lastShareCode: identical(lastShareCode, _unset)
            ? this.lastShareCode
            : lastShareCode as String?,
        summary: identical(summary, _unset)
            ? this.summary
            : summary as WeeklySummary?,
        weekPracticed: identical(weekPracticed, _unset)
            ? this.weekPracticed
            : weekPracticed as List<bool>?,
      );

  static const Object _unset = Object();
}

class CaregiverDecksController extends Notifier<CaregiverDecksState> {
  static const String shareAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  static final RegExp _shareCodePattern =
      RegExp('^[$shareAlphabet]{${FirestoreService.shareCodeLength}}\$');

  @override
  CaregiverDecksState build() => const CaregiverDecksState();

  String? get _uid => ref.read(authProvider).value?.uid;
  FirestoreService get _fs => ref.read(firestoreServiceProvider);

  /// Splits editor text into prompts (one per line, blank lines ignored) and
  /// normalizes them (uppercase, single spaces).
  static List<String> promptsFromText(String text) => DeckPromptNormalizer
      .normalizePrompts(text.split('\n').where((l) => l.trim().isNotEmpty));

  /// Normalizes then validates. Returns null when valid.
  static DeckValidationError? validateText(String text) =>
      DeckValidator.validate(promptsFromText(text));

  /// Resolves the first invalid prompt for display. Returns true when valid.
  bool _validate(List<String> prompts) {
    final error = DeckValidator.validate(prompts);
    if (error == null) {
      state = state.copyWith(invalidPromptIndex: null);
      return true;
    }
    state = state.copyWith(
      message: error.promptIndex == null
          ? error.message
          : 'Prompt ${error.promptIndex! + 1} is invalid. Use 1 to 3 words '
              'of letters A to Z and digits 0 to 9.',
      isError: true,
      invalidPromptIndex: error.promptIndex,
    );
    return false;
  }

  PracticeDeck _draft({
    PracticeDeck? existing,
    required String title,
    required String description,
    required List<String> prompts,
  }) =>
      PracticeDeck(
        id: existing?.id ?? 'custom_${ref.read(learningClockProvider)().microsecondsSinceEpoch}',
        title: title.trim(),
        description: description.trim(),
        prompts: prompts,
        targetLetters: existing?.targetLetters ?? const [],
        sourceType: existing?.sourceType ?? DeckSourceType.caregiverCurated,
        shareCode: existing?.shareCode,
        updatedAt: ref.read(learningClockProvider)().toUtc(),
      );

  /// Validates and saves a custom deck. Nothing is written when invalid.
  Future<PracticeDeck?> saveDeck({
    PracticeDeck? existing,
    required String title,
    required String description,
    required String promptText,
  }) async {
    final uid = _uid;
    final prompts = promptsFromText(promptText);
    if (!_validate(prompts)) return null;
    if (uid == null) return _fail('Sign-in is not ready yet. Try again.');
    if (title.trim().isEmpty) return _fail('Enter a deck title.');
    state = state.copyWith(busy: true);
    try {
      final saved = await _fs.saveCustomDeck(
        uid,
        _draft(
            existing: existing,
            title: title,
            description: description,
            prompts: prompts),
      );
      state = state.copyWith(
          busy: false, message: 'Deck saved.', isError: false);
      return saved;
    } on DeckValidationException catch (e) {
      return _fail(e.message);
    } catch (e) {
      debugPrint('Saving deck failed: $e');
      return _fail('Could not save the deck.');
    }
  }

  /// Validates, saves and publishes the deck, then shows the share code.
  Future<String?> publishDeck({
    PracticeDeck? existing,
    required String title,
    required String description,
    required String promptText,
  }) async {
    final uid = _uid;
    final prompts = promptsFromText(promptText);
    if (!_validate(prompts)) return null;
    if (uid == null) {
      _fail('Sign-in is not ready yet. Try again.');
      return null;
    }
    if (title.trim().isEmpty) {
      _fail('Enter a deck title.');
      return null;
    }
    state = state.copyWith(busy: true);
    try {
      final draft = _draft(
          existing: existing,
          title: title,
          description: description,
          prompts: prompts);
      final code = await _fs.publishSharedDeck(uid, draft);
      await _fs.saveCustomDeck(uid, draft.copyWith(shareCode: code));
      state = state.copyWith(
        busy: false,
        message: 'Published. Share code $code',
        isError: false,
        lastShareCode: code,
      );
      return code;
    } on DeckValidationException catch (e) {
      _fail(e.message);
    } catch (e) {
      debugPrint('Publishing deck failed: $e');
      _fail('Could not publish the deck.');
    }
    return null;
  }

  /// Imports a shared deck by its 6-character code.
  Future<bool> importByCode(String input) async {
    final code = input.trim().toUpperCase();
    if (!_shareCodePattern.hasMatch(code)) {
      _fail('A share code has 6 characters, letters and digits only.');
      return false;
    }
    final uid = _uid;
    if (uid == null) {
      _fail('Sign-in is not ready yet. Try again.');
      return false;
    }
    state = state.copyWith(busy: true);
    try {
      final deck = await _fs.importCaregiverDeckByCode(uid, code);
      state = state.copyWith(
        busy: false,
        message: 'Imported "${deck.title}".',
        isError: false,
        invalidPromptIndex: null,
      );
      return true;
    } on DeckNotFoundException {
      _fail('No deck found for code $code.');
    } on DeckValidationException catch (e) {
      _fail('That shared deck is invalid: ${e.message}.');
    } catch (e) {
      debugPrint('Importing deck failed: $e');
      _fail('Could not import the deck.');
    }
    return false;
  }

  /// Computes the summary for the past 7 days from local `drill_attempts`
  /// and writes it. Computation does not depend on the write succeeding.
  Future<void> refreshWeeklySummary() async {
    final uid = _uid;
    if (uid == null) return;
    try {
      final attempts = await _fs.queryCollection<DrillAttempt>(
        DocumentPaths.drillAttempts(uid),
        DrillAttempt.fromJson,
      );
      final now = ref.read(learningClockProvider)();
      final summary = WeeklySummaryCalculator.compute(attempts, now);
      state = state.copyWith(
        summary: summary,
        weekPracticed:
            WeekTrack.practicedDays(attempts.map((a) => a.timestamp), now),
      );
      await _fs.writeWeeklySummary(uid, summary);
    } catch (e) {
      debugPrint('Weekly summary failed: $e');
    }
  }

  PracticeDeck? _fail(String message) {
    state = state.copyWith(busy: false, message: message, isError: true);
    return null;
  }
}

final caregiverDecksControllerProvider =
    NotifierProvider<CaregiverDecksController, CaregiverDecksState>(
  CaregiverDecksController.new,
);
