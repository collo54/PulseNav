import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/weekly_summary_calculator.dart';
import '../datamodels/practice_deck.dart';
import '../providers/caregiver_decks_provider.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import '../ui/haptics/tactile_control.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/account_linking_entry.dart';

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
            child: Text(text, style: theme.textTheme.titleLarge),
          ),
        );

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(title: const Text('Practice Decks and Caregiver Sync')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            if (state.message != null)
              Semantics(
                liveRegion: true,
                container: true,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: AppSpacing.borderRadiusMd,
                    border: Border.all(
                        color:
                            state.isError ? palette.danger : palette.borderStrong,
                        width: 2),
                  ),
                  child: Row(
                    children: [
                      Icon(
                          state.isError
                              ? Icons.error_outline
                              : Icons.check_circle_outline,
                          color: state.isError
                              ? palette.danger
                              : palette.textPrimary),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(
                          '${state.isError ? 'Error: ' : ''}${state.message}',
                          style: TextStyle(color: palette.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            heading('Your decks'),
            decks.when(
              loading: () => const Text('Loading decks'),
              error: (_, _) => const Text('Decks are unavailable.'),
              data: (list) => list.isEmpty
                  ? const Text('No decks yet.')
                  : Column(
                      children: [
                        for (final d in list)
                          _DeckRow(deck: d, onEdit: () => _edit(d)),
                      ],
                    ),
            ),
            heading(_editing == null ? 'New custom deck' : 'Edit deck'),
            TextField(
              controller: _title,
              maxLength: PracticeDeck.titleMaxLength,
              decoration: const InputDecoration(labelText: 'Deck title'),
            ),
            TextField(
              controller: _description,
              maxLength: PracticeDeck.descriptionMaxLength,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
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
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                TactileControl(
                  label: 'Save deck',
                  icon: Icons.save,
                  onPressed: state.busy ? null : _save,
                ),
                TactileControl(
                  label: 'Publish and get share code',
                  icon: Icons.share,
                  onPressed: state.busy ? null : _publish,
                ),
                if (_editing != null)
                  TactileControl(
                    label: 'Cancel editing',
                    icon: Icons.close,
                    onPressed: _clearEditor,
                  ),
              ],
            ),
            if (state.lastShareCode != null)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Semantics(
                  label: 'Share code ${state.lastShareCode!.split('').join(' ')}',
                  excludeSemantics: true,
                  child: Text(
                    'Share code: ${state.lastShareCode}',
                    style: AppTypography.tabular(theme.textTheme.titleMedium),
                  ),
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

class _DeckRow extends StatelessWidget {
  const _DeckRow({required this.deck, required this.onEdit});

  final PracticeDeck deck;
  final VoidCallback onEdit;

  static String sourceLabel(DeckSourceType t) => switch (t) {
        DeckSourceType.builtIn => 'Built in',
        DeckSourceType.caregiverCurated => 'Caregiver',
        DeckSourceType.aiAdaptive => 'Adaptive',
        DeckSourceType.touchRecorded => 'Touch recorded',
      };

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final editable = deck.sourceType == DeckSourceType.caregiverCurated;
    final summary = '${deck.title.isEmpty ? deck.id : deck.title}. '
        '${sourceLabel(deck.sourceType)}. ${deck.prompts.length} prompts'
        '${deck.shareCode == null ? '' : '. Share code ${deck.shareCode}'}';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Container(
        constraints: const BoxConstraints(minHeight: AppSpacing.touchMin),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: AppSpacing.borderRadiusMd,
          border: Border.all(color: palette.borderSubtle),
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                label: summary,
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(deck.title.isEmpty ? deck.id : deck.title,
                        style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w700)),
                    Text(
                      '${sourceLabel(deck.sourceType)} | ${deck.prompts.length} prompts'
                      '${deck.shareCode == null ? '' : ' | ${deck.shareCode}'}',
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            if (editable)
              TactileControl(
                label: 'Edit ${deck.title}',
                icon: Icons.edit,
                onPressed: onEdit,
              ),
          ],
        ),
      ),
    );
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView({required this.summary});

  final WeeklySummary? summary;

  @override
  Widget build(BuildContext context) {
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final l in lines) Text(l)],
      ),
    );
  }
}
