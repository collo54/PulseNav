import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/keyboard_mode.dart';
import 'package:pulsenav/ui/widgets/tactile_keyboard_surface.dart';

/// Widget tests for the gesture surface (tactile-keyboard 6.1, 6.2, 6.3,
/// 7.1, 7.3, 7.5, 8.14). Timers come from the test's fake clock; `now` is
/// advanced together with each pump.
void main() {
  late List<String> events;
  late int clockMs;

  // Quadrant centres in a 400x400 surface at the top left of the screen.
  const q0 = Offset(100, 100);
  const q1 = Offset(300, 100);
  const q3 = Offset(300, 300);

  Future<void> pumpSurface(WidgetTester tester) async {
    events = [];
    clockMs = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 400,
            child: TactileKeyboardSurface(
              mode: KeyboardMode.compose,
              now: () => Duration(milliseconds: clockMs),
              onExploreTap: (q) => events.add('explore$q'),
              onCommitTap: (q) => events.add('commit$q'),
              onDeleteSwipe: () => events.add('delete'),
              onClearTwoFingerTap: () => events.add('clear'),
              onLongPress: () => events.add('long'),
              onReviewConfirm: () => events.add('confirm'),
              onReviewDiscard: () => events.add('discard'),
              onReviewReplay: () => events.add('replay'),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> advance(WidgetTester tester, int ms) async {
    clockMs += ms;
    await tester.pump(Duration(milliseconds: ms));
  }

  Future<void> tap(WidgetTester tester, Offset at, {int holdMs = 50}) async {
    final g = await tester.startGesture(at);
    await advance(tester, holdMs);
    await g.up();
  }

  testWidgets('single tap reports one explore after 300 ms', (tester) async {
    await pumpSurface(tester);
    await tap(tester, q1);
    await advance(tester, 299);
    expect(events, isEmpty);
    await advance(tester, 1);
    await advance(tester, 1000);
    expect(events, ['explore1']);
  });

  testWidgets('second tap on same quadrant reports one commit, no explore',
      (tester) async {
    await pumpSurface(tester);
    await tap(tester, q1);
    await advance(tester, 100);
    await tap(tester, q1);
    await advance(tester, 1000);
    expect(events, ['commit1']);
  });

  testWidgets('tap on a different quadrant drops the earlier explore',
      (tester) async {
    await pumpSurface(tester);
    await tap(tester, q0);
    await advance(tester, 100);
    await tap(tester, q3);
    await advance(tester, 1000);
    expect(events, ['explore3']);
  });

  testWidgets('left swipe reports one delete and nothing else',
      (tester) async {
    await pumpSurface(tester);
    final g = await tester.startGesture(const Offset(300, 200));
    await advance(tester, 50);
    await g.moveBy(const Offset(-70, 0));
    await advance(tester, 50);
    await g.moveBy(const Offset(-30, 0));
    await g.up();
    await advance(tester, 1000);
    expect(events, ['delete']);
  });

  testWidgets('swipe starting at the screen edge reports one delete',
      (tester) async {
    await pumpSurface(tester);
    final g = await tester.startGesture(const Offset(397, 200));
    await advance(tester, 50);
    await g.moveBy(const Offset(-80, 5));
    await g.up();
    await advance(tester, 1000);
    expect(events, ['delete']);
  });

  testWidgets('two-finger tap reports one clear and no explore',
      (tester) async {
    await pumpSurface(tester);
    final a = await tester.startGesture(q0, pointer: 1);
    await advance(tester, 50);
    final b = await tester.startGesture(q1, pointer: 2);
    await advance(tester, 50);
    await a.up();
    await b.up();
    await advance(tester, 1000);
    expect(events, ['clear']);
  });

  testWidgets('long press reports once while down and nothing on lift',
      (tester) async {
    await pumpSurface(tester);
    final g = await tester.startGesture(q0);
    await advance(tester, 799);
    expect(events, isEmpty);
    await advance(tester, 1);
    expect(events, ['long']);
    await g.up();
    await advance(tester, 1000);
    expect(events, ['long']);
  });

  testWidgets('early lift before 800 ms is a tap, not a long press',
      (tester) async {
    await pumpSurface(tester);
    await tap(tester, q0, holdMs: 500);
    await advance(tester, 1000);
    expect(events, ['explore0']);
  });

  testWidgets('short swipe lifted before 64 dp reports nothing',
      (tester) async {
    await pumpSurface(tester);
    final g = await tester.startGesture(const Offset(300, 200));
    await advance(tester, 50);
    await g.moveBy(const Offset(-40, 0));
    await g.up();
    await advance(tester, 1000);
    expect(events, isEmpty);
  });
}
