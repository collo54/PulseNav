import 'dart:async';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import 'package:material_ui/material_ui.dart';

import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';

/// Edge-anchored Morse keypad: Left DOT, Center SUBMIT/SPACE, Right DASH.
///
/// Presentational only. It reads no providers. The owner (the learning
/// session provider) supplies callbacks, plays the 1T dot, 3T dash, 100 ms
/// neutral tick and 1200 ms / amplitude 230 clear buzz, and passes
/// `TactileFeedback.tactileConfirm` as [onTactileConfirm].
///
/// Layout (R8.9): three full-height zones with no gaps and no outer margin,
/// so the zones touch the screen edges. When the parent gives a bounded
/// height the keypad fills it, otherwise it takes 50% of the screen height.
/// The height never drops below [AppSpacing.edgeActionHeight] (72dp).
///
/// Gesture approach: the keypad uses raw pointer events, not
/// `GestureDetector`, because `onDoubleTap` delays every tap and the DOT and
/// DASH zones must respond on touch-down.
///  * DOT and DASH fire [onDot] / [onDash] on pointer down, and
///    [onTactileConfirm] runs first in the same event, well within 50 ms.
///  * The center zone fires [onTactileConfirm] on pointer down, and counts a
///    tap when the pointer lifts without moving beyond [_tapSlop].
///  * A single center tap is not reported at once. Reporting it would make a
///    double tap emit a submit first. Instead a 300 ms timer starts at the
///    tap's lift. If a second center tap begins before the timer expires,
///    the timer is cancelled and [onWordSpace] fires when that second tap
///    lifts. If the timer expires, [onSubmit] fires. So a single tap's submit
///    is delayed by exactly [doubleTapWindow] (300 ms), and a double tap
///    never emits a submit.
///  * A right-to-left swipe (leftward travel of at least [_swipeDistance],
///    mostly horizontal) starting in any zone fires [onClearInput] once. It
///    cancels any pending center tap. The owner clears only the current
///    letter and keeps submitted letters.
///
/// Accessibility: each zone is a labelled button with a text and icon state
/// indicator and a semantic tap action, so TalkBack users can operate it
/// without gestures. The center zone exposes a custom action "Insert word
/// space", and the whole keypad exposes "Clear current letter".
class ThreeZoneMorseKeypad extends StatefulWidget {
  const ThreeZoneMorseKeypad({
    super.key,
    required this.onDot,
    required this.onDash,
    required this.onSubmit,
    required this.onWordSpace,
    required this.onClearInput,
    this.onTactileConfirm,
    this.currentInput = '',
    this.enabled = true,
    this.doubleTapWindow = const Duration(milliseconds: 300),
  });

  /// Left zone pressed. Append a dot and play the 1T vibration.
  final VoidCallback onDot;

  /// Right zone pressed. Append a dash and play the 3T vibration.
  final VoidCallback onDash;

  /// Center single tap, reported after [doubleTapWindow]. Submit the letter.
  final VoidCallback onSubmit;

  /// Center double tap within [doubleTapWindow]. Insert a word space.
  final VoidCallback onWordSpace;

  /// Right-to-left swipe (backspace). Clear the current letter input only.
  final VoidCallback onClearInput;

  /// Immediate tactile confirmation hook, for example
  /// `ref.read(tactileFeedbackProvider).tactileConfirm`.
  final VoidCallback? onTactileConfirm;

  /// The dots and dashes entered so far, drawn as text ('.' and '-').
  final String currentInput;

  /// When false, all zones ignore input and semantics report disabled.
  final bool enabled;

  /// Maximum gap between two center taps for a word space (R8.11: 300 ms).
  final Duration doubleTapWindow;

  @override
  State<ThreeZoneMorseKeypad> createState() => _ThreeZoneMorseKeypadState();
}

enum _Zone { dot, submit, dash }

class _PointerTrack {
  _PointerTrack(this.zone, this.start);
  final _Zone zone;
  final Offset start;
  bool swiped = false;
  bool moved = false;
}

const double _tapSlop = 18;
const double _swipeDistance = 64;

class _ThreeZoneMorseKeypadState extends State<ThreeZoneMorseKeypad> {
  final Map<int, _PointerTrack> _tracks = {};
  Timer? _singleTapTimer;
  bool _awaitingSecondTap = false;
  bool _secondTapInProgress = false;
  _Zone? _pressed;

  @override
  void dispose() {
    _singleTapTimer?.cancel();
    super.dispose();
  }

  _Zone _zoneAt(double dx, double width) {
    final third = width / 3;
    if (dx < third) return _Zone.dot;
    if (dx < third * 2) return _Zone.submit;
    return _Zone.dash;
  }

  void _confirm() => widget.onTactileConfirm?.call();

  void _cancelPendingTap() {
    _singleTapTimer?.cancel();
    _singleTapTimer = null;
    _awaitingSecondTap = false;
    _secondTapInProgress = false;
  }

  void _onDown(PointerDownEvent e, double width) {
    if (!widget.enabled) return;
    final zone = _zoneAt(e.localPosition.dx, width);
    _tracks[e.pointer] = _PointerTrack(zone, e.localPosition);
    setState(() => _pressed = zone);
    _confirm();
    switch (zone) {
      case _Zone.dot:
        widget.onDot();
      case _Zone.dash:
        widget.onDash();
      case _Zone.submit:
        if (_awaitingSecondTap) {
          // Second tap began inside the window: stop the submit timer.
          _singleTapTimer?.cancel();
          _singleTapTimer = null;
          _secondTapInProgress = true;
        }
    }
  }

  void _onMove(PointerMoveEvent e) {
    final t = _tracks[e.pointer];
    if (t == null || t.swiped) return;
    final d = e.localPosition - t.start;
    if (d.distance > _tapSlop) t.moved = true;
    if (d.dx <= -_swipeDistance && d.dx.abs() > d.dy.abs() * 1.5) {
      t.swiped = true;
      _cancelPendingTap();
      widget.onClearInput();
    }
  }

  void _onUp(PointerUpEvent e) {
    final t = _tracks.remove(e.pointer);
    if (_tracks.isEmpty) setState(() => _pressed = null);
    if (t == null || t.swiped || t.moved || t.zone != _Zone.submit) {
      if (t != null && t.zone == _Zone.submit && _secondTapInProgress) {
        _cancelPendingTap();
      }
      return;
    }
    if (_secondTapInProgress) {
      _cancelPendingTap();
      widget.onWordSpace();
      return;
    }
    _awaitingSecondTap = true;
    _singleTapTimer?.cancel();
    _singleTapTimer = Timer(widget.doubleTapWindow, () {
      _singleTapTimer = null;
      _awaitingSecondTap = false;
      if (mounted) widget.onSubmit();
    });
  }

  void _onCancel(PointerCancelEvent e) {
    final t = _tracks.remove(e.pointer);
    if (_tracks.isEmpty && mounted) setState(() => _pressed = null);
    if (t != null && t.zone == _Zone.submit && _secondTapInProgress) {
      _cancelPendingTap();
    }
  }

  // Semantic (non-gesture) activations.
  void _semanticDot() {
    if (!widget.enabled) return;
    _confirm();
    widget.onDot();
  }

  void _semanticDash() {
    if (!widget.enabled) return;
    _confirm();
    widget.onDash();
  }

  void _semanticSubmit() {
    if (!widget.enabled) return;
    _cancelPendingTap();
    _confirm();
    widget.onSubmit();
  }

  void _semanticSpace() {
    if (!widget.enabled) return;
    _cancelPendingTap();
    _confirm();
    widget.onWordSpace();
  }

  void _semanticClear() {
    if (!widget.enabled) return;
    _cancelPendingTap();
    _confirm();
    widget.onClearInput();
  }

  static const CustomSemanticsAction _spaceAction =
      CustomSemanticsAction(label: 'Insert word space');
  static const CustomSemanticsAction _clearAction =
      CustomSemanticsAction(label: 'Clear current letter');

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final screenHeight = MediaQuery.sizeOf(context).height;

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedHeight;
        final height = (bounded ? constraints.maxHeight : screenHeight * 0.5)
            .clamp(AppSpacing.edgeActionHeight, double.infinity);
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        final input = widget.currentInput;
        return Semantics(
          container: true,
          label: 'Morse keypad',
          value: input.isEmpty ? 'No input' : 'Input $input',
          enabled: widget.enabled,
          customSemanticsActions: {_clearAction: _semanticClear},
          child: SizedBox(
            width: width,
            height: height,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => _onDown(e, width),
              onPointerMove: _onMove,
              onPointerUp: _onUp,
              onPointerCancel: _onCancel,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _zoneCell(
                    palette: palette,
                    zone: _Zone.dot,
                    label: 'Dot',
                    hint: 'Adds a dot. Short vibration.',
                    glyph: 'DOT',
                    symbol: '.',
                    icon: Icons.circle,
                    onTap: _semanticDot,
                  ),
                  _zoneCell(
                    palette: palette,
                    zone: _Zone.submit,
                    label: 'Submit letter or space',
                    hint: 'Double tap to submit the letter. Use the actions '
                        'menu to insert a word space.',
                    glyph: 'SUBMIT / SPACE',
                    symbol: input.isEmpty ? 'empty' : input,
                    icon: Icons.keyboard_return,
                    onTap: _semanticSubmit,
                    actions: {_spaceAction: _semanticSpace},
                  ),
                  _zoneCell(
                    palette: palette,
                    zone: _Zone.dash,
                    label: 'Dash',
                    hint: 'Adds a dash. Long vibration.',
                    glyph: 'DASH',
                    symbol: '-',
                    icon: Icons.horizontal_rule,
                    onTap: _semanticDash,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _zoneCell({
    required AppColorPalette palette,
    required _Zone zone,
    required String label,
    required String hint,
    required String glyph,
    required String symbol,
    required IconData icon,
    required VoidCallback onTap,
    Map<CustomSemanticsAction, VoidCallback>? actions,
  }) {
    final pressed = _pressed == zone;
    final isCenter = zone == _Zone.submit;
    // Flat pads: DOT sky, SUBMIT/SPACE surface, DASH amber. Pressing draws a
    // 2dp ink ring as a visual effect only.
    final bg = switch (zone) {
      _Zone.dot => palette.pastelSky,
      _Zone.submit => palette.surface,
      _Zone.dash => palette.pastelAmber,
    };
    final fg = palette.onFill(bg);
    final ringWidth =
        pressed ? 2.0 : (isCenter ? palette.outlineStrongWidth : palette.outlineWidth);

    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        enabled: widget.enabled,
        label: label,
        hint: hint,
        excludeSemantics: true,
        onTap: widget.enabled ? onTap : null,
        customSemanticsActions: actions,
        // The zone (and its hit area) is the full third. The pad inside it is
        // inset by half the key gap, so pads are keyGap apart.
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.keyGap / 2),
          child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: AppSpacing.borderRadiusTile,
            border: Border.all(color: palette.outline, width: ringWidth),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: fg, size: 32),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  glyph,
                  textAlign: TextAlign.center,
                  style: AppTypography.cardTitle.copyWith(color: fg),
                ),
                if (isCenter) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    symbol,
                    style: AppTypography.tabular(
                      TextStyle(color: fg, fontSize: 16),
                    ),
                  ),
                ],
                // Text state indicator so pressed state is not color-only.
                if (pressed) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text('PRESSED', style: TextStyle(color: fg, fontSize: 14)),
                ],
              ],
            ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}
