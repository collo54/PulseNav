import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/datamodels/keyboard_state.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/screens/show_screen.dart';

import '../support/fakes.dart';

/// Widget tests for the Show_Screen (tactile-keyboard 11.6, 11.7, 11.9, 11.11).
class _Harness {
  _Harness(this.tester, {required this.failCopy});
  final WidgetTester tester;
  final bool failCopy;
  final List<String?> copied = [];

  void install() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          if (failCopy) throw PlatformException(code: 'unavailable');
          copied.add((call.arguments as Map)['text'] as String?);
        }
        return null;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  }
}

Future<ProviderContainer> _pump(WidgetTester tester, String message) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: fakeOverrides(),
    child: MaterialApp(
      theme: AppTheme.build(AppThemeMode.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => ShowScreen(message: message),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return c;
}

bool _hasSemanticsLabel(WidgetTester tester, String label) => tester
    .widgetList<Semantics>(find.byType(Semantics))
    .any((s) => s.properties.label == label && s.properties.liveRegion == true);

void main() {
  testWidgets('copies the message once and announces success', (tester) async {
    final h = _Harness(tester, failCopy: false)..install();
    await _pump(tester, 'HELLO WORLD');
    expect(h.copied, ['HELLO WORLD']);
    expect(_hasSemanticsLabel(tester, ShowScreen.copiedText), isTrue);
  });

  testWidgets('announces failure when the clipboard throws', (tester) async {
    _Harness(tester, failCopy: true).install();
    await _pump(tester, 'HELLO');
    expect(find.text('HELLO'), findsOneWidget);
    expect(_hasSemanticsLabel(tester, ShowScreen.copyFailedText), isTrue);
    expect(_hasSemanticsLabel(tester, ShowScreen.copiedText), isFalse);
  });

  testWidgets('size change does not recopy', (tester) async {
    final h = _Harness(tester, failCopy: false)..install();
    await _pump(tester, 'HELLO WORLD');
    expect(h.copied, hasLength(1));

    tester.view.physicalSize = const Size(740, 360);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(360, 740);
    await tester.pumpAndSettle();
    expect(h.copied, hasLength(1));
  });

  testWidgets('Done resets keyboard state and closes the screen',
      (tester) async {
    _Harness(tester, failCopy: false).install();
    final c = await _pump(tester, 'HELLO');
    final n = c.read(keyboardProvider.notifier);
    n.onCommitTap(0);
    expect(c.read(keyboardProvider).buffer.text, isNotEmpty);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.byType(ShowScreen), findsNothing);
    final s = c.read(keyboardProvider);
    expect(s.showScreenOpen, isFalse);
    expect(s.buffer.text, isEmpty);
    expect(s, isA<KeyboardState>());
  });

  testWidgets('message stays centred after the copy status appears',
      (tester) async {
    _Harness(tester, failCopy: false).install();
    await _pump(tester, 'A');
    expect(_hasSemanticsLabel(tester, ShowScreen.copiedText), isTrue);
    final centre = tester.getCenter(find.text('A'));
    expect(centre.dx, moreOrLessEquals(180, epsilon: 2));
  }); // Requirement 11.2
}
