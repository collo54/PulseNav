import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_constants.dart';
import '../datamodels/practice_deck.dart';
import '../providers/learning_session_provider.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/accessible_control.dart';
import '../ui/widgets/editorial_card.dart';
import '../ui/widgets/morse_glyphs.dart';
import '../ui/widgets/progress_track.dart';
import '../ui/widgets/screen_title.dart';
import '../ui/widgets/three_zone_morse_keypad.dart';
import 'morse_cheat_sheet_screen.dart';
import 'onboarding_screen.dart';

/// Learn Morse Drill screen. Reads [learningSessionProvider] only.
///
/// Idle: a menu with Quickstart, current block, sentence drill, practice
/// decks, Playback and Touch Recording. Running: the top half replays the
/// prompt on tap (requirement 8.13) and the bottom half hosts the keypad.
class LearnMorseScreen extends ConsumerStatefulWidget {
  const LearnMorseScreen({super.key});

  @override
  ConsumerState<LearnMorseScreen> createState() => _LearnMorseScreenState();
}

class _LearnMorseScreenState extends ConsumerState<LearnMorseScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref
          .read(tactileFeedbackProvider)
          .navigatedTo(PrimaryDestination.learnMorseDrill));
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: const ScreenTitle(PrimaryDestination.learnMorseDrill),
      ),
      body: const SafeArea(child: LearningDrillView(showMenu: true)),
    );
  }
}

/// Shared drill body used by [LearnMorseScreen] and the onboarding Quickstart.
///
/// When [showMenu] is false and the session is idle, [idleBuilder] (or an
/// empty box) is shown instead of the menu.
class LearningDrillView extends ConsumerWidget {
  const LearningDrillView({super.key, this.showMenu = false, this.idleBuilder});

  final bool showMenu;
  final WidgetBuilder? idleBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(learningSessionProvider.select((s) => s.phase));
    if (phase == SessionPhase.idle) {
      if (showMenu) return const _Menu();
      return idleBuilder?.call(context) ?? const SizedBox.shrink();
    }
    return const _ActiveSession();
  }
}

// ---------------------------------------------------------------------------
// Menu

class _Menu extends ConsumerWidget {
  const _Menu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppColorPalette.of(context);
    final s = ref.watch(learningSessionProvider);
    final n = ref.read(learningSessionProvider.notifier);
    final haptic = ref.read(tactileFeedbackProvider).tactileConfirm;
    final onboardingDone =
        ref.watch(onboardingCompletedProvider).value ?? true;
    final block = s.profile.currentBlockIndex.clamp(0, kBlocks.length - 1);
    final blockLetters = kBlocks[block].split('').join(', ');
    final unlocked = s.profile.unlockedLetters.join(', ');

    Widget gap() => const SizedBox(height: AppSpacing.sm);

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        Semantics(
          container: true,
          label: 'Progress. Block ${block + 1} of ${kBlocks.length}. '
              'Letters in this block $blockLetters. Unlocked letters $unlocked.',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Block ${block + 1} of ${kBlocks.length}',
                  style: _headline(palette)),
              const SizedBox(height: AppSpacing.xxs),
              _BlockPath(letters: kBlocks[block]),
              const SizedBox(height: AppSpacing.xxs),
              Text('Unlocked: $unlocked', style: _body(palette)),
            ],
          ),
        ),
        if (s.message != null) ...[gap(), _MessageLine(text: s.message!)],
        gap(),
        const _CheatSheetPill(),
        gap(),
        if (!onboardingDone) ...[
          AccessibleControl(
            label: 'Start 2-minute Quickstart',
            icon: Icons.flash_on,
            stateText: 'Recommended',
            edgeAction: true,
            onPressedHaptic: haptic,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const OnboardingScreen(),
            )),
          ),
          gap(),
        ],
        AccessibleControl(
          label: 'Continue block ${block + 1}',
          icon: Icons.play_arrow,
          stateText: 'Start',
          edgeAction: true,
          onPressedHaptic: haptic,
          onPressed: () => unawaited(n.startCurrentBlock()),
        ),
        gap(),
        AccessibleControl(
          label: 'Quickstart: E, T, A, AT, EAT',
          icon: Icons.flash_on,
          stateText: 'Start',
          onPressedHaptic: haptic,
          onPressed: () => unawaited(n.startQuickstart()),
        ),
        gap(),
        AccessibleControl(
          label: 'Sentence drill',
          icon: Icons.short_text,
          stateText: 'Start',
          onPressedHaptic: haptic,
          onPressed: () => unawaited(n.startSentenceDrill()),
        ),
        gap(),
        AccessibleControl(
          label: 'Practice my mistakes',
          icon: Icons.auto_fix_high,
          stateText: 'Start',
          onPressedHaptic: haptic,
          onPressed: () => unawaited(n.startAdaptiveDeck()),
        ),
        gap(),
        AccessibleControl(
          label: 'Touch recording',
          icon: Icons.fiber_manual_record,
          stateText: 'Start',
          onPressedHaptic: haptic,
          onPressed: n.startTouchRecording,
        ),
        gap(),
        AccessibleControl(
          label: 'Play Suffix Only',
          icon: Icons.skip_next,
          selected: s.playSuffixOnly,
          stateText: s.playSuffixOnly ? 'On' : 'Off',
          onPressedHaptic: haptic,
          onPressed: () => n.setPlaySuffixOnly(!s.playSuffixOnly),
        ),
        gap(),
        Text('Practice decks', style: _headline(palette)),
        if (s.decks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Text('No decks yet.', style: _body(palette)),
          ),
        for (final PracticeDeck d in s.decks) ...[
          gap(),
          Semantics(
            container: true,
            label: 'Deck ${d.title}',
            child: EditorialCard(
              child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(d.title,
                    style: AppTypography.cardTitle
                        .copyWith(color: palette.ink)),
                const SizedBox(height: AppSpacing.xxs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    AccessibleControl(
                      label: 'Drill ${d.title}',
                      icon: Icons.keyboard,
                      stateText: 'Type',
                      onPressedHaptic: haptic,
                      onPressed: () => unawaited(n.startDeck(d)),
                    ),
                    AccessibleControl(
                      label: 'Playback ${d.title}',
                      icon: Icons.vibration,
                      stateText: 'Feel',
                      onPressedHaptic: haptic,
                      onPressed: () => n.startPlayback(d),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),
        ],
      ],
    );
  }
}

TextStyle _headline(AppColorPalette p) =>
    AppTypography.cardTitle.copyWith(color: p.ink, fontSize: 22);

TextStyle _body(AppColorPalette p) =>
    AppTypography.body.copyWith(color: p.inkSecondary);

/// "Cheat sheet" pill (requirement 10.38). Pushes the cheat sheet as a route
/// above the screen, so a running drill session is not touched and opening it
/// is not an answer (requirement 10.46).
class _CheatSheetPill extends ConsumerWidget {
  const _CheatSheetPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AccessibleControl(
      label: 'Cheat sheet',
      icon: Icons.menu_book,
      stateText: 'Open',
      onPressedHaptic: ref.read(tactileFeedbackProvider).tactileConfirm,
      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const MorseCheatSheetScreen(),
      )),
    );
  }
}

/// Block letters as small pastel tiles (requirement 10.21).
class _BlockPath extends StatelessWidget {
  const _BlockPath({required this.letters});

  final String letters;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    return ExcludeSemantics(
      child: Wrap(
        spacing: AppSpacing.xxs,
        runSpacing: AppSpacing.xxs,
        children: [
          for (final ch in letters.split(''))
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: p.pastelLime,
                borderRadius: AppSpacing.borderRadiusSegment,
                border: Border.all(color: p.outline, width: p.outlineWidth),
              ),
              child: Text(
                ch,
                style: AppTypography.pill.copyWith(color: p.onFill(p.pastelLime)),
              ),
            ),
        ],
      ),
    );
  }
}

class _MessageLine extends StatelessWidget {
  const _MessageLine({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Semantics(
      liveRegion: true,
      container: true,
      label: 'Notice: $text',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: palette.textPrimary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(text,
                style: TextStyle(color: palette.textPrimary, fontSize: 16)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Active session

String _phaseLabel(SessionPhase p) => switch (p) {
      SessionPhase.idle => 'Idle',
      SessionPhase.quickstart => 'Quickstart',
      SessionPhase.introduce => 'Introduce',
      SessionPhase.practice => 'Practice',
      SessionPhase.blockTest => 'Block Test',
      SessionPhase.repetition => 'Repetition',
      SessionPhase.sentences => 'Sentence drill',
      SessionPhase.deckDrill => 'Deck drill',
      SessionPhase.playback => 'Playback',
      SessionPhase.touchRecording => 'Touch recording',
      SessionPhase.complete => 'Complete',
    };

class _ActiveSession extends ConsumerWidget {
  const _ActiveSession();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(learningSessionProvider);
    final n = ref.read(learningSessionProvider.notifier);
    final haptic = ref.read(tactileFeedbackProvider).tactileConfirm;
    final canReplay = s.phase != SessionPhase.complete &&
        s.phase != SessionPhase.touchRecording;

    // Keypad phases give the keypad a 2:3 share; the others size the bottom
    // panel to its content so the scrollable top panel gets the rest.
    final keypadPhase = s.phase == SessionPhase.practice ||
        s.phase == SessionPhase.blockTest ||
        s.phase == SessionPhase.repetition ||
        s.phase == SessionPhase.quickstart ||
        s.phase == SessionPhase.sentences ||
        s.phase == SessionPhase.deckDrill ||
        s.phase == SessionPhase.touchRecording;
    final bottom = _BottomHalf(state: s, haptic: haptic);

    return Column(
      children: [
        Expanded(
          flex: 3,
          child: Semantics(
            container: true,
            button: canReplay,
            label: canReplay ? 'Replay prompt. Tap to feel it again.' : null,
            onTap: canReplay ? () => unawaited(n.replay()) : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: canReplay ? () => unawaited(n.replay()) : null,
              child: SizedBox.expand(child: _TopHalf(state: s)),
            ),
          ),
        ),
        if (keypadPhase) Expanded(flex: 2, child: bottom) else bottom,
      ],
    );
  }
}

class _TopHalf extends ConsumerWidget {
  const _TopHalf({required this.state});
  final LearningSessionState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppColorPalette.of(context);
    final n = ref.read(learningSessionProvider.notifier);
    final haptic = ref.read(tactileFeedbackProvider).tactileConfirm;
    final s = state;
    final block = s.profile.currentBlockIndex.clamp(0, kBlocks.length - 1);
    final inBlock = s.phase == SessionPhase.introduce ||
        s.phase == SessionPhase.practice ||
        s.phase == SessionPhase.blockTest ||
        s.phase == SessionPhase.repetition;
    final total = s.prompts.length;
    final shown = total == 0 ? 0 : (s.promptIndex + 1).clamp(0, total);
    final showPrompt = s.phase == SessionPhase.introduce ||
        s.phase == SessionPhase.playback ||
        s.feedback != AnswerFeedback.none;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_phaseLabel(s.phase), style: _headline(palette)),
          if (inBlock) ...[
            const SizedBox(height: AppSpacing.xxs),
            Semantics(
              container: true,
              label: 'Block ${block + 1} of ${kBlocks.length}. '
                  'Letters ${kBlocks[block].split('').join(', ')}',
              excludeSemantics: true,
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Block ${block + 1} of ${kBlocks.length}',
                      style: _body(palette)),
                  _BlockPath(letters: kBlocks[block]),
                ],
              ),
            ),
          ],
          if (total > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            ProgressTrack(total: total, currentIndex: s.promptIndex),
            ExcludeSemantics(
              child: Text('Prompt $shown of $total', style: _body(palette)),
            ),
          ],
          if (showPrompt && s.currentPrompt.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Semantics(
                label: 'Prompt ${s.currentPrompt}',
                excludeSemantics: true,
                child: Text(s.currentPrompt,
                    style: AppTypography.heroReadout
                        .copyWith(color: palette.ink)),
              ),
            ),
          if (s.phase != SessionPhase.touchRecording &&
              s.phase != SessionPhase.complete &&
              s.phase != SessionPhase.playback) ...[
            Semantics(
              container: true,
              excludeSemantics: true,
              label: 'You entered: '
                  '${s.enteredText.isEmpty ? 'nothing' : s.enteredText}'
                  '${s.currentSymbols.isEmpty ? '' : ', ${s.currentSymbols.split('').map((c) => c == '.' ? 'dot' : 'dash').join(' ')}'}',
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                      s.enteredText.isEmpty
                          ? 'You entered'
                          : 'You entered ${s.enteredText}',
                      style: _body(palette).copyWith(color: palette.ink)),
                  EnteredMorseRing(symbols: s.currentSymbols),
                ],
              ),
            ),
          ],
          if (s.feedback != AnswerFeedback.none)
            _FeedbackLine(state: s),
          if (s.phase == SessionPhase.blockTest && s.blockTestPassed != null)
            _BlockResultLine(state: s),
          if (s.phase == SessionPhase.complete) _CompleteLine(state: s),
          if (s.message != null) _MessageLine(text: s.message!),
          const SizedBox(height: AppSpacing.xs),
          Text('Tap here to replay the prompt.', style: _body(palette)),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              const _CheatSheetPill(),
              if (s.phase != SessionPhase.complete &&
                  s.phase != SessionPhase.touchRecording)
                AccessibleControl(
                  label: 'Play Suffix Only',
                  icon: Icons.skip_next,
                  selected: s.playSuffixOnly,
                  stateText: s.playSuffixOnly ? 'On' : 'Off',
                  onPressedHaptic: haptic,
                  onPressed: () => n.setPlaySuffixOnly(!s.playSuffixOnly),
                ),
              AccessibleControl(
                label: 'End session',
                icon: Icons.stop_circle_outlined,
                stateText: 'Stop',
                onPressedHaptic: haptic,
                onPressed: () => unawaited(n.end()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeedbackLine extends StatelessWidget {
  const _FeedbackLine({required this.state});
  final LearningSessionState state;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final ok = state.feedback == AnswerFeedback.correct;
    final text = ok
        ? 'Correct'
        : 'Incorrect. The answer is ${state.currentPrompt}.';
    return Semantics(
      liveRegion: true,
      container: true,
      label: text,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(ok ? Icons.check_circle : Icons.cancel,
                color: ok ? palette.textPrimary : palette.danger, size: 28),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(text,
                  style: TextStyle(
                      color: ok ? palette.textPrimary : palette.danger,
                      fontSize: 20,
                      fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

class _BlockResultLine extends StatelessWidget {
  const _BlockResultLine({required this.state});
  final LearningSessionState state;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final passed = state.blockTestPassed == true;
    final pct = ((state.blockTestAccuracy ?? 0) * 100).round();
    final fill = passed ? palette.pastelMint : palette.calloutCream;
    final fg = palette.onFill(fill);
    final text = passed
        ? 'Block passed with $pct percent. Next block unlocked.'
        : 'Block not passed: $pct percent. Tap Next to try again.';
    return Semantics(
      liveRegion: true,
      container: true,
      label: text,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        // "Block complete" result card: headline and the session's own
        // accuracy as a large number. The Next pill sits at the bottom edge.
        child: EditorialCard(
          fill: fill,
          borderColor: palette.outline,
          borderWidth: palette.outlineStrongWidth,
          radius: AppSpacing.borderRadiusTile,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(passed ? Icons.emoji_events : Icons.refresh,
                      color: fg),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      passed ? 'Block complete' : 'Block not passed',
                      style: AppTypography.cardTitle.copyWith(
                          color: fg, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
              Text('$pct%',
                  style: AppTypography.heroReadout.copyWith(color: fg)),
              Text(
                passed ? 'Next block unlocked.' : 'Try the block test again.',
                style: AppTypography.body.copyWith(color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompleteLine extends StatelessWidget {
  const _CompleteLine({required this.state});
  final LearningSessionState state;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final text = state.recordedPulses.isNotEmpty
        ? 'Recording saved: ${state.recordedPulses.length} presses.'
        : 'Session complete. ${state.correctAnswers} of ${state.attempts} correct.';
    return Semantics(
      liveRegion: true,
      container: true,
      label: text,
      excludeSemantics: true,
      child: Row(
        children: [
          Icon(Icons.check_circle, color: palette.ink),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(text,
                style: AppTypography.cardTitle.copyWith(color: palette.ink)),
          ),
        ],
      ),
    );
  }
}

class _BottomHalf extends ConsumerWidget {
  const _BottomHalf({required this.state, required this.haptic});
  final LearningSessionState state;
  final VoidCallback haptic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(learningSessionProvider.notifier);
    final s = state;
    final palette = AppColorPalette.of(context);

    final typing = s.phase == SessionPhase.practice ||
        s.phase == SessionPhase.blockTest ||
        s.phase == SessionPhase.repetition ||
        s.phase == SessionPhase.quickstart ||
        s.phase == SessionPhase.sentences ||
        s.phase == SessionPhase.deckDrill;

    if (s.phase == SessionPhase.touchRecording) {
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          haptic();
          n.touchDown();
        },
        onPointerUp: (_) => n.touchUp(),
        onPointerCancel: (_) => n.touchUp(),
        child: Semantics(
          container: true,
          button: true,
          label: 'Recording pad. Press and hold to record your rhythm.',
          child: _Panel(
            palette: palette,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.fiber_manual_record, color: palette.textPrimary),
                Text('PRESS AND HOLD TO RECORD',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: AppSpacing.sm),
                AccessibleControl(
                  label: 'Stop recording',
                  icon: Icons.stop,
                  stateText: 'Stop',
                  edgeAction: true,
                  onPressedHaptic: haptic,
                  onPressed: n.stopTouchRecording,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (typing) {
      return Column(
        children: [
          if (s.feedback != AnswerFeedback.none)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: _NextButton(haptic: haptic, state: s),
            ),
          Expanded(
            child: ThreeZoneMorseKeypad(
              onDot: n.enterDot,
              onDash: n.enterDash,
              onSubmit: () => unawaited(n.submit()),
              onWordSpace: n.space,
              onClearInput: n.clearCurrentLetter,
              onTactileConfirm: haptic,
              currentInput: s.currentSymbols,
              enabled: s.acceptsInput,
            ),
          ),
        ],
      );
    }

    if (s.phase == SessionPhase.complete) {
      return _Panel(
        palette: palette,
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            if (s.recordedPulses.isNotEmpty)
              AccessibleControl(
                label: 'Replay my rhythm',
                icon: Icons.vibration,
                stateText: 'Feel',
                edgeAction: true,
                onPressedHaptic: haptic,
                onPressed: () => unawaited(n.replayTouchRecording()),
              ),
            AccessibleControl(
              label: 'Done',
              icon: Icons.done,
              stateText: 'Close',
              edgeAction: true,
              onPressedHaptic: haptic,
              onPressed: () => unawaited(n.end()),
            ),
          ],
        ),
      );
    }

    // Introduce and Playback: tap Next to advance.
    return _Panel(
      palette: palette,
      child: _NextButton(haptic: haptic, state: s),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.palette, required this.child});
  final AppColorPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          border: Border(top: BorderSide(color: palette.borderStrong, width: 2)),
        ),
        child: SingleChildScrollView(child: Center(child: child)),
      );
}

class _NextButton extends ConsumerWidget {
  const _NextButton({required this.haptic, required this.state});
  final VoidCallback haptic;
  final LearningSessionState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(learningSessionProvider.notifier);
    final retry = state.phase == SessionPhase.blockTest &&
        state.blockTestPassed == false;
    final p = AppColorPalette.of(context);
    final blockDone = state.phase == SessionPhase.blockTest &&
        state.blockTestPassed != null;
    return AccessibleControl(
      label: retry ? 'Try block test again' : 'Next',
      // The mint pill of the "Block complete" card reads "Next block" or
      // "Practice again"; the spoken label stays as it was.
      visibleLabel: blockDone ? (retry ? 'Practice again' : 'Next block') : null,
      icon: Icons.arrow_forward,
      fill: blockDone ? p.pastelMint : null,
      fullWidth: true,
      stateText: 'Continue',
      edgeAction: true,
      onPressedHaptic: haptic,
      onPressed: () => unawaited(n.next()),
    );
  }
}
