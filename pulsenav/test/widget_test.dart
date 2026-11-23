import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/main.dart';
import 'package:pulsenav/providers/app_startup_provider.dart';
import 'package:pulsenav/services/native_bridge_provider.dart';
import 'package:pulsenav/services/native_bridge_service.dart';

void main() {
  testWidgets('shows retry on initialization screen when bridge is missing',
      (tester) async {
    const channel = MethodChannel('test/unavailable');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'unavailable');
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        nativeBridgeServiceProvider
            .overrideWithValue(NativeBridgeService(commands: channel)),
      ],
      child: const PulseNavApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final container =
        ProviderScope.containerOf(tester.element(find.byType(PulseNavApp)));
    expect(container.read(appStartupProvider), StartupState.bridgeUnavailable);
    expect(find.text('Retry'), findsOneWidget);
  });
}
