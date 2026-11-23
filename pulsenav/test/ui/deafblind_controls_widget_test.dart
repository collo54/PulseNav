import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/datamodels/volume_key_event.dart';
import 'package:pulsenav/screens/calibration_screen.dart';
import 'package:pulsenav/screens/live_reader_screen.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/morse_haptic_signatures.dart';

import '../support/fakes.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget home,
  FakeNativeBridge bridge,
) async {
  tester.view.physicalSize = const Size(411, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: fakeOverrides(bridge: bridge),
    child: MaterialApp(theme: AppTheme.build(AppThemeMode.light), home: home),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
}

void main() {
  final ready = 'raw${MorseHapticSignatures.readyPattern().timings}';

  testWidgets('Live Reader sets volume keys and keep-screen-on, plays ready once',
      (tester) async {
    final bridge = FakeNativeBridge()..startCameraResult = true;
    await _pump(tester, const LiveReaderScreen(), bridge);
    expect(bridge.calls, contains('setVolumeKeysActive(true)'));
    expect(bridge.calls, contains('setKeepScreenOn(true)'));
    expect(bridge.calls.where((s) => s == ready).length, 1);
    final iStart = bridge.calls.indexOf('startCameraPipeline');
    expect(bridge.calls.indexOf(ready), greaterThan(iStart));

    // Leaving the screen clears both.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(bridge.calls, contains('setVolumeKeysActive(false)'));
    expect(bridge.calls, contains('setKeepScreenOn(false)'));
  });

  testWidgets('no ready pattern when the camera does not start',
      (tester) async {
    final bridge = FakeNativeBridge()..startCameraResult = false;
    await _pump(tester, const LiveReaderScreen(), bridge);
    expect(bridge.calls.where((s) => s == ready), isEmpty);
  });

  testWidgets('Live Reader forwards volume keys to the reader', (tester) async {
    final bridge = FakeNativeBridge()..startCameraResult = true;
    await _pump(tester, const LiveReaderScreen(), bridge);
    bridge.calls.clear();
    bridge.volumeController
        .add(const VolumeKeyEvent(direction: VolumeKeyDirection.down));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(bridge.calls, contains('runSmartGlance(deep=true)'));
    // Let the 500 ms gate and playback timers finish.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Calibration never takes the volume keys and shows no help text',
      (tester) async {
    final bridge = FakeNativeBridge();
    await _pump(tester, const CalibrationScreen(), bridge);
    expect(bridge.calls.where((s) => s.startsWith('setVolumeKeysActive')),
        isEmpty);
    expect(bridge.calls.where((s) => s.startsWith('setKeepScreenOn')), isEmpty);
    expect(find.textContaining('Volume up'), findsNothing);
    expect(find.textContaining('volume', findRichText: true), findsNothing);
    expect(find.text('Morse unit'), findsOneWidget);
    expect(find.text('250 ms'), findsOneWidget);
    // A stray event does nothing here.
    bridge.volumeController
        .add(const VolumeKeyEvent(direction: VolumeKeyDirection.up));
    await tester.pump();
    expect(bridge.calls.where((s) => s.startsWith('runSmartGlance')), isEmpty);
  });
}
