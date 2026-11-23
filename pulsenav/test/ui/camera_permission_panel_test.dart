import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/screens/live_reader_screen.dart';
import 'package:pulsenav/services/native_bridge_service.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/widgets/camera_permission_panel.dart';

import '../support/fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  FakeNativeBridge? bridge,
}) async {
  tester.view.physicalSize = const Size(411, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: fakeOverrides(bridge: bridge),
    child: MaterialApp(
      theme: AppTheme.build(AppThemeMode.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(2.0)),
        child: child!,
      ),
      home: home,
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('panel at text scale 2.0: text, no overflow, no spinner',
      (tester) async {
    var allow = 0, settings = 0;
    await _pump(
      tester,
      Scaffold(
        body: SizedBox(
          height: 300,
          child: CameraPermissionPanel(
            permanentlyDenied: true,
            onAllowCamera: () => allow++,
            onOpenSettings: () => settings++,
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Camera permission needed'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.ensureVisible(find.text('Open app settings'));
    await tester.tap(find.text('Open app settings'));
    expect(settings, 1);
    expect(allow, 0);
  });

  testWidgets('LiveReaderScreen: denied shows the panel, Allow camera asks again',
      (tester) async {
    final bridge = FakeNativeBridge()
      ..permissionReplies = [
        CameraPermissionStatus.denied,
        CameraPermissionStatus.granted,
      ];
    await _pump(tester, const LiveReaderScreen(), bridge: bridge);
    expect(find.text('Camera permission needed'), findsOneWidget);
    expect(bridge.startCameraCalls, 0);
    expect(bridge.permissionRequests, 1);

    await tester.ensureVisible(find.text('Allow camera'));
    await tester.tap(find.text('Allow camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(bridge.permissionRequests, 2);
    expect(bridge.startCameraCalls, 1);
    expect(find.text('Camera permission needed'), findsNothing);
  });

  testWidgets('LiveReaderScreen: permanently denied offers app settings',
      (tester) async {
    final bridge = FakeNativeBridge()
      ..permissionReplies = [CameraPermissionStatus.permanentlyDenied];
    await _pump(tester, const LiveReaderScreen(), bridge: bridge);
    expect(find.text('Open app settings'), findsOneWidget);
    await tester.ensureVisible(find.text('Open app settings'));
    await tester.tap(find.text('Open app settings'));
    await tester.pump();
    expect(bridge.openSettingsCalls, 1);
    expect(bridge.startCameraCalls, 0);
  });
}
