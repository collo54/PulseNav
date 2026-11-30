import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/keyboard_mode.dart';

/// Gesture layer of the Tactile_Keyboard_Screen (tactile-keyboard
/// requirements 6, 7, 8, 9.14 and 10).
///
/// It wraps the four-quadrant visuals in a raw pointer [Listener] and turns
/// touches into exactly one callback per touch. It holds no business rules:
/// the owner wires the callbacks to the KeyboardNotifier, and the reducer
/// decides what a gesture means (empty quadrant, full buffer, busy buzz).
///
/// Gestures (all distances in logical pixels, which equal dp):
///  * Single tap (down and up within 800 ms, at most 18 dp of movement) is
///    reported after a 300 ms explore window as [onExploreTap].
///  * A second tap on the same quadrant that starts inside that window is
///    reported when it lifts as [onCommitTap]. A tap on another quadrant
///    starts a new first tap and the earlier explore is dropped (6.3).
///  * Delete swipe: one finger, leftward travel of 64 dp with |dx| >= 2|dy|
///    reports [onDeleteSwipe] once.
///  * Two-finger tap: second finger down within 150 ms of the first, both
///    up within 300 ms of the first down, neither beyond 18 dp reports
///    [onClearTwoFingerTap] when the second finger lifts.
///  * Long press: one finger held 800 ms within 18 dp reports [onLongPress]
///    while the finger is still down. The lift then reports nothing (9.14).
///
/// A touch claimed by one gesture produces no other event (7.5, 8.14).
///
/// In [KeyboardMode.review] the quadrants are not distinguished: double tap
/// anywhere calls [onReviewConfirm], a left swipe calls [onReviewDiscard] and
/// a single tap calls [onReviewReplay]. Other gestures report nothing (10.5).
/// In [KeyboardMode.contactPage] the quadrants are distinguished as in
/// Compose: single tap is [onExploreTap], double tap on one quadrant is
/// [onCommitTap] and a left swipe is [onDeleteSwipe]. The owner maps them to
/// hear, select and go back, and the reducer ignores a long press and a
/// two-finger tap there (incoming-message-reader 12.19).
/// In [KeyboardMode.formatting] the compose callbacks are still called, since
/// the reducer answers each input with one busy buzz (9.3).
class TactileKeyboardSurface extends StatefulWidget {
  const TactileKeyboardSurface({
    super.key,
    required this.child,
    required this.mode,
    required this.onExploreTap,
    required this.onCommitTap,
    required this.onDeleteSwipe,
    required this.onClearTwoFingerTap,
    required this.onLongPress,
    required this.onReviewConfirm,
    required this.onReviewDiscard,
    required this.onReviewReplay,
    this.onReviewLongPress,
    this.isPlaybackRunning,
    this.onStopPlayback,
    this.onPressedQuadrantChanged,
    this.timerFactory = _defaultTimer,
    this.now = _defaultNow,
  });

  /// The quadrant visuals. It must fill the surface; it receives no touches
  /// of its own that this layer does not see.
  final Widget child;
  final KeyboardMode mode;

  /// Quadrant 0..3 in reading order (top left, top right, bottom left,
  /// bottom right). Called after the 300 ms explore window.
  final ValueChanged<int> onExploreTap;
  final ValueChanged<int> onCommitTap;
  final VoidCallback onDeleteSwipe;
  final VoidCallback onClearTwoFingerTap;
  final VoidCallback onLongPress;
  final VoidCallback onReviewConfirm;
  final VoidCallback onReviewDiscard;
  final VoidCallback onReviewReplay;

  /// Called when the 800 ms hold is accepted in Review. Null means ignored.
  final VoidCallback? onReviewLongPress;

  /// When it returns true at the touch-down of a first tap, [onStopPlayback]
  /// runs at once and the explore (or review replay) of that tap is
  /// suppressed. A second tap still commits or confirms (6.4, 10.3).
  final bool Function()? isPlaybackRunning;
  final VoidCallback? onStopPlayback;

  /// Quadrant currently touched by the first finger, or null.
  final ValueChanged<int?>? onPressedQuadrantChanged;

  /// Injectable for tests.
  final Timer Function(Duration, void Function()) timerFactory;
  final Duration Function() now;

  static const Duration exploreWindow = Duration(milliseconds: 300);
  static const Duration longPressDuration = Duration(milliseconds: 800);
  static const Duration maxTapDuration = Duration(milliseconds: 800);
  static const Duration twoFingerJoin = Duration(milliseconds: 150);
  static const Duration twoFingerTotal = Duration(milliseconds: 300);
  static const double tapSlop = 18;
  static const double swipeDistance = 64;

  static Timer _defaultTimer(Duration d, void Function() cb) => Timer(d, cb);
  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _defaultNow() => _clock.elapsed;

  @override
  State<TactileKeyboardSurface> createState() => _TactileKeyboardSurfaceState();
}

class _PointerTrack {
  _PointerTrack(this.quadrant, this.start, this.downAt);
  final int quadrant;
  final Offset start;
  final Duration downAt;
  bool movedBeyondSlop = false;
}

class _TactileKeyboardSurfaceState extends State<TactileKeyboardSurface> {
  final Map<int, _PointerTrack> _tracks = {};
  Size _size = Size.zero;

  // Per-touch session (from first finger down until all fingers are up).
  bool _consumed = false; // claimed by swipe, long press or dead touch
  bool _twoFinger = false; // valid two-finger candidate
  Duration? _firstDownAt;
  Timer? _longPressTimer;

  // Pending first tap, waiting for a possible second tap.
  Timer? _exploreTimer;
  int? _pendingQuadrant;
  bool _pendingSuppressed = false;
  bool _secondTapCandidate = false;
  bool _suppressThisTap = false;

  /// Review and Destination share one gesture shape: the Review-shaped
  /// callbacks are renamed by the screen (incoming-message-reader 9.1, 9.13).
  bool get _review =>
      widget.mode == KeyboardMode.review ||
      widget.mode == KeyboardMode.destination;

  bool get _inReview => widget.mode == KeyboardMode.review;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _exploreTimer?.cancel();
    super.dispose();
  }

  int _quadrantAt(Offset p) {
    final col = p.dx < _size.width / 2 ? 0 : 1;
    final row = p.dy < _size.height / 2 ? 0 : 1;
    return row * 2 + col;
  }

  void _setPressed(int? q) => widget.onPressedQuadrantChanged?.call(q);

  void _cancelExplore() {
    _exploreTimer?.cancel();
    _exploreTimer = null;
    _pendingQuadrant = null;
    _pendingSuppressed = false;
  }

  void _cancelLongPress() {
    _longPressTimer?.cancel();
    _longPressTimer = null;
  }

  void _resetSession() {
    _consumed = false;
    _twoFinger = false;
    _firstDownAt = null;
    _secondTapCandidate = false;
    _suppressThisTap = false;
    _cancelLongPress();
  }

  void _onDown(PointerDownEvent e) {
    final now = widget.now();
    if (_tracks.isEmpty) {
      _resetSession();
      _firstDownAt = now;
      final q = _quadrantAt(e.localPosition);
      _tracks[e.pointer] = _PointerTrack(q, e.localPosition, now);
      _setPressed(q);

      // Is this a second tap of a pending first tap?
      if (_exploreTimer != null) {
        final same = _review || _pendingQuadrant == q;
        _cancelExplore();
        _secondTapCandidate = same;
        // A different quadrant starts a new first tap (6.3).
      }
      if (!_secondTapCandidate &&
          (widget.isPlaybackRunning?.call() ?? false)) {
        widget.onStopPlayback?.call();
        _suppressThisTap = true;
      } else if (_secondTapCandidate &&
          (widget.isPlaybackRunning?.call() ?? false)) {
        widget.onStopPlayback?.call();
      }

      // No hold timer for the second tap of a double tap in Review (9.22).
      if (!(_inReview && _secondTapCandidate)) {
        _longPressTimer = widget.timerFactory(
          TactileKeyboardSurface.longPressDuration,
          _onLongPressTimer,
        );
      }
      return;
    }

    // A further finger.
    _cancelLongPress();
    _cancelExplore();
    _secondTapCandidate = false;
    final first = _firstDownAt;
    final valid = !_consumed &&
        _tracks.length == 1 &&
        first != null &&
        now - first <= TactileKeyboardSurface.twoFingerJoin &&
        !_tracks.values.first.movedBeyondSlop;
    _tracks[e.pointer] = _PointerTrack(_quadrantAt(e.localPosition), e.localPosition, now);
    if (valid) {
      _twoFinger = true;
    } else {
      // Late second finger or a third finger: no gesture for this touch.
      _twoFinger = false;
      _consumed = true;
    }
  }

  void _onLongPressTimer() {
    _longPressTimer = null;
    if (!mounted || _consumed || _twoFinger || _tracks.length != 1) return;
    if (_tracks.values.first.movedBeyondSlop) return;
    _consumed = true;
    _secondTapCandidate = false;
    if (_inReview) {
      // Hold to send: opens Destination_Mode (incoming-message-reader 9.2).
      widget.onReviewLongPress?.call();
      return;
    }
    if (_review) return; // Destination: ignored (9.16)
    widget.onLongPress();
  }

  void _onMove(PointerMoveEvent e) {
    final t = _tracks[e.pointer];
    if (t == null) return;
    final d = e.localPosition - t.start;
    if (d.distance > TactileKeyboardSurface.tapSlop) {
      t.movedBeyondSlop = true;
      _cancelLongPress();
      if (_twoFinger) {
        _twoFinger = false;
        _consumed = true;
      }
    }
    if (_consumed || _tracks.length != 1) return;
    if (d.dx <= -TactileKeyboardSurface.swipeDistance &&
        d.dx.abs() >= 2 * d.dy.abs()) {
      _consumed = true;
      _secondTapCandidate = false;
      _cancelLongPress();
      _cancelExplore();
      if (_review) {
        widget.onReviewDiscard();
      } else {
        widget.onDeleteSwipe();
      }
    }
  }

  void _onUp(PointerUpEvent e) {
    final t = _tracks.remove(e.pointer);
    if (t == null) return;
    final now = widget.now();

    if (_tracks.isNotEmpty) {
      // First of two fingers lifting: wait for the other.
      return;
    }
    _cancelLongPress();
    _setPressed(null);

    final wasTwoFinger = _twoFinger;
    final consumed = _consumed;
    final secondTap = _secondTapCandidate;
    final suppress = _suppressThisTap;
    final first = _firstDownAt;
    _resetSession();

    if (wasTwoFinger) {
      if (first != null &&
          now - first <= TactileKeyboardSurface.twoFingerTotal &&
          !t.movedBeyondSlop &&
          !consumed) {
        if (!_review) widget.onClearTwoFingerTap(); // 10.5: ignored in Review
      }
      return;
    }
    if (consumed ||
        t.movedBeyondSlop ||
        now - t.downAt > TactileKeyboardSurface.maxTapDuration) {
      return;
    }

    if (secondTap) {
      if (_review) {
        widget.onReviewConfirm();
      } else {
        widget.onCommitTap(t.quadrant);
      }
      return;
    }

    // First tap: wait for a possible second tap on the same quadrant.
    _pendingQuadrant = t.quadrant;
    _pendingSuppressed = suppress;
    _exploreTimer = widget.timerFactory(TactileKeyboardSurface.exploreWindow, () {
      final q = _pendingQuadrant;
      final suppressed = _pendingSuppressed;
      _cancelExplore();
      if (!mounted || q == null || suppressed) return;
      if (_review) {
        widget.onReviewReplay();
      } else {
        widget.onExploreTap(q);
      }
    });
  }

  void _onCancel(PointerCancelEvent e) {
    _tracks.remove(e.pointer);
    if (_tracks.isEmpty) {
      _setPressed(null);
      _resetSession();
    } else {
      _consumed = true;
      _twoFinger = false;
    }
  }

  @override
  void didUpdateWidget(TactileKeyboardSurface old) {
    super.didUpdateWidget(old);
    // A mode change invalidates a pending first tap (it was made in
    // another mode) and any running long-press timer.
    if (old.mode != widget.mode) {
      _cancelExplore();
      _cancelLongPress();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onDown,
          onPointerMove: _onMove,
          onPointerUp: _onUp,
          onPointerCancel: _onCancel,
          child: widget.child,
        );
      },
    );
  }
}
