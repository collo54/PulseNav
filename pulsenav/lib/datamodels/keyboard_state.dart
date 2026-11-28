import '../core/keyboard_mode.dart';
import '../core/keyboard_pager.dart';
import '../core/keyboard_volume_action.dart';
import '../core/message_buffer.dart';
import 'route_event.dart';

/// Immutable state of the Tactile Keyboard screen.
class KeyboardState {
  const KeyboardState({
    this.page = 1,
    this.mode = KeyboardMode.compose,
    this.buffer = const MessageBuffer.empty(),
    this.formattedMessage,
    this.lastRoute,
    this.pressedQuadrant,
    this.showScreenOpen = false,
  });

  final int page; // 1..11
  final KeyboardMode mode;
  final MessageBuffer buffer;

  /// Set only in Review.
  final String? formattedMessage;

  /// Null until a Format_Request completes. [RouteKind.deterministicFallback]
  /// stands for the "Raw" chip.
  final RouteKind? lastRoute;

  /// 0..3 while a quadrant is pressed (outline), else null.
  final int? pressedQuadrant;
  final bool showScreenOpen;

  KeyboardState copyWith({
    int? page,
    KeyboardMode? mode,
    MessageBuffer? buffer,
    String? formattedMessage,
    bool clearFormattedMessage = false,
    RouteKind? lastRoute,
    bool clearLastRoute = false,
    int? pressedQuadrant,
    bool clearPressedQuadrant = false,
    bool? showScreenOpen,
  }) {
    return KeyboardState(
      page: page ?? this.page,
      mode: mode ?? this.mode,
      buffer: buffer ?? this.buffer,
      formattedMessage: clearFormattedMessage
          ? null
          : (formattedMessage ?? this.formattedMessage),
      lastRoute: clearLastRoute ? null : (lastRoute ?? this.lastRoute),
      pressedQuadrant: clearPressedQuadrant
          ? null
          : (pressedQuadrant ?? this.pressedQuadrant),
      showScreenOpen: showScreenOpen ?? this.showScreenOpen,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is KeyboardState &&
      other.page == page &&
      other.mode == mode &&
      other.buffer == buffer &&
      other.formattedMessage == formattedMessage &&
      other.lastRoute == lastRoute &&
      other.pressedQuadrant == pressedQuadrant &&
      other.showScreenOpen == showScreenOpen;

  @override
  int get hashCode => Object.hash(page, mode, buffer, formattedMessage,
      lastRoute, pressedQuadrant, showScreenOpen);
}

// ---------------------------------------------------------------- events

sealed class KeyboardEvent {
  const KeyboardEvent();
}

/// Single tap on a quadrant (0..3) after the double-tap window expired.
class ExploreTap extends KeyboardEvent {
  const ExploreTap(this.quadrant);
  final int quadrant;
}

/// Double tap on a quadrant (0..3).
class CommitTap extends KeyboardEvent {
  const CommitTap(this.quadrant);
  final int quadrant;
}

class EmptyQuadrantTap extends KeyboardEvent {
  const EmptyQuadrantTap();
}

class DeleteSwipe extends KeyboardEvent {
  const DeleteSwipe();
}

class ClearTwoFingerTap extends KeyboardEvent {
  const ClearTwoFingerTap();
}

class LongPressAccepted extends KeyboardEvent {
  const LongPressAccepted();
}

/// A volume key that [KeyboardVolumeAction.decide] already evaluated.
class VolumeKeyAccepted extends KeyboardEvent {
  const VolumeKeyAccepted(this.kind);
  final KeyboardVolumeActionKind kind;
}

/// Input that must play busyBuzz() once in Formatting (design: notifier
/// `onBusyInput`, used for volume keys with repeatCount 0).
class BusyInput extends KeyboardEvent {
  const BusyInput();
}

class FormatSucceeded extends KeyboardEvent {
  const FormatSucceeded(this.sanitized, this.route);
  final String sanitized;
  final RouteKind route;
}

class FormatFailedOrOffline extends KeyboardEvent {
  const FormatFailedOrOffline();
}

class ReviewConfirm extends KeyboardEvent {
  const ReviewConfirm();
}

class ReviewDiscard extends KeyboardEvent {
  const ReviewDiscard();
}

class ReviewReplayTap extends KeyboardEvent {
  const ReviewReplayTap();
}

/// The Show_Screen was closed: fresh Compose state (navigation diagram).
class ShowScreenClosed extends KeyboardEvent {
  const ShowScreenClosed();
}

// --------------------------------------------------------------- effects

enum KeyboardCue {
  pageNumberReady,
  scrollTick,
  limitPulse,
  committed,
  deleted,
  cleared,
  formattedReady,
  sentShown,
  offlineFallback,
  emptyBuffer,
  busyBuzz,
}

sealed class KeyboardEffect {
  const KeyboardEffect();
}

class PlayCue extends KeyboardEffect {
  const PlayCue(this.cue);
  final KeyboardCue cue;
  @override
  bool operator ==(Object other) => other is PlayCue && other.cue == cue;
  @override
  int get hashCode => cue.hashCode;
}

class StopHaptics extends KeyboardEffect {
  const StopHaptics();
  @override
  bool operator ==(Object other) => other is StopHaptics;
  @override
  int get hashCode => 0;
}

/// Start exactly one Format_Request with [text] (the buffer text).
class StartFormatRequest extends KeyboardEffect {
  const StartFormatRequest(this.text);
  final String text;
  @override
  bool operator ==(Object other) =>
      other is StartFormatRequest && other.text == text;
  @override
  int get hashCode => text.hashCode;
}

/// Pulse [text] as Morse. With [afterCue] it starts one inter-letter gap
/// after the preceding cue ends (requirement 9.9).
class PulseMorse extends KeyboardEffect {
  const PulseMorse(this.text, {this.afterCue = false});
  final String text;
  final bool afterCue;
  @override
  bool operator ==(Object other) =>
      other is PulseMorse && other.text == text && other.afterCue == afterCue;
  @override
  int get hashCode => Object.hash(text, afterCue);
}

class Announce extends KeyboardEffect {
  const Announce(this.message);
  final String message;
  @override
  bool operator ==(Object other) =>
      other is Announce && other.message == message;
  @override
  int get hashCode => message.hashCode;
}

/// (Re)start the Quick_Scroll_Debounce timer.
class RestartPageDebounce extends KeyboardEffect {
  const RestartPageDebounce();
  @override
  bool operator ==(Object other) => other is RestartPageDebounce;
  @override
  int get hashCode => 1;
}

/// Cancel a pending page number playback (requirement 5.6).
class CancelPageDebounce extends KeyboardEffect {
  const CancelPageDebounce();
  @override
  bool operator ==(Object other) => other is CancelPageDebounce;
  @override
  int get hashCode => 2;
}

class OpenShowScreen extends KeyboardEffect {
  const OpenShowScreen();
  @override
  bool operator ==(Object other) => other is OpenShowScreen;
  @override
  int get hashCode => 3;
}

typedef KeyboardTransition = (KeyboardState, List<KeyboardEffect>);

// --------------------------------------------------------------- reducer

abstract final class KeyboardReducer {
  static const String announceFormatted = 'Formatted message ready';
  static const String announceRaw = 'Formatting unavailable, raw message ready';

  /// Pure transition function following the design's transition table.
  static KeyboardTransition reduce(KeyboardState state, KeyboardEvent event) {
    if (event is ShowScreenClosed) {
      return (const KeyboardState(), const []);
    }
    // While the Show_Screen is open nothing else changes (4.13, 10.8).
    if (state.showScreenOpen) return _noop(state);

    return switch (state.mode) {
      KeyboardMode.compose => _compose(state, event),
      KeyboardMode.formatting => _formatting(state, event),
      KeyboardMode.review => _review(state, event),
    };
  }

  static KeyboardTransition _noop(KeyboardState s) => (s, const []);

  // ------------------------------------------------------------- Compose

  static KeyboardTransition _compose(KeyboardState s, KeyboardEvent e) {
    switch (e) {
      case ExploreTap(:final quadrant):
        final ch = _char(s, quadrant);
        if (ch.isEmpty) return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        return (s, [const StopHaptics(), PulseMorse(ch)]);
      case CommitTap(:final quadrant):
        final ch = _char(s, quadrant);
        if (ch.isEmpty) return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        if (s.buffer.isFull) {
          return (
            s,
            const [StopHaptics(), PlayCue(KeyboardCue.limitPulse)],
          );
        }
        return (
          s.copyWith(buffer: s.buffer.commit(ch)),
          const [StopHaptics(), PlayCue(KeyboardCue.committed)],
        );
      case EmptyQuadrantTap():
        return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
      case DeleteSwipe():
        if (s.buffer.isEmpty) {
          return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        }
        return (
          s.copyWith(buffer: s.buffer.deleteLast()),
          const [PlayCue(KeyboardCue.deleted)],
        );
      case ClearTwoFingerTap():
        if (s.buffer.isEmpty) {
          return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        }
        return (
          s.copyWith(buffer: s.buffer.clear()),
          const [PlayCue(KeyboardCue.cleared)],
        );
      case VolumeKeyAccepted(:final kind):
        return _page(s, kind);
      case LongPressAccepted():
        if (s.buffer.isEmpty) {
          return (s, const [PlayCue(KeyboardCue.emptyBuffer)]);
        }
        return (
          s.copyWith(
            mode: KeyboardMode.formatting,
            clearPressedQuadrant: true,
          ),
          [
            const StopHaptics(),
            const CancelPageDebounce(),
            StartFormatRequest(s.buffer.text),
          ],
        );
      // Events that only apply in other modes.
      case BusyInput():
      case FormatSucceeded():
      case FormatFailedOrOffline():
      case ReviewConfirm():
      case ReviewDiscard():
      case ReviewReplayTap():
      case ShowScreenClosed():
        return _noop(s);
    }
  }

  static KeyboardTransition _page(KeyboardState s, KeyboardVolumeActionKind k) {
    final (int next, PageStepResult result) = switch (k) {
      KeyboardVolumeActionKind.pageNext => KeyboardPager.next(s.page),
      KeyboardVolumeActionKind.pagePrevious => KeyboardPager.previous(s.page),
      KeyboardVolumeActionKind.ignore => (s.page, PageStepResult.limit),
    };
    if (k == KeyboardVolumeActionKind.ignore) return _noop(s);
    return (
      s.copyWith(page: next),
      [
        const StopHaptics(),
        PlayCue(result == PageStepResult.changed
            ? KeyboardCue.scrollTick
            : KeyboardCue.limitPulse),
        const RestartPageDebounce(),
      ],
    );
  }

  static String _char(KeyboardState s, int quadrant) {
    final page = KeyboardPager.pageAt(s.page);
    if (page == null || quadrant < 0 || quadrant > 3) return '';
    return page.quadrants[quadrant];
  }

  // ---------------------------------------------------------- Formatting

  static KeyboardTransition _formatting(KeyboardState s, KeyboardEvent e) {
    switch (e) {
      case FormatSucceeded(:final sanitized, :final route):
        return (
          s.copyWith(
            mode: KeyboardMode.review,
            formattedMessage: sanitized,
            lastRoute: route,
          ),
          [
            const PlayCue(KeyboardCue.formattedReady),
            PulseMorse(sanitized, afterCue: true),
            const Announce(announceFormatted),
          ],
        );
      case FormatFailedOrOffline():
        // No automatic Morse of the raw text (9.15).
        return (
          s.copyWith(
            mode: KeyboardMode.review,
            formattedMessage: s.buffer.text,
            lastRoute: RouteKind.deterministicFallback,
          ),
          const [
            PlayCue(KeyboardCue.offlineFallback),
            Announce(announceRaw),
          ],
        );
      case VolumeKeyAccepted(:final kind):
        // The notifier filters repeatCount > 0 / otherKeyDown to Ignore,
        // which plays nothing (9.4).
        if (kind == KeyboardVolumeActionKind.ignore) return _noop(s);
        return (s, const [PlayCue(KeyboardCue.busyBuzz)]);
      case ExploreTap():
      case CommitTap():
      case EmptyQuadrantTap():
      case DeleteSwipe():
      case ClearTwoFingerTap():
      case LongPressAccepted():
      case BusyInput():
        return (s, const [PlayCue(KeyboardCue.busyBuzz)]);
      case ReviewConfirm():
      case ReviewDiscard():
      case ReviewReplayTap():
      case ShowScreenClosed():
        return _noop(s);
    }
  }

  // -------------------------------------------------------------- Review

  static KeyboardTransition _review(KeyboardState s, KeyboardEvent e) {
    switch (e) {
      case ReviewConfirm():
        return (
          s.copyWith(showScreenOpen: true),
          const [
            StopHaptics(),
            PlayCue(KeyboardCue.sentShown),
            OpenShowScreen(),
          ],
        );
      case ReviewDiscard():
        return (
          s.copyWith(
            mode: KeyboardMode.compose,
            clearFormattedMessage: true,
            clearLastRoute: true,
          ),
          const [StopHaptics(), PlayCue(KeyboardCue.deleted)],
        );
      case ReviewReplayTap():
        final text = s.formattedMessage;
        if (text == null || text.isEmpty) return _noop(s);
        return (s, [PulseMorse(text)]);
      // Ignore rules (10.5): no cue, no state change, no request.
      case ExploreTap():
      case CommitTap():
      case EmptyQuadrantTap():
      case DeleteSwipe():
      case ClearTwoFingerTap():
      case LongPressAccepted():
      case VolumeKeyAccepted():
      case BusyInput():
      case FormatSucceeded():
      case FormatFailedOrOffline():
      case ShowScreenClosed():
        return _noop(s);
    }
  }
}
