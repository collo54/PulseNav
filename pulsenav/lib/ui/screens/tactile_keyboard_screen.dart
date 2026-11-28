import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/ai_orchestrator.dart';
import '../../core/keyboard_mode.dart';
import '../../core/keyboard_pager.dart';
import '../../core/keyboard_volume_action.dart';
import '../../core/morse_cheat_sheet.dart';
import '../../core/morse_codec.dart';
import '../../datamodels/keyboard_state.dart';
import '../../datamodels/route_event.dart';
import '../../providers/keyboard_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../providers/remote_config_provider.dart';
import '../../services/native_bridge_provider.dart';
import '../../services/native_bridge_service.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../chip_style.dart';
import '../haptics/tactile_control.dart';
import '../widgets/status_chip.dart';
import '../widgets/tactile_keyboard_surface.dart';
import 'show_screen.dart';

/// Visible texts of the Tactile_Keyboard_Screen (requirements 3 and 10.6).
abstract final class TactileKeyboardTexts {
  static const String emptyBuffer = 'No characters yet';
  static const String emptyQuadrant = 'Empty';
  static const String reviewInstruction =
      'Double tap to confirm. Swipe left to edit.';
  static String page(int n) => 'Page $n of ${KeyboardPager.lastPage}';
  static String mode(KeyboardMode m) => switch (m) {
        KeyboardMode.compose => 'Compose',
        KeyboardMode.formatting => 'Formatting',
        KeyboardMode.review => 'Review',
      };
}

const List<String> _positionNames = [
  'top left',
  'top right',
  'bottom left',
  'bottom right',
];

/// Semantics label of a quadrant (requirement 13 criteria 2 and 3).
@visibleForTesting
String quadrantSemanticsLabel(String char, int quadrant) {
  final position = _positionNames[quadrant];
  if (char.isEmpty) return 'Empty, $position';
  final words = MorseCheatSheet.patternInWords(MorseCodec.table[char] ?? '');
  return '$char, $words, $position';
}

/// Tactile keyboard: four large quadrants under a status header
/// (tactile-keyboard requirements 1.5 to 1.7, 3, 13 and 14).
class TactileKeyboardScreen extends ConsumerStatefulWidget {
  const TactileKeyboardScreen({super.key});

  @override
  ConsumerState<TactileKeyboardScreen> createState() =>
      _TactileKeyboardScreenState();
}

class _TactileKeyboardScreenState extends ConsumerState<TactileKeyboardScreen>
    with WidgetsBindingObserver {
  static const double _headerMaxFraction = 0.35;
  static const double _edgeStripDp = 40;

  late final KeyboardNotifier _notifier;
  late final NativeBridgeService _bridge;
  final GlobalKey _surfaceKey = GlobalKey();
  final ScrollController _tilesController = ScrollController();
  List<Rect>? _lastRects;
  bool _showPushed = false;
  DateTime _playUntil = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _notifier = ref.read(keyboardProvider.notifier);
    _bridge = ref.read(nativeBridgeServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    // Provider state may not change while the tree builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifier.open();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _notifier.onAppPaused();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tilesController.dispose();
    _notifier.close();
    unawaited(_clearExclusion());
    super.dispose();
  }

  // ------------------------------------------------- gesture exclusion

  Future<void> _clearExclusion() async {
    try {
      await _bridge.setGestureExclusionRects(const <Rect>[]);
    } catch (_) {}
  }

  /// Two 40 dp edge strips beside the quadrants, in physical pixels
  /// (requirements 7.7, 7.8). Failures are ignored.
  void _updateExclusion() {
    if (!mounted) return;
    final box = _surfaceKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final origin = box.localToGlobal(Offset.zero);
    final size = box.size;
    final strip = (_edgeStripDp * dpr).clamp(0.0, size.width * dpr / 2);
    final rects = <Rect>[
      Rect.fromLTWH(origin.dx * dpr, origin.dy * dpr, strip, size.height * dpr),
      Rect.fromLTWH(
        (origin.dx + size.width) * dpr - strip,
        origin.dy * dpr,
        strip,
        size.height * dpr,
      ),
    ];
    if (listEquals(rects, _lastRects)) return;
    _lastRects = rects;
    try {
      unawaited(
        Future<void>.sync(() => _bridge.setGestureExclusionRects(rects))
            .catchError((Object _) {}),
      );
    } catch (_) {}
  }

  // ------------------------------------------------------- playback guess

  /// The notifier exposes no playback state, so the screen estimates when
  /// the last Morse it started ends (Effective_Morse_Timing).
  void _markPlayback(String text) {
    try {
      final rc = ref.read(remoteConfigProvider);
      final prefs = ref.read(preferencesProvider);
      final unit = RemoteConfigResolver.effectiveMorseUnitMs(
        rc,
        ref.read(hasStoredPreferencesProvider) ? prefs : null,
      );
      final letterGap = RemoteConfigResolver.effectiveInterLetterGap(rc, prefs);
      var ms = 0.0;
      final words = MorseCodec.normalizeToWords(text);
      for (var w = 0; w < words.length; w++) {
        if (w > 0) ms += prefs.wordGapMultiplier * unit;
        final word = words[w];
        for (var i = 0; i < word.length; i++) {
          if (i > 0) ms += letterGap * unit;
          final code = MorseCodec.table[word[i]]!;
          for (var s = 0; s < code.length; s++) {
            if (s > 0) ms += unit;
            ms += code[s] == '.' ? unit : 3 * unit;
          }
        }
      }
      _playUntil = DateTime.now().add(Duration(milliseconds: ms.round()));
    } catch (_) {
      _playUntil = DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  bool _isPlaybackRunning() => DateTime.now().isBefore(_playUntil);

  void _stopPlayback() {
    _playUntil = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      unawaited(
        Future<void>.sync(() => _bridge.stopHaptics()).catchError((Object _) {}),
      );
    } catch (_) {}
  }

  String _charAt(int page, int quadrant) {
    final p = KeyboardPager.pageAt(page);
    return p == null ? '' : p.quadrants[quadrant];
  }

  void _onExplore(int q) {
    final s = ref.read(keyboardProvider);
    if (s.mode == KeyboardMode.compose) _markPlayback(_charAt(s.page, q));
    _notifier.onExploreTap(q);
  }

  void _onReplay() {
    final text = ref.read(keyboardProvider).formattedMessage;
    if (text != null) _markPlayback(text);
    _notifier.onReviewReplayTap();
  }

  // ---------------------------------------------------------------- build

  void _openShowScreen() {
    if (_showPushed) return;
    final s = ref.read(keyboardProvider);
    final message = s.formattedMessage ?? s.buffer.text;
    if (message.isEmpty) return;
    _showPushed = true;
    Navigator.of(context)
        .push<void>(
          MaterialPageRoute<void>(builder: (_) => ShowScreen(message: message)),
        )
        .whenComplete(() => _showPushed = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = AppColorPalette.of(context);
    final state = ref.watch(keyboardProvider);
    final announcement = ref.watch(keyboardAnnouncementProvider);

    ref.listen<bool>(
      keyboardProvider.select((s) => s.showScreenOpen),
      (prev, next) {
        if (next) _openShowScreen();
      },
    );
    ref.listen<KeyboardMode>(
      keyboardProvider.select((s) => s.mode),
      (prev, next) {
        final s = ref.read(keyboardProvider);
        if (prev == KeyboardMode.formatting &&
            next == KeyboardMode.review &&
            s.lastRoute != RouteKind.deterministicFallback &&
            s.formattedMessage != null) {
          _markPlayback(s.formattedMessage!);
        }
      },
    );
    ref.listen<int>(
      keyboardProvider.select((s) => s.buffer.length),
      (_, _) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_tilesController.hasClients) {
            _tilesController
                .jumpTo(_tilesController.position.maxScrollExtent);
          }
        });
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) => _updateExclusion());

    final screenHeight = MediaQuery.sizeOf(context).height;

    return Scaffold(
      backgroundColor: p.canvas,
      body: Stack(
        children: [
          Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: screenHeight * _headerMaxFraction,
                ),
                child: _Header(
                  state: state,
                  palette: p,
                  tilesController: _tilesController,
                  onBack: () => Navigator.of(context).maybePop(),
                  modeActions: _modeActions(),
                ),
              ),
              Expanded(
                child: TactileKeyboardSurface(
                  key: _surfaceKey,
                  mode: state.mode,
                  onExploreTap: _onExplore,
                  onCommitTap: _notifier.onCommitTap,
                  onDeleteSwipe: _notifier.onDeleteSwipe,
                  onClearTwoFingerTap: _notifier.onClearTwoFingerTap,
                  onLongPress: _notifier.onLongPressAccepted,
                  onReviewConfirm: _notifier.onReviewConfirm,
                  onReviewDiscard: _notifier.onReviewDiscard,
                  onReviewReplay: _onReplay,
                  isPlaybackRunning: _isPlaybackRunning,
                  onStopPlayback: _stopPlayback,
                  onPressedQuadrantChanged: _notifier.setPressedQuadrant,
                  child: _QuadrantGrid(
                    state: state,
                    palette: p,
                    onCommit: _notifier.onCommitTap,
                    onExplore: _onExplore,
                    onConfirm: _notifier.onReviewConfirm,
                    onReplay: _onReplay,
                  ),
                ),
              ),
            ],
          ),
          if (announcement != null)
            Positioned(
              left: 0,
              top: 0,
              child: Semantics(
                key: ValueKey<int>(announcement.id),
                liveRegion: true,
                label: announcement.text,
                child: const SizedBox(width: 1, height: 1),
              ),
            ),
        ],
      ),
    );
  }

  Map<CustomSemanticsAction, VoidCallback> _modeActions() => {
        const CustomSemanticsAction(label: 'Format and send'):
            _notifier.onLongPressAccepted,
        const CustomSemanticsAction(label: 'Delete last character'):
            _notifier.onDeleteSwipe,
        const CustomSemanticsAction(label: 'Clear message'):
            _notifier.onClearTwoFingerTap,
        const CustomSemanticsAction(label: 'Next page'): () =>
            _notifier.onVolumeKeyAccepted(KeyboardVolumeActionKind.pageNext),
        const CustomSemanticsAction(label: 'Previous page'): () => _notifier
            .onVolumeKeyAccepted(KeyboardVolumeActionKind.pagePrevious),
      };
}

// ------------------------------------------------------------------ header

class _Header extends StatelessWidget {
  const _Header({
    required this.state,
    required this.palette,
    required this.tilesController,
    required this.onBack,
    required this.modeActions,
  });

  final KeyboardState state;
  final AppColorPalette palette;
  final ScrollController tilesController;
  final VoidCallback onBack;
  final Map<CustomSemanticsAction, VoidCallback> modeActions;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final textStyle = AppTypography.body.copyWith(color: p.ink);
    final buffer = state.buffer;
    final review = state.mode == KeyboardMode.review;

    final modeIcon = switch (state.mode) {
      KeyboardMode.compose => Icons.edit,
      KeyboardMode.formatting => Icons.hourglass_top,
      KeyboardMode.review => Icons.check_circle,
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.canvas,
        border: Border(
          bottom: BorderSide(color: p.outline, width: p.outlineWidth),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.xxs,
                AppSpacing.xs,
                AppSpacing.xxs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  TactileControl(
                    label: 'Back',
                    icon: Icons.arrow_back,
                    stateText: '',
                    onPressed: onBack,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Wrap(
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          TactileKeyboardTexts.page(state.page),
                          style: AppTypography.tabular(
                            AppTypography.cardTitle.copyWith(color: p.ink),
                          ),
                        ),
                        Semantics(
                          container: true,
                          label: TactileKeyboardTexts.mode(state.mode),
                          customSemanticsActions: modeActions,
                          excludeSemantics: true,
                          // Scales down at large font sizes instead of
                          // overflowing the narrow space beside Back.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(modeIcon, size: 20, color: p.ink),
                                const SizedBox(width: AppSpacing.xxs),
                                Text(
                                  TactileKeyboardTexts.mode(state.mode),
                                  style: AppTypography.cardTitle
                                      .copyWith(color: p.ink),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                children: [
                  if (review && state.formattedMessage != null) ...[
                    Text(
                      state.formattedMessage!,
                      style: AppTypography.cardTitle.copyWith(color: p.ink),
                    ),
                    Text(
                      TactileKeyboardTexts.reviewInstruction,
                      style: textStyle,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                  ],
                  if (buffer.isEmpty)
                    Text(TactileKeyboardTexts.emptyBuffer, style: textStyle)
                  else ...[
                    Semantics(
                      container: true,
                      label: 'Message, ${buffer.length} of 100 characters, '
                          '${buffer.text}',
                      excludeSemantics: true,
                      child: Text(
                        '${buffer.text}\n${buffer.length} of 100',
                        style: AppTypography.tabular(textStyle),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    ExcludeSemantics(
                      child: SizedBox(
                        height: 56,
                        child: ListView.separated(
                          controller: tilesController,
                          scrollDirection: Axis.horizontal,
                          itemCount: buffer.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: AppSpacing.xxs),
                          itemBuilder: (_, i) =>
                              _MorseTile(char: buffer.text[i], palette: p),
                        ),
                      ),
                    ),
                  ],
                  if (state.lastRoute != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _routeChip(state.lastRoute!),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _routeChip(RouteKind route) => switch (route) {
        RouteKind.onDevice => const StatusChip(
            icon: Icons.smartphone,
            text: 'On-device',
            semanticsLabel: 'Formatted on this device',
            fill: ChipFill.mint,
          ),
        RouteKind.inCloud || RouteKind.deepVerifyCloud => const StatusChip(
            icon: Icons.cloud,
            text: 'Cloud',
            semanticsLabel: 'Formatted in the cloud',
            fill: ChipFill.periwinkle,
          ),
        RouteKind.deterministicFallback => const StatusChip(
            icon: Icons.notes,
            text: 'Raw',
            semanticsLabel: 'Raw message, not formatted',
            fill: ChipFill.amber,
          ),
      };
}

String _glyphs(String char) => (MorseCodec.table[char] ?? '')
    .split('')
    .map((c) => c == '.' ? '•' : '—')
    .join(' ');

Color _tileFill(AppColorPalette p, Color pastel) =>
    p.isHighContrast ? p.surface : pastel;

class _MorseTile extends StatelessWidget {
  const _MorseTile({required this.char, required this.palette});

  final String char;
  final AppColorPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final fill = _tileFill(p, p.pastelMint);
    final fg = p.onFill(fill);
    return Container(
      constraints: const BoxConstraints(minWidth: 40),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: AppSpacing.borderRadiusSegment,
        border: Border.all(color: p.outline, width: p.outlineWidth),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            char,
            textScaler: TextScaler.noScaling,
            style: AppTypography.cardTitle.copyWith(color: fg, height: 1.1),
          ),
          Text(
            _glyphs(char),
            textScaler: TextScaler.noScaling,
            style: AppTypography.morse.copyWith(
              color: fg,
              fontSize: 11,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- quadrants

class _QuadrantGrid extends StatelessWidget {
  const _QuadrantGrid({
    required this.state,
    required this.palette,
    required this.onCommit,
    required this.onExplore,
    required this.onConfirm,
    required this.onReplay,
  });

  final KeyboardState state;
  final AppColorPalette palette;
  final ValueChanged<int> onCommit;
  final ValueChanged<int> onExplore;
  final VoidCallback onConfirm;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) {
    final page = KeyboardPager.pageAt(state.page);
    final chars = page?.quadrants ?? const ['', '', '', ''];
    Widget cell(int i) => Expanded(
          child: _Quadrant(
            index: i,
            char: chars[i],
            pressed: state.pressedQuadrant == i,
            palette: palette,
            // In Review the activate action confirms, like a double tap.
            onActivate: state.mode == KeyboardMode.review
                ? onConfirm
                : () => onCommit(i),
            onExplore: state.mode == KeyboardMode.review
                ? onReplay
                : () => onExplore(i),
          ),
        );
    return Column(
      children: [
        Expanded(child: Row(children: [cell(0), cell(1)])),
        Expanded(child: Row(children: [cell(2), cell(3)])),
      ],
    );
  }
}

class _Quadrant extends StatelessWidget {
  const _Quadrant({
    required this.index,
    required this.char,
    required this.pressed,
    required this.palette,
    required this.onActivate,
    required this.onExplore,
  });

  final int index;
  final String char;
  final bool pressed;
  final AppColorPalette palette;
  final VoidCallback onActivate;
  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final empty = char.isEmpty;
    final pastel = [
      p.pastelPeriwinkle,
      p.pastelSky,
      p.pastelMint,
      p.pastelAmber,
    ][index];
    final fill = empty ? p.surface : _tileFill(p, pastel);
    final fg = empty ? p.inkSecondary : p.onFill(fill);
    final width = pressed ? p.outlineStrongWidth : p.outlineWidth;

    final visual = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: p.outline, width: width),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: empty
                ? Text(
                    TactileKeyboardTexts.emptyQuadrant,
                    style: AppTypography.cardTitle.copyWith(color: fg),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        char,
                        style: TextStyle(
                          fontFamily: AppTypography.fontFamily,
                          fontSize: 64,
                          fontWeight: FontWeight.w800,
                          height: 1.1,
                          color: fg,
                        ),
                      ),
                      Text(
                        _glyphs(char),
                        maxLines: 1,
                        style: AppTypography.morse.copyWith(
                          fontSize: 24,
                          color: fg,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: !empty,
      label: quadrantSemanticsLabel(char, index),
      onTap: empty ? null : onActivate,
      customSemanticsActions: empty
          ? null
          : {const CustomSemanticsAction(label: 'Explore'): onExplore},
      child: visual,
    );
  }
}
