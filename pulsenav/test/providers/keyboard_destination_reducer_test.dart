import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/destination_volume_action.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/destination_option.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';

IncomingMessage _msg(String id, {bool canReply = true, String sender = 'Ann'}) =>
    IncomingMessage(
      id: id,
      appPackage: 'p',
      appLabel: 'App',
      sender: sender,
      arrivedAtMs: 1,
      unread: true,
      canReply: canReply,
    );

const _review = KeyboardState(
  mode: KeyboardMode.review,
  formattedMessage: 'HELLO',
);

KeyboardState _open({
  List<IncomingMessage> messages = const [],
  bool number = false,
  KeyboardState from = _review,
}) =>
    KeyboardReducer.reduce(
      from,
      DestinationLongPressAccepted(
        messages: messages,
        senderNumberAvailable: (_) => number,
      ),
    ).$1;

List<DestinationOptionKind> _kinds(KeyboardState s) =>
    [for (final o in s.destinationOptions) o.kind];

void main() {
  test('long press in Review opens Destination_Mode with the opened cue', () {
    final (s, fx) = KeyboardReducer.reduce(
      _review,
      DestinationLongPressAccepted(messages: [_msg('a')]),
    );
    expect(s.mode, KeyboardMode.destination);
    expect(s.formattedMessage, 'HELLO');
    expect(fx, contains(const PlayCue(KeyboardCue.destinationOpened)));
    expect(
      fx,
      contains(const PulseMorse('RANN',
          afterCue: true, afterCueOf: KeyboardCue.destinationOpened)),
    );
  });

  test('options follow the availability rules', () {
    expect(_kinds(_open()), [
      DestinationOptionKind.contact,
      DestinationOptionKind.share,
    ]);
    expect(_kinds(_open(messages: [_msg('a', canReply: false)])),
        [DestinationOptionKind.contact, DestinationOptionKind.share]);
    expect(_kinds(_open(messages: [_msg('a')])), [
      DestinationOptionKind.reply,
      DestinationOptionKind.contact,
      DestinationOptionKind.share,
    ]);
    expect(_kinds(_open(messages: [_msg('a')], number: true)), [
      DestinationOptionKind.reply,
      DestinationOptionKind.messageSender,
      DestinationOptionKind.contact,
      DestinationOptionKind.share,
    ]);
    // Newest can-reply message wins when there is no preset target.
    final s = _open(messages: [_msg('n', canReply: false), _msg('o')]);
    expect(s.replyTarget?.id, 'o');
  });

  test('stepping stays in range and never wraps', () {
    var s = _open(); // contact, share
    const next = DestinationVolumeKeyAccepted(DestinationVolumeActionKind.nextOption);
    const prev =
        DestinationVolumeKeyAccepted(DestinationVolumeActionKind.previousOption);
    var (a, fx) = KeyboardReducer.reduce(s, prev);
    expect(a.currentOptionIndex, 0);
    expect(fx, contains(const PlayCue(KeyboardCue.limitPulse)));
    (a, fx) = KeyboardReducer.reduce(s, next);
    expect(a.currentOptionIndex, 1);
    expect(fx, contains(const PlayCue(KeyboardCue.scrollTick)));
    expect(fx, contains(const RestartPageDebounce()));
    (a, fx) = KeyboardReducer.reduce(a, next);
    expect(a.currentOptionIndex, 1);
    expect(fx, contains(const PlayCue(KeyboardCue.limitPulse)));
  });

  test('single tap replays the label, swipe left returns to Review', () {
    final s = _open(messages: [_msg('a')]);
    expect(KeyboardReducer.reduce(s, const DestinationReplayTap()).$2,
        [const PulseMorse('RANN')]);
    final (r, fx) = KeyboardReducer.reduce(s, const DestinationSwipeLeft());
    expect(r.mode, KeyboardMode.review);
    expect(r.formattedMessage, 'HELLO');
    expect(fx, contains(const PlayCue(KeyboardCue.deleted)));
  });

  test('double tap emits one Send_Attempt with a fresh Confirmation_Id', () {
    final s = _open(messages: [_msg('a')]);
    final (a, fx) = KeyboardReducer.reduce(s, const DestinationDoubleTap());
    expect(a.confirmationId, 1);
    expect(a.sendAttemptRunning, isTrue);
    expect(fx.whereType<StartSendAttempt>(), [
      const StartSendAttempt(
        option: DestinationOptionKind.reply,
        confirmationId: 1,
        messageId: 'a',
        text: 'HELLO',
      ),
    ]);
    // While running: busyBuzz, no second attempt.
    final (b, fx2) = KeyboardReducer.reduce(a, const DestinationDoubleTap());
    expect(b, a);
    expect(fx2, [const PlayCue(KeyboardCue.busyBuzz)]);
    // Finished: a second selection gets id 2.
    final (c, _) = KeyboardReducer.reduce(a, const SendAttemptFinished());
    expect(KeyboardReducer.reduce(c, const DestinationDoubleTap()).$1.confirmationId, 2);
  });

  test('unavailable option fails without a Send_Attempt', () {
    final s = _open(messages: [_msg('a')]).copyWith(clearReplyTarget: true);
    final (a, fx) = KeyboardReducer.reduce(s, const DestinationDoubleTap());
    expect(a, s);
    expect(fx, [const PlayCue(KeyboardCue.actionFailed)]);
  });

  test('removing the Reply option makes the first remaining current', () {
    final s = _open(messages: [_msg('a')]);
    final (a, _) = KeyboardReducer.reduce(
        s, const SendAttemptFinished(removeOption: DestinationOptionKind.reply));
    expect(_kinds(a), [DestinationOptionKind.contact, DestinationOptionKind.share]);
    expect(a.currentOptionIndex, 0);
  });

  test('other input is ignored in Destination_Mode', () {
    final s = _open();
    for (final e in const [
      LongPressAccepted(),
      ClearTwoFingerTap(),
      DeleteSwipe(),
      ExploreTap(0),
    ]) {
      final (a, fx) = KeyboardReducer.reduce(s, e);
      expect(a, s);
      expect(fx, isEmpty);
    }
  });
}
