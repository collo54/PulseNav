import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/core/keyboard_pager.dart';
import 'package:pulsenav/core/keyboard_volume_action.dart';
import 'package:pulsenav/core/message_buffer.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';
import 'package:pulsenav/datamodels/route_event.dart';

const _busy = [PlayCue(KeyboardCue.busyBuzz)];

/// Builds a reachable state from small integers.
/// seed: [mode, page, bufferLen, route, showScreenOpen]
KeyboardState _state(List<int> s) {
  var buffer = const MessageBuffer.empty();
  final mode = KeyboardMode.values[s[0] % 3];
  var len = s[2] % 102; // 0..101, so the full buffer (100) is covered
  if (mode != KeyboardMode.compose && len == 0) len = 1; // 10.x: non-empty
  for (var i = 0; i < len; i++) {
    buffer = buffer.commit(String.fromCharCode(65 + i % 26));
  }
  final page = 1 + s[1] % 11;
  if (mode == KeyboardMode.compose) {
    return KeyboardState(page: page, buffer: buffer);
  }
  if (mode == KeyboardMode.formatting) {
    return KeyboardState(page: page, mode: mode, buffer: buffer);
  }
  return KeyboardState(
    page: page,
    mode: mode,
    buffer: buffer,
    formattedMessage: 'Msg ${buffer.text}',
    lastRoute: RouteKind.values[s[3] % 4],
    showScreenOpen: s[4] % 4 == 0,
  );
}

/// seed: [kind, quadrant, route/volume]
KeyboardEvent _event(List<int> s) {
  final q = s[1] % 4;
  return switch (s[0] % 15) {
    0 => ExploreTap(q),
    1 => CommitTap(q),
    2 => const EmptyQuadrantTap(),
    3 => const DeleteSwipe(),
    4 => const ClearTwoFingerTap(),
    5 => const LongPressAccepted(),
    6 => VolumeKeyAccepted(KeyboardVolumeActionKind.values[s[2] % 3]),
    7 => const BusyInput(),
    8 => FormatSucceeded('Ok', RouteKind.values[s[2] % 4]),
    9 => const FormatFailedOrOffline(),
    10 => const ReviewConfirm(),
    11 => const ReviewDiscard(),
    12 => const ReviewReplayTap(),
    13 => const ShowScreenClosed(),
    _ => const LongPressAccepted(),
  };
}

void main() {
  // Feature: tactile-keyboard, Property 12: Mode state machine
  // **Validates: Requirements 8.1, 9.2, 9.3, 9.5, 10.1-10.5, 10.7, 10.8**
  property('Property 12: keyboard mode state machine', () {
    forAll(
      combine2(
        list(integer(min: 0, max: 1000), minLength: 5, maxLength: 5),
        list(integer(min: 0, max: 1000), minLength: 3, maxLength: 3),
      ),
      (pair) {
        final s = _state(pair.$1);
        final e = _event(pair.$2);
        final (next, fx) = KeyboardReducer.reduce(s, e);
        final starts = fx.whereType<StartFormatRequest>().toList();

        // StartFormatRequest only from Compose with a non-empty buffer,
        // exactly once, on a long press.
        if (starts.isNotEmpty) {
          expect(starts.length, 1);
          expect(s.mode, KeyboardMode.compose);
          expect(s.showScreenOpen, isFalse);
          expect(s.buffer.isEmpty, isFalse);
          expect(e, isA<LongPressAccepted>());
          expect(starts.single.text, s.buffer.text);
          expect(next.mode, KeyboardMode.formatting);
          expect(next.buffer, s.buffer);
        }

        if (e is ShowScreenClosed) {
          expect(next, const KeyboardState());
          expect(fx, isEmpty);
          return;
        }
        if (s.showScreenOpen) {
          expect(next, s);
          expect(fx, isEmpty);
          return;
        }

        switch (s.mode) {
          case KeyboardMode.compose:
            if (e is LongPressAccepted) {
              if (s.buffer.isEmpty) {
                expect(next, s);
                expect(fx, [const PlayCue(KeyboardCue.emptyBuffer)]);
              } else {
                expect(next.mode, KeyboardMode.formatting);
                expect(next.page, s.page);
                expect(starts, hasLength(1));
              }
            } else {
              expect(next.mode, KeyboardMode.compose);
              expect(starts, isEmpty);
            }
            if (e is CommitTap) {
              final ch = KeyboardPager.pageAt(s.page)!.quadrants[e.quadrant];
              if (ch.isNotEmpty && !s.buffer.isFull) {
                expect(next.buffer.text, s.buffer.text + ch);
              } else {
                expect(next.buffer, s.buffer);
              }
            }
            if (e is DeleteSwipe) {
              expect(next.buffer.length, s.buffer.isEmpty ? 0 : s.buffer.length - 1);
            }
            if (e is ClearTwoFingerTap) expect(next.buffer.isEmpty, isTrue);
            if (e is! CommitTap && e is! DeleteSwipe && e is! ClearTwoFingerTap) {
              expect(next.buffer, s.buffer);
            }
            if (e is! VolumeKeyAccepted) expect(next.page, s.page);
          case KeyboardMode.formatting:
            expect(starts, isEmpty);
            expect(next.buffer, s.buffer);
            expect(next.page, s.page);
            if (e is FormatSucceeded) {
              expect(next.mode, KeyboardMode.review);
              expect(next.formattedMessage, e.sanitized);
              expect(next.lastRoute, e.route);
            } else if (e is FormatFailedOrOffline) {
              expect(next.mode, KeyboardMode.review);
              expect(next.formattedMessage, s.buffer.text);
              expect(next.lastRoute, RouteKind.deterministicFallback);
            } else if (e is ReviewConfirm ||
                e is ReviewDiscard ||
                e is ReviewReplayTap ||
                (e is VolumeKeyAccepted &&
                    e.kind == KeyboardVolumeActionKind.ignore)) {
              expect(next, s);
              expect(fx, isEmpty);
            } else {
              expect(next, s);
              expect(fx, _busy);
            }
          case KeyboardMode.review:
            expect(starts, isEmpty);
            expect(next.page, s.page);
            expect(next.buffer, s.buffer);
            if (e is ReviewDiscard) {
              expect(next.mode, KeyboardMode.compose);
              expect(next.formattedMessage, isNull);
              expect(next.lastRoute, isNull);
              expect(next.showScreenOpen, isFalse);
            } else if (e is ReviewConfirm) {
              expect(next.mode, KeyboardMode.review);
              expect(next.showScreenOpen, isTrue);
              expect(fx.whereType<OpenShowScreen>(), hasLength(1));
            } else if (e is ReviewReplayTap) {
              expect(next, s);
              expect(fx, [PulseMorse(s.formattedMessage!)]);
            } else {
              expect(next, s);
              expect(fx, isEmpty);
            }
          case KeyboardMode.destination:
      case KeyboardMode.contactPage:
            // Not generated here (mode index is taken modulo 3); covered by
            // the Destination_Mode tests.
            break;
        }
      },
      maxExamples: 300,
    );
  });
}
