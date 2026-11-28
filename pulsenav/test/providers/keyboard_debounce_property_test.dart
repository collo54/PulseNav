import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show expect, equals, isNotNull;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/keyboard_pager.dart';
import 'package:pulsenav/core/keyboard_volume_action.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';

import '../support/fakes.dart';

/// Virtual-time scheduler. Timers fire only when [advance] passes their due.
class _FakeClock {
  Duration now = Duration.zero;
  final List<_FakeTimer> _timers = [];
  final DateTime _epoch = DateTime(2024);

  DateTime time() => _epoch.add(now);

  Timer create(Duration d, void Function() cb) {
    final t = _FakeTimer(now + d, cb);
    _timers.add(t);
    return t;
  }

  void advance(Duration d) {
    final target = now + d;
    while (true) {
      final due = _timers.where((t) => t.active && t.due <= target).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      now = t.due;
      t.fire();
    }
    now = target;
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.due, this._cb);
  final Duration due;
  final void Function() _cb;
  bool _active = true;

  @override
  bool get isActive => _active;
  bool get active => _active;

  void fire() {
    _active = false;
    _cb();
  }

  @override
  void cancel() => _active = false;

  @override
  int get tick => 0;
}

void main() {
  // Feature: tactile-keyboard, Property 4: Quick scroll debounce
  // **Validates: Requirements 5.1, 5.4**
  property('Property 4: N quick presses start page number playback once', () {
    forAll(
      combine2(
        list(integer(min: 1, max: 399), minLength: 1, maxLength: 12),
        integer(min: 0, max: 1),
      ),
      (args) {
        final gaps = args.$1; // gap before each press after the first
        final firstDirection = args.$2;
        final clock = _FakeClock();
        final bridge = FakeNativeBridge();
        final container = ProviderContainer(overrides: [
          ...fakeOverrides(bridge: bridge),
          keyboardClockProvider.overrideWithValue(clock.time),
          keyboardTimerFactoryProvider.overrideWithValue(clock.create),
        ]);
        try {
        final announcements = <String>[];
        container.listen(keyboardAnnouncementProvider, (_, next) {
          if (next != null) announcements.add(next.text);
        });
        final notifier = container.read(keyboardProvider.notifier);
        notifier.open();
        bridge.calls.clear();
        announcements.clear();

        // N presses, each less than 400 ms (debounce) after the previous.
        final kinds = [
          for (var i = 0; i <= gaps.length; i++)
            (i + firstDirection).isEven
                ? KeyboardVolumeActionKind.pageNext
                : KeyboardVolumeActionKind.pagePrevious,
        ];
        notifier.onVolumeKeyAccepted(kinds.first);
        for (var i = 0; i < gaps.length; i++) {
          clock.advance(Duration(milliseconds: gaps[i]));
          // No page number playback while presses keep coming.
          expect(announcements.where((a) => a.startsWith('Page ')).length, 0);
          notifier.onVolumeKeyAccepted(kinds[i + 1]);
        }
        expect(notifier.lastAcceptedPressAt, isNotNull);
        final lastPage = container.read(keyboardProvider).page;
        expect(KeyboardPager.pageAt(lastPage), isNotNull);
        expect(announcements.where((a) => a.startsWith('Page ')).length, 0);
        expect(bridge.calls.where((c) => c.startsWith('pulseMorse')).length, 0);

        // Just before the debounce ends: still nothing.
        clock.advance(const Duration(milliseconds: 399));
        expect(announcements.where((a) => a.startsWith('Page ')).length, 0);

        // Debounce ends: exactly one page number playback, for the last page.
        clock.advance(const Duration(milliseconds: 1));
        expect(announcements.where((a) => a.startsWith('Page ')).toList(),
            equals(['Page $lastPage of 11']));

        // Let the delayed Morse of the page number run, and nothing else.
        clock.advance(const Duration(seconds: 10));
        expect(announcements.where((a) => a.startsWith('Page ')).length, 1);
        final morse =
            bridge.calls.where((c) => c.startsWith('pulseMorse')).toList();
        expect(morse.length, 1);
        expect(morse.single.startsWith('pulseMorse($lastPage,'), equals(true));
        } finally {
          container.dispose();
        }
      },
      // The default of 100 examples applies.
    );
  });
}
