import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_orchestrator.dart';
import '../core/app_exceptions.dart';
import '../core/weekly_summary_calculator.dart';
import '../datamodels/drill_attempt.dart';
import '../datamodels/morse_learning_profile.dart';
import '../datamodels/practice_deck.dart';
import '../datamodels/scan_session_record.dart';
import '../datamodels/tactile_preferences.dart';
import 'document_paths.dart';

/// The documents written by [FirestoreService.seedIfNeeded]: tactile prefs,
/// a learning profile with Block 0 unlocked (A, F, K) and the starter decks.
class SeedBundle {
  const SeedBundle({
    required this.prefs,
    required this.profile,
    required this.decks,
  });

  final TactilePreferences prefs;
  final MorseLearningProfile profile;
  final List<PracticeDeck> decks;

  static const String quickstartDeckId = 'starter_quickstart';
  static const String sentenceDeckId = 'starter_mio_sentence';

  /// Defaults per requirement 9.1. [now] is used as `updatedAt` of the decks.
  ///
  /// [morseUnitMs] is the effective Remote Config unit
  /// (`RemoteConfigResolver.seedMorseUnitMs`); it is clamped to 60..250.
  factory SeedBundle.defaults({DateTime? now, int? morseUnitMs}) {
    final t = (now ?? DateTime.now()).toUtc();
    return SeedBundle(
      prefs: morseUnitMs == null
          ? const TactilePreferences()
          : TactilePreferences(morseUnitMs: morseUnitMs).copyWith(),
      profile: const MorseLearningProfile(
        unlockedLetters: MorseLearningProfile.defaultUnlockedLetters,
      ),
      decks: [
        PracticeDeck(
          id: quickstartDeckId,
          title: '2-Min Quickstart: A, T, E',
          description: 'Short words from the letters A, T and E.',
          prompts: const ['A', 'T', 'E', 'AT', 'ATE', 'EAT', 'TEA', 'TAT'],
          targetLetters: const ['A', 'T', 'E'],
          sourceType: DeckSourceType.builtIn,
          updatedAt: t,
        ),
        PracticeDeck(
          id: sentenceDeckId,
          title: 'MIO Sentence: THE CAT EATS THE CAKE',
          description: 'The sentence THE CAT EATS THE CAKE, a few words at a time.',
          prompts: const ['THE CAT', 'CAT EATS', 'THE CAKE', 'EATS THE CAKE'],
          targetLetters: const ['T', 'H', 'E', 'C', 'A', 'K', 'S'],
          sourceType: DeckSourceType.builtIn,
          updatedAt: t,
        ),
      ],
    );
  }
}

class FirestoreService {
  /// [applySettings] sets [settings] on [db]. Firestore only accepts settings
  /// before first use, so create the service once per [FirebaseFirestore].
  FirestoreService([FirebaseFirestore? db, bool applySettings = true])
      : _db = db ?? FirebaseFirestore.instance {
    if (applySettings) _db.settings = settings;
  }

  final FirebaseFirestore _db;

  /// Offline persistence with an unlimited cache. The only place these are set.
  static Settings get settings => const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );

  static const String _shareAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  static const int shareCodeLength = 6;
  static const int maxSharedPrompts = 20;
  static final RegExp _promptWord = RegExp(r'^[A-Z0-9]+$');

  // ---- Generic typed access -------------------------------------------

  Stream<T?> watchDocument<T>(
    String path,
    T Function(Map<String, dynamic>) from,
  ) =>
      _db.doc(path).snapshots().map((s) {
        final data = s.data();
        return s.exists && data != null ? from(data) : null;
      });

  Future<void> setDocument<T>(
    String path,
    T value,
    Map<String, dynamic> Function(T) to, {
    bool merge = false,
  }) =>
      _db.doc(path).set(to(value), SetOptions(merge: merge));

  Future<void> updateDocument(String path, Map<String, dynamic> fields) =>
      _db.doc(path).update(fields);

  Stream<List<T>> watchCollection<T>(
    String path,
    T Function(Map<String, dynamic>) from, {
    Query<Map<String, dynamic>> Function(Query<Map<String, dynamic>>)? build,
  }) =>
      _query(path, build)
          .snapshots()
          .map((s) => [for (final d in s.docs) from(d.data())]);

  Future<List<T>> queryCollection<T>(
    String path,
    T Function(Map<String, dynamic>) from, {
    Query<Map<String, dynamic>> Function(Query<Map<String, dynamic>>)? build,
  }) async {
    final s = await _query(path, build).get();
    return [for (final d in s.docs) from(d.data())];
  }

  Query<Map<String, dynamic>> _query(
    String path,
    Query<Map<String, dynamic>> Function(Query<Map<String, dynamic>>)? build,
  ) {
    final Query<Map<String, dynamic>> base = _db.collection(path);
    return build == null ? base : build(base);
  }

  // ---- Domain operations ----------------------------------------------

  /// Writes the attempt and the updated profile in one batch. On failure
  /// neither document is written and the error propagates to the caller.
  Future<void> commitDrillAttempt(
    String uid,
    DrillAttempt attempt,
    MorseLearningProfile profile,
  ) {
    final batch = _db.batch()
      ..set(_db.doc(DocumentPaths.drillAttempt(uid, attempt.id)),
          attempt.toJson())
      ..set(_db.doc(DocumentPaths.learningProfile(uid)), profile.toJson());
    return batch.commit();
  }

  Future<void> recordScanSession(String uid, ScanSessionRecord record) =>
      _db
          .doc(DocumentPaths.scanSession(uid, record.id))
          .set(record.toJson());

  /// Seeds prefs, profile and starter decks in one batch (four documents with
  /// the default bundle) when no learning profile exists yet. The existence
  /// check reads the local cache first. A failed batch writes nothing, so the
  /// next start seeds again.
  Future<void> seedIfNeeded(String uid, [SeedBundle? seed]) async {
    final profileRef = _db.doc(DocumentPaths.learningProfile(uid));
    if (await _exists(profileRef)) return;

    final bundle = seed ?? SeedBundle.defaults();
    final batch = _db.batch()
      ..set(_db.doc(DocumentPaths.tactilePrefs(uid)), bundle.prefs.toJson())
      ..set(profileRef, bundle.profile.toJson());
    for (final deck in bundle.decks) {
      batch.set(_db.doc(DocumentPaths.practiceDeck(uid, deck.id)), deck.toJson());
    }
    await batch.commit();
  }

  Future<bool> _exists(DocumentReference<Map<String, dynamic>> ref) async {
    try {
      final cached = await ref.get(const GetOptions(source: Source.cache));
      if (cached.exists) return true;
    } on FirebaseException {
      // Not in the cache; fall through to the default source.
    }
    final snap = await ref.get();
    return snap.exists;
  }

  /// Writes the adaptive deck and updates `adaptiveFocusLetters` in one batch.
  Future<void> writeAdaptiveDeck(
    String uid,
    PracticeDeck deck,
    List<String> focus,
  ) {
    final batch = _db.batch()
      ..set(_db.doc(DocumentPaths.practiceDeck(uid, deck.id)), deck.toJson())
      ..set(
        _db.doc(DocumentPaths.learningProfile(uid)),
        {'adaptiveFocusLetters': focus},
        SetOptions(merge: true),
      );
    return batch.commit();
  }

  /// Validates [deck], then writes it to `shared_decks/{code}` with the
  /// creator uid. A deck without a share code gets a generated one.
  /// Returns the share code used.
  Future<String> publishSharedDeck(String uid, PracticeDeck deck) async {
    final prompts = DeckPromptNormalizer.normalizePrompts(deck.prompts);
    validateSharedPrompts(prompts);
    final code = deck.shareCode ?? generateShareCode();
    final json = deck.copyWith(shareCode: code, prompts: prompts).toJson()
      ..['creatorUid'] = uid;
    await _db.doc(DocumentPaths.sharedDeck(code)).set(json);
    return code;
  }

  /// Copies `shared_decks/{shareCode}` into the practice decks of [uid].
  /// Throws [DeckNotFoundException] (and writes nothing) when it is missing,
  /// or [DeckValidationException] when the stored deck is invalid.
  Future<PracticeDeck> importCaregiverDeckByCode(
    String uid,
    String shareCode,
  ) async {
    final snap = await _db.doc(DocumentPaths.sharedDeck(shareCode)).get();
    final data = snap.data();
    if (!snap.exists || data == null) throw const DeckNotFoundException();

    final raw = data['prompts'];
    final prompts = raw is List
        ? [
            for (final p in raw)
              p is String ? DeckPromptNormalizer.normalize(p) : p,
          ]
        : raw;
    validateSharedPrompts(prompts);
    final deck = PracticeDeck.fromJson({...data, 'prompts': prompts}).copyWith(
      id: 'shared_$shareCode',
      shareCode: shareCode,
      sourceType: DeckSourceType.caregiverCurated,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db
        .doc(DocumentPaths.practiceDeck(uid, deck.id))
        .set(deck.toJson());
    return deck;
  }

  /// Saves a custom deck to the user's practice decks. Prompts are normalized
  /// (uppercase, single spaces) and validated first; nothing is written when
  /// invalid ([DeckValidationException]).
  Future<PracticeDeck> saveCustomDeck(String uid, PracticeDeck deck) async {
    final prompts = DeckPromptNormalizer.normalizePrompts(deck.prompts);
    validateSharedPrompts(prompts);
    final saved = deck.copyWith(prompts: prompts);
    await _db
        .doc(DocumentPaths.practiceDeck(uid, saved.id))
        .set(saved.toJson());
    return saved;
  }

  /// Writes the weekly summary to `users/{uid}/weekly_summaries/{weekId}`.
  Future<void> writeWeeklySummary(String uid, WeeklySummary summary) => _db
      .doc(DocumentPaths.weeklySummary(uid, summary.weekId))
      .set(summary.toJson());

  /// Requirement 9.8: 1 to 20 prompts, each 1 to 3 words of A-Z and 0-9.
  /// Throws [DeckValidationException] naming the first invalid prompt.
  static void validateSharedPrompts(Object? prompts) {
    if (prompts is! List || prompts.isEmpty || prompts.length > maxSharedPrompts) {
      throw const DeckValidationException(
          'A deck needs 1 to $maxSharedPrompts prompts');
    }
    for (var i = 0; i < prompts.length; i++) {
      final p = prompts[i];
      final words = p is String
          ? p.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList()
          : const <String>[];
      final ok = words.isNotEmpty &&
          words.length <= PracticeDeck.maxPromptWords &&
          words.every(_promptWord.hasMatch);
      if (!ok) {
        throw DeckValidationException('Prompt ${i + 1} is invalid', i);
      }
    }
  }

  static String generateShareCode([Random? random]) {
    final r = random ?? Random.secure();
    return String.fromCharCodes([
      for (var i = 0; i < shareCodeLength; i++)
        _shareAlphabet.codeUnitAt(r.nextInt(_shareAlphabet.length)),
    ]);
  }
}

final firestoreServiceProvider = Provider<FirestoreService>(
  (ref) => FirestoreService(),
);
