import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/morse_cheat_sheet.dart';
import '../providers/ai_reader_provider.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/morse_glyphs.dart';

/// Morse cheat sheet (requirements 10.38 to 10.47): every character the
/// Morse_Codec supports as a flat tile with its pattern. Tapping a tile pulses
/// that character through the AI_Reader_Provider pulse path (the same
/// effective unit and gaps as the drills), after the standard tactile
/// confirmation. It makes no AI call, no Firestore write and records no drill
/// attempt, and it does not replay the Activity-Start haptics.
class MorseCheatSheetScreen extends ConsumerStatefulWidget {
  const MorseCheatSheetScreen({super.key});

  @override
  ConsumerState<MorseCheatSheetScreen> createState() =>
      _MorseCheatSheetScreenState();
}

class _MorseCheatSheetScreenState extends ConsumerState<MorseCheatSheetScreen> {
  final _search = TextEditingController();
  late final AiReaderNotifier _reader;
  List<CheatSheetEntry> _shown = MorseCheatSheet.entries();
  String? _activeChar;

  /// Latest `playing` flag, kept in a field because `ref` is unsafe in dispose.
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _reader = ref.read(aiReaderProvider.notifier);
  }

  @override
  void dispose() {
    _search.dispose();
    // Leaving the screen stops any playback it started.
    if (_activeChar != null && _playing) {
      final reader = _reader;
      scheduleMicrotask(() => unawaited(reader.stopPlayback()));
    }
    super.dispose();
  }

  void _onQuery(String q) =>
      setState(() => _shown = MorseCheatSheet.filter(q));

  void _onTile(CheatSheetEntry e) {
    ref.read(tactileFeedbackProvider).tactileConfirm();
    // While playing, the pulse path stops playback instead of starting it.
    final playing = ref.read(aiReaderProvider).playing;
    setState(() => _activeChar = playing ? null : e.char);
    unawaited(_reader.onSpellTap(e.char));
  }

  static String _sectionTitle(CheatSheetSection s) => switch (s) {
        CheatSheetSection.letters => 'Letters',
        CheatSheetSection.numbers => 'Numbers',
        CheatSheetSection.symbols => 'Symbols',
      };

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final playing = ref.watch(aiReaderProvider.select((s) => s.playing));
    _playing = playing;
    final width = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    // 3 columns below 600dp and 6 from 600dp. At a large font scale the
    // narrow layout drops to 2 columns so the tiles can grow in height.
    final columns = width >= 600 ? 6 : (scale >= 1.5 ? 2 : 3);

    final items = <Widget>[];
    for (final section in CheatSheetSection.values) {
      final entries = [for (final e in _shown) if (e.section == section) e];
      if (entries.isEmpty) continue;
      items.add(Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md, bottom: AppSpacing.xs),
        child: Semantics(
          header: true,
          child: Text(
            _sectionTitle(section),
            style: AppTypography.cardTitle.copyWith(color: p.ink),
          ),
        ),
      ));
      for (var i = 0; i < entries.length; i += columns) {
        final row = entries.skip(i).take(columns).toList();
        items.add(Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.keyGap),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) const SizedBox(width: AppSpacing.keyGap),
                  Expanded(
                    child: c < row.length
                        ? _Tile(
                            entry: row[c],
                            active: playing && _activeChar == row[c].char,
                            onTap: () => _onTile(row[c]),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ));
      }
    }

    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        leadingWidth: AppSpacing.touchMin + AppSpacing.xs,
        leading: Padding(
          padding: const EdgeInsets.only(left: AppSpacing.xs),
          child: IconButton(
            tooltip: 'Back',
            constraints: const BoxConstraints(
              minWidth: AppSpacing.touchMin,
              minHeight: AppSpacing.touchMin,
            ),
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ),
        title: const Text('Cheat sheet'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0),
              child: TextField(
                controller: _search,
                onChanged: _onQuery,
                decoration: const InputDecoration(
                  labelText: 'Search characters',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            Expanded(
              child: _shown.isEmpty
                  ? Center(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          'No match',
                          style:
                              AppTypography.cardTitle.copyWith(color: p.ink),
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      children: items,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.entry,
    required this.active,
    required this.onTap,
  });

  final CheatSheetEntry entry;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final fill = switch (entry.section) {
      CheatSheetSection.letters => p.pastelPeriwinkle,
      CheatSheetSection.numbers => p.pastelSky,
      CheatSheetSection.symbols => p.pastelAmber,
    };
    final fg = p.onFill(fill);
    final isSymbol = entry.section == CheatSheetSection.symbols;
    return Semantics(
      container: true,
      button: true,
      label: MorseCheatSheet.semanticsLabel(entry),
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: fill,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppSpacing.borderRadiusTile,
          side: BorderSide(
            color: p.outline,
            // A heavier ring marks the tile that is playing (not color alone).
            width: active ? 2.5 : p.outlineWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.edgeActionHeight,
              minWidth: AppSpacing.touchMin,
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.xs),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        entry.char,
                        style: AppTypography.heroReadout
                            .copyWith(color: fg, fontSize: 28),
                      ),
                      if (active) ...[
                        const Spacer(),
                        Icon(Icons.vibration, color: fg, size: 20),
                      ],
                    ],
                  ),
                  if (isSymbol)
                    Text(
                      entry.name,
                      style: AppTypography.pill.copyWith(color: fg),
                    ),
                  const SizedBox(height: AppSpacing.xxs),
                  MorseGlyphTiles(
                    pattern: entry.pattern,
                    fill: p.surface,
                    size: 22,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  ExcludeSemantics(
                    child: Text(
                      entry.pattern,
                      style: AppTypography.morse
                          .copyWith(color: fg, fontSize: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
