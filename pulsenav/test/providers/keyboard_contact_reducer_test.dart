// Validates: Requirements 12.9, 12.10, 12.11, 12.12, 12.13, 12.15, 12.16,
// 12.17, 12.18, 12.19, 12.20, 12.21, 12.22, 12.26
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/contact_volume_action.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/datamodels/contact_entry.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';

ContactEntry _e(String n, {String? label}) =>
    ContactEntry(token: 't$n', displayName: n, label: label ?? n);

const _next = ContactVolumeKeyAccepted(ContactVolumeActionKind.nextPage);
const _prev = ContactVolumeKeyAccepted(ContactVolumeActionKind.previousPage);

KeyboardState _page({
  int page = 1,
  int count = 2,
  bool sending = false,
  List<ContactEntry>? entries,
}) =>
    KeyboardState(
      mode: KeyboardMode.contactPage,
      formattedMessage: 'HELLO',
      contactPage: page,
      contactPageCount: count,
      contactTotal: 6,
      contactEntries: entries ?? [_e('A'), _e('B'), _e('C'), _e('D')],
      sendAttemptRunning: sending,
      confirmationId: 3,
    );

KeyboardTransition _r(KeyboardState s, KeyboardEvent e) =>
    KeyboardReducer.reduce(s, e);

void main() {
  test('entering from Destination: page 1, Morse after a gap, no other cue',
      () {
    const dest = KeyboardState(
      mode: KeyboardMode.destination,
      formattedMessage: 'HELLO',
      contactLoading: true,
      sendAttemptRunning: true,
    );
    final (s, fx) = _r(
      dest,
      ContactPageLoaded(
          page: 1, entries: [_e('A')], total: 1, pageCount: 1),
    );
    expect(s.mode, KeyboardMode.contactPage);
    expect(s.contactPage, 1);
    expect(s.contactLoading, isFalse);
    expect(s.sendAttemptRunning, isFalse);
    expect(fx, contains(const PulseMorseAfterGap('1')));
    expect(fx.whereType<PlayCue>(), isEmpty);
    expect(fx.whereType<Announce>().single.message, 'Contacts, page 1 of 1');
  });

  test('next page: scrollTick, debounce, load; entries cleared', () {
    final (s, fx) = _r(_page(), _next);
    expect(s.contactPage, 2);
    expect(s.contactEntries, isEmpty);
    expect(fx, contains(const StopHaptics()));
    expect(fx, contains(const PlayCue(KeyboardCue.scrollTick)));
    expect(fx, contains(const RestartPageDebounce()));
    expect(fx.whereType<LoadContactPage>().single.page, 2);
    expect(fx.whereType<Announce>().single.message, 'Page 2 of 2');
  });

  test('page limits play limitPulse, keep the page and restart the debounce',
      () {
    for (final (state, event) in [
      (_page(), _prev),
      (_page(page: 2), _next),
    ]) {
      final (s, fx) = _r(state, event);
      expect(s.contactPage, state.contactPage);
      expect(fx, contains(const PlayCue(KeyboardCue.limitPulse)));
      expect(fx, contains(const RestartPageDebounce()));
      expect(fx.whereType<LoadContactPage>(), isEmpty);
    }
  });

  test('an ignored volume key changes nothing and plays nothing', () {
    final base = _page();
    final (s, fx) = _r(
        base, const ContactVolumeKeyAccepted(ContactVolumeActionKind.ignore));
    expect(s, same(base));
    expect(fx, isEmpty);
  });

  test('a late page result replaces entries only for the current page', () {
    final waiting = _page(page: 2, entries: const []);
    final (s, fx) = _r(
      waiting,
      ContactPageLoaded(page: 2, entries: [_e('E')], total: 6, pageCount: 2),
    );
    expect(s.contactEntries.map((e) => e.displayName), ['E']);
    expect(fx, isEmpty);
    final (stale, sfx) = _r(
      waiting,
      ContactPageLoaded(page: 1, entries: [_e('A')], total: 6, pageCount: 2),
    );
    expect(stale.contactEntries, isEmpty);
    expect(sfx, isEmpty);
  });

  test('single tap plays the label; empty quadrant plays emptyBuffer', () {
    final (_, fx) = _r(_page(), const ContactTap(2));
    expect(fx, contains(const PulseMorse('C')));
    final (_, fx2) = _r(_page(entries: [_e('A')]), const ContactTap(3));
    expect(fx2, contains(const PlayCue(KeyboardCue.emptyBuffer)));
    expect(fx2.whereType<PulseMorse>(), isEmpty);
    final (_, fx3) = _r(_page(), const ContactEmptyQuadrantTap());
    expect(fx3, contains(const PlayCue(KeyboardCue.emptyBuffer)));
  });

  test('double tap sends once with a fresh id and the entry token', () {
    final (s, fx) = _r(_page(), const ContactDoubleTap(1));
    expect(s.confirmationId, 4);
    expect(s.sendAttemptRunning, isTrue);
    expect(fx,
        contains(const StartContactSend(token: 'tB', confirmationId: 4, text: 'HELLO')));
    // Empty quadrant: no attempt.
    final (s2, fx2) = _r(_page(entries: [_e('A')]), const ContactDoubleTap(2));
    expect(s2.sendAttemptRunning, isFalse);
    expect(s2.confirmationId, 3);
    expect(fx2, [const PlayCue(KeyboardCue.emptyBuffer)]);
  });

  test('while sending, input plays busyBuzz once and starts nothing', () {
    for (final e in <KeyboardEvent>[
      const ContactTap(0),
      const ContactDoubleTap(0),
      const ContactSwipeLeft(),
      _next,
      const LongPressAccepted(),
    ]) {
      final (s, fx) = _r(_page(sending: true), e);
      expect(fx, [const PlayCue(KeyboardCue.busyBuzz)], reason: '$e');
      expect(s.confirmationId, 3);
      expect(s.mode, KeyboardMode.contactPage);
    }
  });

  test('swipe left leaves, clears the list and plays deleted', () {
    final (s, fx) = _r(_page(), const ContactSwipeLeft());
    expect(s.mode, KeyboardMode.destination);
    expect(s.contactEntries, isEmpty);
    expect(s.formattedMessage, 'HELLO');
    expect(fx, contains(const ClearContactList()));
    expect(fx, contains(const PlayCue(KeyboardCue.deleted)));
  });

  test('long press, two-finger tap and delete swipe change nothing', () {
    for (final e in <KeyboardEvent>[
      const LongPressAccepted(),
      const ClearTwoFingerTap(),
      const DeleteSwipe(),
    ]) {
      final base = _page();
      final (s, fx) = _r(base, e);
      expect(s, same(base), reason: '$e');
      expect(fx, isEmpty, reason: '$e');
    }
  });

  test('revocation returns to Destination with actionFailed and clears', () {
    final (s, fx) = _r(_page(), const ContactRevoked());
    expect(s.mode, KeyboardMode.destination);
    expect(s.contactEntries, isEmpty);
    expect(s.formattedMessage, 'HELLO');
    expect(fx, contains(const ClearContactList()));
    expect(fx, contains(const PlayCue(KeyboardCue.actionFailed)));
  });

  test('failure results in Destination set the notice and actionFailed', () {
    const dest = KeyboardState(
      mode: KeyboardMode.destination,
      contactLoading: true,
      sendAttemptRunning: true,
    );
    for (final (f, text) in [
      (ContactFailure.unreadable, 'Contacts could not be read'),
      (ContactFailure.empty, 'No contacts with phone numbers'),
    ]) {
      final (s, fx) = _r(dest, ContactPageFailed(f));
      expect(s.mode, KeyboardMode.destination);
      expect(s.contactNotice, text);
      expect(s.contactLoading, isFalse);
      expect(s.sendAttemptRunning, isFalse);
      expect(fx, contains(const PlayCue(KeyboardCue.actionFailed)));
    }
  });

  test('input while the contact list loads is ignored silently', () {
    const loading = KeyboardState(
      mode: KeyboardMode.destination,
      contactLoading: true,
      sendAttemptRunning: true,
    );
    final (s, fx) = _r(loading, const DestinationSwipeLeft());
    expect(s, same(loading));
    expect(fx, isEmpty);
  });

  test('a returned hand-off leaves the page and clears the list', () {
    final (s, fx) = _r(_page(sending: true), const HandOffReturned());
    expect(s.mode, KeyboardMode.destination);
    expect(s.contactEntries, isEmpty);
    expect(fx, contains(const ClearContactList()));
    expect(fx, contains(const PlayCue(KeyboardCue.handoffReturned)));
  });
}
