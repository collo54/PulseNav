import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/adaptive_deck_generator.dart';
import '../core/ai_orchestrator.dart';
import '../core/app_constants.dart';
import '../core/app_exceptions.dart';
import '../core/learning_metrics.dart';
import '../core/morse_codec.dart';
import '../datamodels/drill_attempt.dart';
import '../datamodels/morse_learning_profile.dart';
import '../datamodels/practice_deck.dart';
import '../services/document_paths.dart';
import '../services/firestore_service.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/morse_haptic_signatures.dart';
import 'auth_provider.dart';
import 'preferences_provider.dart';
import 'remote_config_provider.dart';

/// Quickstart prompts (requirement 8.1): E, T, A, then AT and EAT.
const List<String> kQuickstartPrompts = ['E', 'T', 'A', 'AT', 'EAT'];

/// Maximum Quickstart length (requirement 8.1).
const Duration kQuickstartMaxDuration = Duration(minutes: 2);

/// Progressive sentence drill (requirement 8.8). Ends at the full sentence.
const List<String> kSentenceDrillPrompts = [
  'T', 'H', 'E', 'C', 'A', 'S', 'K', //
  'THE', 'CAT', 'EATS',
  kFinalSentence,
];

/// The last prompt of the sentence drill.
const String kFinalSentence = 'THE CAT EATS THE CAKE';

/// Where the learner is in the curriculum.
enum SessionPhase {
  idle,
  quickstart,
  introduce,
  practice,
  blockTest,
  repetition,
  sentences,
  deckDrill,
  playback,
  touchRecording,
  complete,
}

/// Result of the last submitted answer.
enum AnswerFeedback { none, correct, incorrect }

/// Immutable view of a learning session for screens to render.
class LearningSessionState {
  const LearningSessionState({
    this.phase = SessionPhase.idle,
    this.profile = const MorseLearningProfile(),
    this.decks = const [],
    this.deckId = '',
    this.prompts = const [],
    this.promptIndex = 0,
    this.enteredText = '',
    this.currentSymbols = '',
    this.feedback = AnswerFeedback.none,
    this.attempts = 0,
    this.correctAnswers = 0,
    this.replays = 0,
    this.errorReplays = 0,
    this.blockTestCorrect = 0,
    this.blockTestTotal = 0,
    this.blockTestRestarts = 0,
    this.blockTestPassed,
    this.blockTestAccuracy,
    this.playSuffixOnly = false,
    this.playing = false,
    this.recordedPulses = const [],
    this.message,
  });

  final SessionPhase phase;

  /// In-memory learning profile (the source of truth during a session).
  final MorseLearningProfile profile;

  /// Practice decks of the signed-in user.
  final List<PracticeDeck> decks;

  /// Deck being drilled or played back, or ''.
  final String deckId;

  final List<String> prompts;
  final int promptIndex;

  /// Letters submitted so far for the current prompt (may hold word spaces).
  final String enteredText;

  /// Dots and dashes entered for the letter being built, for example `.-`.
  final String currentSymbols;

  final AnswerFeedback feedback;

  /// Answers submitted in this session and how many were exact.
  final int attempts;
  final int correctAnswers;

  /// Replays of the current prompt (user requested).
  final int replays;

  /// Automatic error replays of the current prompt (0 or 1).
  final int errorReplays;

  final int blockTestCorrect;
  final int blockTestTotal;

  /// How many times a failed Block Test restarted.
  final int blockTestRestarts;

  /// Null while a Block Test runs, then true or false once its last answer is in.
  final bool? blockTestPassed;
  final double? blockTestAccuracy;

  final bool playSuffixOnly;
  final bool playing;
  final List<TouchPulse> recordedPulses;

  /// Non-blocking message (for example a failed save), or null.
  final String? message;

  /// Prompt to show or play, or '' when there is none.
  String get currentPrompt =>
      promptIndex >= 0 && promptIndex < prompts.length ? prompts[promptIndex] : '';

  /// The current letter during Introduce, otherwise the first letter of the prompt.
  String get currentLetter {
    final p = currentPrompt;
    return p.isEmpty ? '' : p[0];
  }

  /// Letters not yet entered, used by Play Suffix Only.
  String get suffix =>
      LearningMetrics.suffixToReplay(currentPrompt, enteredText);

  /// True when answers are typed on the keypad in this phase.
  bool get acceptsInput =>
      feedback == AnswerFeedback.none &&
      (phase == SessionPhase.practice ||
          phase == SessionPhase.blockTest ||
          phase == SessionPhase.repetition ||
          phase == SessionPhase.quickstart ||
          phase == SessionPhase.sentences ||
          phase == SessionPhase.deckDrill);

  LearningSessionState copyWith({
    SessionPhase? phase,
    MorseLearningProfile? profile,
    List<PracticeDeck>? decks,
    String? deckId,
    List<String>? prompts,
    int? promptIndex,
    String? enteredText,
    String? currentSymbols,
    AnswerFeedback? feedback,
    int? attempts,
    int? correctAnswers,
    int? replays,
    int? errorReplays,
    int? blockTestCorrect,
    int? blockTestTotal,
    int? blockTestRestarts,
    bool? blockTestPassed,
    double? blockTestAccuracy,
    bool clearBlockTestResult = false,
    bool? playSuffixOnly,
    bool? playing,
    List<TouchPulse>? recordedPulses,
    String? message,
    bool clearMessage = false,
  }) =>
      LearningSessionState(
        phase: phase ?? this.phase,
        profile: profile ?? this.profile,
        decks: decks ?? this.decks,
        deckId: deckId ?? this.deckId,
        prompts: prompts ?? this.prompts,
        promptIndex: promptIndex ?? this.promptIndex,
        enteredText: enteredText ?? this.enteredText,
        currentSymbols: currentSymbols ?? this.currentSymbols,
        feedback: feedback ?? this.feedback,
        attempts: attempts ?? this.attempts,
        correctAnswers: correctAnswers ?? this.correctAnswers,
        replays: replays ?? this.replays,
        errorReplays: errorReplays ?? this.errorReplays,
        blockTestCorrect: blockTestCorrect ?? this.blockTestCorrect,
        blockTestTotal: blockTestTotal ?? this.blockTestTotal,
        blockTestRestarts: blockTestRestarts ?? this.blockTestRestarts,
        blockTestPassed:
            clearBlockTestResult ? null : (blockTestPassed ?? this.blockTestPassed),
        blockTestAccuracy: clearBlockTestResult
            ? null
            : (blockTestAccuracy ?? this.blockTestAccuracy),
        playSuffixOnly: playSuffixOnly ?? this.playSuffixOnly,
        playing: playing ?? this.playing,
        recordedPulses: recordedPulses ?? this.recordedPulses,
        message: clearMessage ? null : (message ?? this.message),
      );
}

/// Clock used for timestamps and response times. Override in tests.
final learningClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

/// Delay used to wait for the 1200 ms error buzz. Override in tests.
final learningDelayProvider = Provider<Future<void> Function(Duration)>(
  (ref) => (d) => Future<void>.delayed(d),
);

/// Random source for shuffles. Override in tests with a seeded [Random].
final learningRandomProvider = Provider<Random>((ref) => Random());

/// Curriculum state machine, drills, keypad input and `commitDrillAttempt`.
///
/// Reads every service through providers. All bridge calls catch
/// [PulseNavException]. Guests keep progress in memory only.
class LearningSessionNotifier extends Notifier<LearningSessionState> {
  StreamSubscription<MorseLearningProfile?>? _profileSub;
  StreamSubscription<List<PracticeDeck>>? _decksSub;
  bool _disposed = false;
  int _generation = 0;
  int _idCounter = 0;
  DateTime? _promptStartedAt;
  DateTime? _quickstartStartedAt;
  int _blockUnderTest = 0;
  List<String> _lastTestOrder = const [];
  Future<void> _lastCommit = Future<void>.value();

  // Touch recording.
  DateTime? _recStart;
  DateTime? _downAt;
  DateTime? _upAt;
  final List<int> _recOn = [];
  final List<int> _recOff = [];

  @override
  LearningSessionState build() {
    _disposed = false;
    final uid = ref.watch(authProvider.select((a) => a.value?.uid));
    ref.onDispose(() {
      _disposed = true;
      _profileSub?.cancel();
      _decksSub?.cancel();
    });
    if (uid != null) _watch(uid);
    return const LearningSessionState();
  }

  NativeBridgeService get _bridge => ref.read(nativeBridgeServiceProvider);
  DateTime _now() => ref.read(learningClockProvider)();
  Random get _random => ref.read(learningRandomProvider);

  /// Completes when the latest `commitDrillAttempt` call finished (for tests
  /// and for screens that want to wait before leaving).
  Future<void> get settled => _lastCommit;

  void _set(LearningSessionState s) {
    if (!_disposed) state = s;
  }

  void _watch(String uid) {
    try {
      final fs = ref.read(firestoreServiceProvider);
      _profileSub = fs
          .watchDocument<MorseLearningProfile>(
            DocumentPaths.learningProfile(uid),
            MorseLearningProfile.fromJson,
          )
          .listen(
        (p) {
          // Do not replace progress while a session is running.
          if (p == null || _disposed) return;
          if (state.phase == SessionPhase.idle ||
              state.phase == SessionPhase.complete) {
            state = state.copyWith(profile: p);
          }
        },
        onError: (Object e) => debugPrint('Learning profile watch failed: $e'),
      );
      _decksSub = fs
          .watchCollection<PracticeDeck>(
            DocumentPaths.practiceDecks(uid),
            PracticeDeck.fromJson,
          )
          .listen(
        (d) {
          if (!_disposed) state = state.copyWith(decks: d);
        },
        onError: (Object e) => debugPrint('Practice decks watch failed: $e'),
      );
    } catch (e) {
      debugPrint('Learning watch failed: $e');
    }
  }

  // ---- Starting sessions --------------------------------------------------

  /// Starts the current block of the profile at Introduce.
  Future<void> startCurrentBlock() async {
    final gen = ++_generation;
    await _startIntroduce(gen);
  }

  /// Quickstart: E, T, A, AT, EAT within [kQuickstartMaxDuration].
  Future<void> startQuickstart() async {
    final gen = ++_generation;
    _quickstartStartedAt = _now();
    _begin(SessionPhase.quickstart, kQuickstartPrompts);
    await _present(gen);
  }

  /// Progressive sentence drill ending at "THE CAT EATS THE CAKE".
  Future<void> startSentenceDrill() async {
    final gen = ++_generation;
    _begin(SessionPhase.sentences, kSentenceDrillPrompts);
    await _present(gen);
  }

  /// Types answers for each prompt of [deck].
  Future<void> startDeck(PracticeDeck deck) async {
    final gen = ++_generation;
    _begin(SessionPhase.deckDrill, deck.prompts, deckId: deck.id);
    await _present(gen);
  }

  /// Generates the adaptive deck from the in-memory profile (works offline).
  ///
  /// Signed-in users get the deck written with `adaptiveFocusLetters` in one
  /// batch; the write is not awaited, so it never blocks offline. Guests keep
  /// the deck in memory only. Returns null and sets [LearningSessionState.message]
  /// when generation fails, leaving the previous deck in place.
  Future<PracticeDeck?> generateAdaptiveDeck() async {
    final AdaptiveDeckResult result;
    try {
      result = AdaptiveDeckGenerator(random: ref.read(learningRandomProvider))
          .generate(state.profile, const AdaptiveDeckOptions(), _now());
    } on AdaptiveDeckException catch (e) {
      _set(state.copyWith(message: e.message));
      return null;
    }
    final deck = result.deck;
    _set(state.copyWith(
      profile: state.profile.copyWith(adaptiveFocusLetters: result.focusLetters),
      decks: [
        for (final d in state.decks)
          if (d.id != deck.id) d,
        deck,
      ],
      clearMessage: true,
    ));
    final uid = ref.read(authProvider).value?.uid;
    if (uid != null) {
      unawaited(ref
          .read(firestoreServiceProvider)
          .writeAdaptiveDeck(uid, deck, result.focusLetters)
          .catchError((Object e) {
        debugPrint('writeAdaptiveDeck failed: $e');
        if (!_disposed) {
          state = state.copyWith(
              message: 'The adaptive deck could not be saved to your account.');
        }
      }));
    }
    return deck;
  }

  /// Generates the adaptive deck and starts drilling it.
  Future<void> startAdaptiveDeck() async {
    final deck = await generateAdaptiveDeck();
    if (deck != null && !_disposed) await startDeck(deck);
  }

  /// Playback / Familiar-Text mode: each [next] pulses the next phrase.
  void startPlayback(PracticeDeck deck) {
    ++_generation;
    _begin(SessionPhase.playback, deck.prompts, deckId: deck.id, index: -1);
  }

  /// Sets Play Suffix Only (requirement 8.14).
  void setPlaySuffixOnly(bool value) =>
      _set(state.copyWith(playSuffixOnly: value));

  /// Stops haptics and returns to idle.
  Future<void> end() async {
    ++_generation;
    _set(state.copyWith(
      phase: SessionPhase.idle,
      prompts: const [],
      promptIndex: 0,
      enteredText: '',
      currentSymbols: '',
      feedback: AnswerFeedback.none,
      playing: false,
    ));
    await _stop();
  }

  void clearMessage() => _set(state.copyWith(clearMessage: true));

  // ---- Keypad -------------------------------------------------------------

  void enterDot() => _appendSymbol('.');

  void enterDash() => _appendSymbol('-');

  void _appendSymbol(String s) {
    if (!state.acceptsInput) return;
    _set(state.copyWith(currentSymbols: state.currentSymbols + s));
  }

  /// Inserts a word space (double tap of the Center zone).
  void space() {
    if (!state.acceptsInput) return;
    if (state.currentSymbols.isNotEmpty) _commitLetter();
    final t = state.enteredText;
    if (t.isEmpty || t.endsWith(' ')) return;
    _set(state.copyWith(enteredText: '$t '));
  }

  /// Removes the last dot or dash, or the last entered character.
  void backspace() {
    if (!state.acceptsInput) return;
    if (state.currentSymbols.isNotEmpty) {
      _set(state.copyWith(
        currentSymbols:
            state.currentSymbols.substring(0, state.currentSymbols.length - 1),
      ));
    } else if (state.enteredText.isNotEmpty) {
      _set(state.copyWith(
        enteredText:
            state.enteredText.substring(0, state.enteredText.length - 1),
      ));
    }
  }

  /// Clears the letter being built and keeps submitted letters (swipe).
  void clearCurrentLetter() {
    if (!state.acceptsInput) return;
    _set(state.copyWith(currentSymbols: ''));
  }

  /// Single tap of the Center zone. Submits the letter being built. The answer
  /// is evaluated once the entered text is as long as the prompt, or when the
  /// tap comes with no pending dots or dashes.
  Future<void> submit() async {
    if (!state.acceptsInput) return;
    if (state.currentSymbols.isNotEmpty) {
      _commitLetter();
      if (state.enteredText.length < state.currentPrompt.length) return;
    } else if (state.enteredText.trim().isEmpty) {
      return;
    }
    await _evaluate();
  }

  void _commitLetter() {
    final ch = MorseCodec.decode(state.currentSymbols);
    _set(state.copyWith(
      enteredText: state.enteredText + (ch.isEmpty ? '?' : ch),
      currentSymbols: '',
    ));
  }

  // ---- Replay -------------------------------------------------------------

  /// Top-half tap: replays the target prompt (only the suffix when Play
  /// Suffix Only is on).
  Future<void> replay() async {
    if (state.phase == SessionPhase.idle ||
        state.phase == SessionPhase.complete ||
        state.phase == SessionPhase.touchRecording) {
      return;
    }
    if (state.playSuffixOnly && state.acceptsInput) {
      return replaySuffixOnly();
    }
    final prompt = state.currentPrompt;
    if (prompt.isEmpty) return;
    _set(state.copyWith(replays: state.replays + 1));
    await _play(++_generation, prompt);
  }

  /// Replays only the letters not yet entered (requirement 8.14).
  Future<void> replaySuffixOnly() async {
    final suffix = state.suffix;
    if (suffix.trim().isEmpty) return;
    _set(state.copyWith(replays: state.replays + 1));
    await _play(++_generation, suffix.trim());
  }

  // ---- Advancing ----------------------------------------------------------

  /// Moves on: next letter in Introduce, next prompt after an answer, the
  /// Block Test outcome, or the next phrase in Playback.
  Future<void> next() async {
    final gen = ++_generation;
    switch (state.phase) {
      case SessionPhase.introduce:
        if (state.promptIndex + 1 >= state.prompts.length) {
          await _startPractice(gen);
        } else {
          _set(state.copyWith(promptIndex: state.promptIndex + 1));
          await _present(gen);
        }
      case SessionPhase.playback:
        if (state.promptIndex + 1 >= state.prompts.length) {
          _finish();
        } else {
          _set(state.copyWith(promptIndex: state.promptIndex + 1, replays: 0));
          await _play(gen, state.currentPrompt);
        }
      case SessionPhase.blockTest:
        if (state.feedback == AnswerFeedback.none) return;
        if (state.blockTestPassed == null) {
          _set(state.copyWith(promptIndex: state.promptIndex + 1));
          await _present(gen);
        } else if (state.blockTestPassed!) {
          await _afterBlockPassed(gen);
        } else {
          _set(state.copyWith(blockTestRestarts: state.blockTestRestarts + 1));
          await _startBlockTest(gen, restart: true);
        }
      case SessionPhase.practice:
      case SessionPhase.repetition:
      case SessionPhase.quickstart:
      case SessionPhase.sentences:
      case SessionPhase.deckDrill:
        if (state.feedback == AnswerFeedback.none) return;
        final last = state.promptIndex + 1 >= state.prompts.length;
        final timeUp = state.phase == SessionPhase.quickstart &&
            _quickstartStartedAt != null &&
            _now().difference(_quickstartStartedAt!) >= kQuickstartMaxDuration;
        if (last || timeUp) {
          if (state.phase == SessionPhase.practice) {
            await _startBlockTest(gen);
          } else if (state.phase == SessionPhase.repetition) {
            await _startIntroduce(gen);
          } else {
            _finish();
          }
        } else {
          _set(state.copyWith(promptIndex: state.promptIndex + 1));
          await _present(gen);
        }
      case SessionPhase.idle:
      case SessionPhase.complete:
      case SessionPhase.touchRecording:
        return;
    }
  }

  void _finish() => _set(state.copyWith(
        phase: SessionPhase.complete,
        feedback: AnswerFeedback.none,
        enteredText: '',
        currentSymbols: '',
        playing: false,
      ));

  // ---- Curriculum ---------------------------------------------------------

  Future<void> _startIntroduce(int gen) async {
    final index = state.profile.currentBlockIndex;
    final letters = kBlocks[index].split('');
    _begin(SessionPhase.introduce, letters);
    _set(state.copyWith(
        profile: state.profile.copyWith(currentPhase: LearningPhase.introduce)));
    await _present(gen);
  }

  Future<void> _startPractice(int gen) async {
    final letters = kBlocks[state.profile.currentBlockIndex].split('');
    final prompts = [...letters, ...letters]..shuffle(_random);
    _begin(SessionPhase.practice, prompts);
    _set(state.copyWith(
        profile: state.profile.copyWith(currentPhase: LearningPhase.practice)));
    await _present(gen);
  }

  Future<void> _startBlockTest(int gen, {bool restart = false}) async {
    _blockUnderTest = state.profile.currentBlockIndex;
    final letters = kBlocks[_blockUnderTest].split('');
    final prompts = _shuffledNew(letters, restart ? _lastTestOrder : const []);
    _lastTestOrder = prompts;
    final restarts = restart ? state.blockTestRestarts : 0;
    _begin(SessionPhase.blockTest, prompts);
    _set(state.copyWith(
      blockTestRestarts: restarts,
      profile: state.profile.copyWith(currentPhase: LearningPhase.blockTest),
    ));
    await _present(gen);
  }

  Future<void> _afterBlockPassed(int gen) async {
    final tested = _blockUnderTest;
    if (tested >= MorseLearningProfile.maxBlockIndex) {
      _finish();
      return;
    }
    // Every second block (blocks 2, 4, 6, 8) is followed by a cumulative
    // repetition of the unlocked letters (requirement 8.7).
    if ((tested + 1) % 2 == 0) {
      final letters = LearningMetrics.lettersThroughBlock(tested);
      final prompts = [...letters]..shuffle(_random);
      _begin(SessionPhase.repetition, prompts);
      _set(state.copyWith(
          profile:
              state.profile.copyWith(currentPhase: LearningPhase.repetitionPhase)));
      await _present(gen);
    } else {
      await _startIntroduce(gen);
    }
  }

  /// A new random order that differs from [previous] when possible.
  List<String> _shuffledNew(List<String> letters, List<String> previous) {
    var out = [...letters]..shuffle(_random);
    if (letters.toSet().length > 1) {
      for (var i = 0; i < 20 && listEquals(out, previous); i++) {
        out = [...letters]..shuffle(_random);
      }
    }
    return out;
  }

  void _begin(
    SessionPhase phase,
    List<String> prompts, {
    String deckId = '',
    int index = 0,
  }) {
    _set(state.copyWith(
      phase: phase,
      prompts: List.unmodifiable(prompts),
      promptIndex: index,
      deckId: deckId,
      enteredText: '',
      currentSymbols: '',
      feedback: AnswerFeedback.none,
      replays: 0,
      errorReplays: 0,
      blockTestCorrect: 0,
      blockTestTotal: 0,
      blockTestRestarts: 0,
      clearBlockTestResult: true,
      clearMessage: true,
    ));
  }

  /// Resets per-prompt state and plays the prompt.
  Future<void> _present(int gen) async {
    _set(state.copyWith(
      enteredText: '',
      currentSymbols: '',
      feedback: AnswerFeedback.none,
      replays: 0,
      errorReplays: 0,
    ));
    _promptStartedAt = _now();
    await _play(gen, state.currentPrompt);
  }

  // ---- Answers ------------------------------------------------------------

  Future<void> _evaluate() async {
    final expected = state.currentPrompt.toUpperCase();
    final responded = state.enteredText.trim().toUpperCase();
    final exact = responded == expected;
    final now = _now().toUtc();
    final started = _promptStartedAt ?? now;
    final ms = now.difference(started).inMilliseconds;
    final uid = ref.read(authProvider).value?.uid;
    final phase = state.phase;

    final attempt = DrillAttempt(
      id: _newId(uid, now),
      deckId: state.deckId,
      drillType: _drillType(phase),
      expectedText: expected,
      respondedText: responded,
      isExactMatch: exact,
      normalizedLevenshtein:
          LearningMetrics.normalizedLevenshtein(expected, responded),
      wordLength: expected.replaceAll(' ', '').length,
      responseDurationMs: ms < 0 ? 0 : ms,
      playbackReplays: state.replays + state.errorReplays,
      unitMsUsed: _unitMs(),
      timestamp: now,
    );

    final before = state.profile;
    var profile = LearningMetrics.applyAttempt(before, attempt);
    var testCorrect = state.blockTestCorrect;
    var testTotal = state.blockTestTotal;
    bool? passed;
    double? accuracy;

    if (phase == SessionPhase.blockTest) {
      testTotal += 1;
      if (exact) testCorrect += 1;
      if (testTotal >= state.prompts.length) {
        accuracy = testCorrect / testTotal;
        final rate = ref.read(remoteConfigProvider).learningBlockPassRate;
        passed = LearningMetrics.blockPassed(accuracy, rate);
        profile = LearningMetrics.applyBlockResult(profile, accuracy, rate);
      }
    }
    if (phase == SessionPhase.sentences &&
        exact &&
        expected == kFinalSentence &&
        !profile.completedSentences.contains(expected)) {
      profile = profile
          .copyWith(completedSentences: [...profile.completedSentences, expected]);
    }

    // Set state first so the corrective buzz below starts at once.
    _set(state.copyWith(
      profile: profile,
      feedback: exact ? AnswerFeedback.correct : AnswerFeedback.incorrect,
      attempts: state.attempts + 1,
      correctAnswers: state.correctAnswers + (exact ? 1 : 0),
      blockTestCorrect: testCorrect,
      blockTestTotal: testTotal,
      blockTestPassed: passed,
      blockTestAccuracy: accuracy,
      errorReplays: exact ? 0 : 1,
    ));
    _lastCommit = _commit(uid, attempt, before, profile);

    if (!exact) {
      final gen = ++_generation;
      await _errorBuzzAndReplay(gen, expected, responded);
    }
  }

  /// 1200 ms error buzz, then one replay of the correct letter (8.5).
  Future<void> _errorBuzzAndReplay(
    int gen,
    String expected,
    String responded,
  ) async {
    final buzz = MorseHapticSignatures.resetSwipeBuzz();
    try {
      await _bridge.pulseRawWaveform(buzz.timings, buzz.amplitudes);
    } on PulseNavException catch (e) {
      _set(state.copyWith(message: e.message));
    }
    await ref.read(learningDelayProvider)(
        Duration(milliseconds: MorseHapticSignatures.resetMs));
    if (gen != _generation) return;
    await _play(gen, _letterToReplay(expected, responded));
  }

  String _letterToReplay(String expected, String responded) {
    for (var i = 0; i < expected.length; i++) {
      if (i >= responded.length || expected[i] != responded[i]) {
        return expected[i] == ' ' ? expected : expected[i];
      }
    }
    return expected;
  }

  /// Saves the attempt and profile. The in-memory profile is applied at once
  /// so offline play continues (Firestore completes the write later). If the
  /// write fails the previous profile is restored and a message is shown.
  Future<void> _commit(
    String? uid,
    DrillAttempt attempt,
    MorseLearningProfile before,
    MorseLearningProfile after,
  ) async {
    if (uid == null) return; // Guest: progress stays in memory.
    try {
      await ref
          .read(firestoreServiceProvider)
          .commitDrillAttempt(uid, attempt, after);
    } catch (e) {
      debugPrint('commitDrillAttempt failed: $e');
      if (_disposed) return;
      state = state.copyWith(
        profile: identical(state.profile, after) ? before : state.profile,
        message: 'Progress could not be saved. It will not be kept.',
      );
    }
  }

  DrillType _drillType(SessionPhase p) => switch (p) {
        SessionPhase.quickstart => DrillType.quickstart,
        SessionPhase.repetition => DrillType.repetition,
        SessionPhase.sentences => DrillType.sentenceExercise,
        SessionPhase.deckDrill => DrillType.wordRecognition,
        SessionPhase.playback => DrillType.touchPlayback,
        _ => DrillType.blockLetter,
      };

  String _newId(String? uid, DateTime now) {
    final id = '${uid == null ? 'guest' : 'a'}_${now.microsecondsSinceEpoch}_${_idCounter++}';
    return id.length > DrillAttempt.idMaxLength
        ? id.substring(0, DrillAttempt.idMaxLength)
        : id;
  }

  // ---- Touch recording (8.18) ---------------------------------------------

  /// Begins capturing press-and-hold timing.
  void startTouchRecording() {
    ++_generation;
    _recStart = _now();
    _downAt = null;
    _upAt = null;
    _recOn.clear();
    _recOff.clear();
    _set(state.copyWith(
      phase: SessionPhase.touchRecording,
      recordedPulses: const [],
      prompts: const [],
      promptIndex: 0,
      feedback: AnswerFeedback.none,
    ));
  }

  /// Finger down on the recording surface.
  void touchDown() {
    if (state.phase != SessionPhase.touchRecording || _downAt != null) return;
    final now = _now();
    if (_expired(now)) {
      stopTouchRecording();
      return;
    }
    if (_upAt != null && _recOff.isNotEmpty) {
      _recOff[_recOff.length - 1] = now.difference(_upAt!).inMilliseconds;
    }
    _downAt = now;
  }

  /// Finger up on the recording surface.
  void touchUp() {
    if (state.phase != SessionPhase.touchRecording || _downAt == null) return;
    final now = _now();
    _recOn.add(now.difference(_downAt!).inMilliseconds);
    _recOff.add(0);
    _downAt = null;
    _upAt = now;
    if (_expired(now)) stopTouchRecording();
  }

  bool _expired(DateTime now) =>
      _recStart != null &&
      now.difference(_recStart!).inMilliseconds >= TouchRecorder.maxTotalMs;

  /// Ends the recording and stores the quantized pulses (10 ms, at most 60 s).
  List<TouchPulse> stopTouchRecording() {
    if (_downAt != null) touchUp();
    final pulses = TouchRecorder.quantize([
      for (var i = 0; i < _recOn.length; i++)
        RawPress(onMs: _recOn[i], offMs: _recOff[i]),
    ]);
    _set(state.copyWith(phase: SessionPhase.complete, recordedPulses: pulses));
    return pulses;
  }

  /// Replays the user's own rhythm as vibration.
  Future<void> replayTouchRecording() async {
    final wave = _touchWaveform(state.recordedPulses);
    if (wave.timings.isEmpty) return;
    ++_generation;
    try {
      await _bridge.pulseRawWaveform(wave.timings, wave.amplitudes);
    } on PulseNavException catch (e) {
      _set(state.copyWith(message: e.message));
    }
  }

  HapticWaveform _touchWaveform(List<TouchPulse> pulses) {
    final amp = ref.read(preferencesProvider).dashAmplitude;
    final timings = <int>[];
    final amps = <int>[];
    for (final p in pulses) {
      if (p.onMs > 0) {
        timings.add(p.onMs);
        amps.add(amp);
      }
      if (p.offMs > 0 && timings.isNotEmpty) {
        if (amps.last == 0) {
          timings[timings.length - 1] += p.offMs;
        } else {
          timings.add(p.offMs);
          amps.add(0);
        }
      }
    }
    return HapticWaveform(timings, amps);
  }

  // ---- Haptics ------------------------------------------------------------

  int _unitMs() {
    final rc = ref.read(remoteConfigProvider);
    return RemoteConfigResolver.effectiveMorseUnitMs(
      rc,
      ref.read(hasStoredPreferencesProvider)
          ? ref.read(preferencesProvider)
          : null,
    );
  }

  Future<void> _play(int gen, String text) async {
    final t = text.trim();
    if (t.isEmpty) return;
    final p = ref.read(preferencesProvider);
    final rc = ref.read(remoteConfigProvider);
    _set(state.copyWith(playing: true));
    try {
      await _bridge.pulseMorse(
        text: t,
        unitMs: _unitMs(),
        charGapMultiplier: RemoteConfigResolver.effectiveInterLetterGap(rc, p),
        wordGapMultiplier: p.wordGapMultiplier,
        dotAmplitude: p.dotAmplitude,
        dashAmplitude: p.dashAmplitude,
      );
    } on PulseNavException catch (e) {
      if (gen == _generation) _set(state.copyWith(message: e.message));
    } finally {
      if (gen == _generation) _set(state.copyWith(playing: false));
    }
  }

  Future<void> _stop() async {
    try {
      await _bridge.stopHaptics();
    } on PulseNavException catch (e) {
      _set(state.copyWith(message: e.message));
    }
  }
}

final learningSessionProvider =
    NotifierProvider<LearningSessionNotifier, LearningSessionState>(
  LearningSessionNotifier.new,
);
