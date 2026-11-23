import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/weekly_summary_calculator.dart';
import '../datamodels/practice_deck.dart';
import '../providers/caregiver_decks_provider.dart';
import '../services/firestore_service.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import '../ui/haptics/tactile_control.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/plural.dart';
import '../ui/widgets/account_linking_entry.dart';
import '../ui/widgets/editorial_card.dart';
import '../ui/widgets/screen_title.dart';
import '../ui/widgets/stats_row.dart';
import '../ui/widgets/week_track_row.dart';

/// Practice Decks and Caregiver Sync: deck list, custom deck editor,
/// publish with share code, import by code, weekly summary and account
/// linking (one of the two screens allowed to show linking controls).
class CaregiverDecksScreen extends ConsumerStatefulWidget {
  const CaregiverDecksScreen({super.key});

  @override
  ConsumerState<CaregiverDecksScreen> createState() =>
      _CaregiverDecksScreenState();
}

class _CaregiverDecksScreenState extends ConsumerState<CaregiverDecksScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _prompts = TextEditingController();
  final _code = TextEditingController();
  PracticeDeck? _editing;
  Timer? _copiedTimer;
  bool _codeCopied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref
          .read(tactileFeedbackProvider)
          .navigatedTo(PrimaryDestination.practiceDecksCaregiverSync));
      unawaited(ref
          .read(caregiverDecksControllerProvider.notifier)
          .refreshWeeklySummary());
    });
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    _title.dispose();
    _description.dispose();
    _prompts.dispose();
    _code.dispose();
    super.dispose();
  }

  CaregiverDecksController get _controller =>
      ref.read(caregiverDecksControllerProvider.notifier);

  void _edit(PracticeDeck deck) {
    setState(() {
      _editing = deck;
      _title.text = deck.title;
      _description.text = deck.description;
      _prompts.text = deck.prompts.join('\n');
    });
  }

  void _clearEditor() {
    setState(() {
      _editing = null;
      _title.clear();
      _description.clear();
      _prompts.clear();
    });
  }

  Future<void> _save() async {
    final saved = await _controller.saveDeck(
      existing: _editing,
      title: _title.text,
      description: _description.text,
      promptText: _prompts.text,
    );
    if (saved != null && mounted) _clearEditor();
  }

  Future<void> _publish() async {
    final code = await _controller.publishDeck(
      existing: _editing,
      title: _title.text,
      description: _description.text,
      promptText: _prompts.text,
    );
    if (code != null && mounted) _clearEditor();
  }

  Future<void> _import() async {
    final ok = await _controller.importByCode(_code.text);
    if (ok && mounted) _code.clear();
  }

  /// Writes the share code to the clipboard and announces "Code copied"
  /// through a live region (requirement 10.29). The tactile confirmation is
  /// played by the pill that triggers this.
  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    setState(() => _codeCopied = true);
    _copiedTimer?.cancel();
    _copiedTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _codeCopied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final state = ref.watch(caregiverDecksControllerProvider);
    final decks = ref.watch(practiceDecksProvider);
    final theme = Theme.of(context);

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(
              top: AppSpacing.lg, bottom: AppSpacing.xs),
          child: Semantics(
            header: true,
            child: Text(
              text,
              style: theme.textTheme.titleMedium?.copyWith(color: palette.ink),
            ),
          ),
        );

    final gap = const SizedBox(height: AppSpacing.sm);

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: const ScreenTitle(PrimaryDestination.practiceDecksCaregiverSync),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (state.message != null) ...[
              _Banner(message: state.message!, isError: state.isError),
              gap,
            ],
            StatsRow(summary: state.summary),
            gap,
            WeekTrackRow(
              practiced: state.weekPracticed ?? List<bool>.filled(7, false),
            ),
            heading('Your decks'),
            decks.when(
              loading: () => const Text('Loading decks'),
              error: (_, _) => const Text('Decks are unavailable.'),
              data: (list) {
                final shown = dedupeDecks(list);
                return shown.isEmpty
                    ? const Text('No decks yet.')
                    : Column(
                        children: [
                          for (var i = 0; i < shown.length; i++)
                            _DeckRow(
                              deck: shown[i],
                              followsCaregiver: i > 0 &&
                                  shown[i - 1].sourceType ==
                                      DeckSourceType.caregiverCurated,
                              onEdit: () => _edit(shown[i]),
                            ),
                        ],
                      );
              },
            ),
            heading(_editing == null ? 'New custom deck' : 'Edit deck'),
            TextField(
              controller: _title,
              maxLength: PracticeDeck.titleMaxLength,
              decoration: const InputDecoration(labelText: 'Deck title'),
            ),
            const SizedBox(height: AppSpacing.xs),
            TextField(
              controller: _description,
              maxLength: PracticeDeck.descriptionMaxLength,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const SizedBox(height: AppSpacing.xs),
            TextField(
              controller: _prompts,
              minLines: 4,
              maxLines: 10,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Prompts, one per line (1 to 20)',
                helperText: 'Each prompt: 1 to 3 words of A to Z and 0 to 9.',
                errorText: state.invalidPromptIndex == null
                    ? null
                    : 'Prompt ${state.invalidPromptIndex! + 1} is invalid',
              ),
            ),
            gap,
            TactileControl(
              label: 'Save deck',
              icon: Icons.save,
              fullWidth: true,
              onPressed: state.busy ? null : _save,
            ),
            gap,
            TactileControl(
              label: 'Publish and get share code',
              visibleLabel: 'Publish',
              icon: Icons.share,
              fullWidth: true,
              fill: palette.pastelMint,
              onPressed: state.busy ? null : _publish,
            ),
            if (_editing != null) ...[
              gap,
              TactileControl(
                label: 'Cancel editing',
                icon: Icons.close,
                fullWidth: true,
                onPressed: _clearEditor,
              ),
            ],
            if (state.lastShareCode != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: _ShareTicket(
                  code: state.lastShareCode!,
                  copied: _codeCopied,
                  onCopy: () => unawaited(_copyCode(state.lastShareCode!)),
                ),
              ),
            heading('Import a deck'),
            TextField(
              controller: _code,
              maxLength: 6,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Share code'),
            ),
            const SizedBox(height: AppSpacing.xs),
            TactileControl(
              label: 'Import by code',
              icon: Icons.download,
              fullWidth: true,
              onPressed: state.busy ? null : _import,
            ),
            heading('Weekly summary'),
            _SummaryView(summary: state.summary),
            heading('Account'),
            const AccountLinkingEntry(),
            const SizedBox(height: AppSpacing.lg),
          ],
        ),
      ),
    );
  }
}

/// Import and save status as a cream callout with an icon (requirement 10.30).
class _Banner extends StatelessWidget {
  const _Banner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final fg = p.onFill(p.calloutCream);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: p.calloutCream,
          borderRadius: AppSpacing.borderRadiusMd,
          border: Border.all(
            color: isError
                ? p.danger
                : (p.isHighContrast ? p.outline : p.pastelAmber),
            width: p.outlineStrongWidth,
          ),
        ),
        child: Row(
          children: [
            Icon(
              isError ? Icons.error_outline : Icons.check_circle_outline,
              color: isError && !p.isHighContrast ? p.danger : fg,
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                '${isError ? 'Error: ' : ''}$message',
                style: AppTypography.body.copyWith(color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The share code ticket (requirement 10.28): the code in large tabular
/// letters in a cream inner card, inside a 1.5 px ink ring (radius 16, 4dp
/// gap), with a "Copy code" pill.
class _ShareTicket extends ConsumerWidget {
  const _ShareTicket({
    required this.code,
    required this.copied,
    required this.onCopy,
  });

  final String code;
  final bool copied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppColorPalette.of(context);
    final fg = p.onFill(p.calloutCream);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: AppSpacing.borderRadiusTile,
        border: Border.all(color: p.outline, width: p.outlineStrongWidth),
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: p.calloutCream,
          borderRadius: BorderRadius.circular(AppSpacing.radiusTile - 4),
        ),
        child: Column(
          children: [
            Semantics(
              label: 'Share code ${code.split('').join(' ')}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Text(
                    'Share code',
                    style: AppTypography.pill.copyWith(color: fg),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      code,
                      style: AppTypography.bigNumber.copyWith(
                        color: fg,
                        fontSize: 40,
                        letterSpacing: 6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TactileControl(
              label: 'Copy code',
              icon: Icons.copy,
              fullWidth: true,
              stateText: copied ? 'Copied' : 'Ready',
              selected: copied,
              onPressed: onCopy,
            ),
            if (copied)
              Semantics(
                liveRegion: true,
                container: true,
                label: 'Code copied',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle, color: fg, size: 20),
                      const SizedBox(width: AppSpacing.xxs),
                      Text(
                        'Code copied',
                        style: AppTypography.pill.copyWith(color: fg),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DeckRow extends StatelessWidget {
  const _DeckRow({
    required this.deck,
    required this.onEdit,
    this.followsCaregiver = false,
  });

  final PracticeDeck deck;
  final VoidCallback onEdit;

  /// True when the card above is also a caregiver deck (alternate color).
  final bool followsCaregiver;

  static String sourceLabel(DeckSourceType t) => switch (t) {
        DeckSourceType.builtIn => 'Built in',
        DeckSourceType.caregiverCurated => 'Caregiver',
        DeckSourceType.aiAdaptive => 'Adaptive',
        DeckSourceType.touchRecorded => 'Touch recorded',
      };

  /// Card fill by source (requirement 10.27): caregiver periwinkle (amber when
  /// it follows a caregiver card), Quickstart sky, sentence mint.
  Color fillFor(AppColorPalette p) => switch (deck.sourceType) {
        DeckSourceType.caregiverCurated =>
          followsCaregiver ? p.pastelAmber : p.pastelPeriwinkle,
        DeckSourceType.builtIn =>
          deck.id == SeedBundle.sentenceDeckId ? p.pastelMint : p.pastelSky,
        DeckSourceType.aiAdaptive => p.pastelCyan,
        DeckSourceType.touchRecorded => p.pastelLime,
      };

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final editable = deck.sourceType == DeckSourceType.caregiverCurated;
    final fill = fillFor(p);
    final fg = p.onFill(fill);
    final count = promptCountLabel(deck.prompts.length);
    final name = deck.title.isEmpty ? deck.id : deck.title;
    final summary = '$name. ${sourceLabel(deck.sourceType)}. $count'
        '${deck.shareCode == null ? '' : '. Share code ${deck.shareCode}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: AppSpacing.borderRadiusTile,
          border: Border.all(color: p.outline, width: p.outlineWidth),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Semantics(
                label: summary,
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: AppTypography.cardTitle.copyWith(color: fg)),
                    const SizedBox(height: AppSpacing.xxs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${sourceLabel(deck.sourceType)}'
                          '${deck.shareCode == null ? '' : ' | ${deck.shareCode}'}',
                          style: AppTypography.body.copyWith(color: fg),
                        ),
                        _CountBadge(text: count),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (editable) ...[
              const SizedBox(width: AppSpacing.xs),
              TactileControl(
                label: 'Edit ${deck.title}',
                visibleLabel: 'Edit',
                icon: Icons.edit,
                onPressed: onEdit,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Prompt count as a white pill badge with a 1.2 px ink border.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: ShapeDecoration(
        color: p.surface,
        shape: StadiumBorder(
          side: BorderSide(color: p.outline, width: p.outlineWidth),
        ),
      ),
      child: Text(text, style: AppTypography.pill.copyWith(color: p.ink)),
    );
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView({required this.summary});

  final WeeklySummary? summary;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final s = summary;
    if (s == null) return const Text('Weekly summary is not available yet.');
    final trend = s.levenshteinTrend;
    final trendText = trend == 0
        ? 'no change'
        : trend < 0
            ? 'improving (errors down)'
            : 'worsening (errors up)';
    final lines = <String>[
      'Week ${s.weekId}',
      'Attempts: ${s.attemptCount}',
      'Average response: ${s.avgResponseLatencyMs.round()} ms',
      '2-letter accuracy: ${s.accuracyTwoLetterPct.round()}%',
      '3-letter accuracy: ${s.accuracyThreeLetterPct.round()}%',
      'Error trend: $trendText',
    ];
    return Semantics(
      container: true,
      label: 'Weekly summary. ${lines.join('. ')}',
      excludeSemantics: true,
      child: EditorialCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final l in lines)
              Text(l, style: AppTypography.body.copyWith(color: p.ink)),
          ],
        ),
      ),
    );
  }
}
