import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/destination_volume_action.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/destination_option.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';

IncomingMessage _msg(int n, {required bool canReply}) => IncomingMessage(
      id: 'm$n',
      appPackage: 'p',
      appLabel: 'App',
      sender: 'Ann',
      arrivedAtMs: n,
      unread: true,
      canReply: canReply,
    );

/// Starting states: Compose, Review, and Review with a preset Reply_Target.
KeyboardState _start(int n) => switch (n % 3) {
      0 => const KeyboardState(),
      1 => const KeyboardState(
          mode: KeyboardMode.review, formattedMessage: 'HELLO'),
      _ => KeyboardState(
          mode: KeyboardMode.review,
          formattedMessage: 'HELLO',
          replyTarget: _msg(0, canReply: true),
        ),
    };

/// seed: [kind, a, b]
KeyboardEvent _event(List<int> s) {
  return switch (s[0] % 8) {
    0 || 1 => DestinationLongPressAccepted(
        messages: [
          for (var i = 0; i < s[1] % 3; i++) _msg(i + 1, canReply: (s[2] >> i) & 1 == 1),
        ],
        senderNumberAvailable: (_) => s[2] % 2 == 0,
      ),
    2 => DestinationVolumeKeyAccepted(
        DestinationVolumeActionKind.values[s[1] % 3]),
    3 => const DestinationReplayTap(),
    4 || 5 => const DestinationDoubleTap(),
    6 => const DestinationSwipeLeft(),
    _ => SendAttemptFinished(
        removeOption: s[1] % 2 == 0
            ? null
            : DestinationOptionKind.values[s[2] % DestinationOptionKind.values.length],
      ),
  };
}

void main() {
  // Feature: incoming-message-reader, Property 8 applied through the reducer
  // **Validates: Requirements 9.13, 9.20, 9.23**
  property('Destination_Mode state machine invariants', () {
    forAll(
      combine2(
        integer(min: 0, max: 2),
        list(
          list(integer(min: 0, max: 1000), minLength: 3, maxLength: 3),
          minLength: 1,
          maxLength: 25,
        ),
      ),
      (input) {
        var state = _start(input.$1);
        for (final seed in input.$2) {
          final event = _event(seed);
          final before = state;
          final (next, fx) = KeyboardReducer.reduce(before, event);

          // No format request from any destination event, in any mode.
          expect(fx.whereType<StartFormatRequest>(), isEmpty);

          final sends = fx.whereType<StartSendAttempt>().toList();
          if (sends.isNotEmpty) {
            expect(sends, hasLength(1));
            expect(event, isA<DestinationDoubleTap>());
            expect(before.mode, KeyboardMode.destination);
            expect(before.destinationOptions, isNotEmpty);
            expect(before.sendAttemptRunning, isFalse);
            expect(sends.single.option, before.currentOption!.kind);
            expect(sends.single.confirmationId, before.confirmationId + 1);
            expect(next.confirmationId, before.confirmationId + 1);
            expect(next.sendAttemptRunning, isTrue);
          } else {
            expect(next.confirmationId, before.confirmationId);
          }

          // Outside Destination_Mode these events change nothing.
          if (before.mode != KeyboardMode.destination &&
              event is! DestinationLongPressAccepted) {
            expect(next, before);
          }

          // The option index stays in range while options exist.
          if (next.destinationOptions.isNotEmpty) {
            expect(next.currentOptionIndex, greaterThanOrEqualTo(0));
            expect(next.currentOptionIndex,
                lessThan(next.destinationOptions.length));
            expect(next.currentOption, isNotNull);
          }
          state = next;
        }
      },
    );
  });
}
