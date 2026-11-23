import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/providers/camera_permission_provider.dart';
import 'package:pulsenav/services/native_bridge_provider.dart';
import 'package:pulsenav/services/native_bridge_service.dart';

import '../support/fakes.dart';

ProviderContainer _container(FakeNativeBridge bridge) {
  final c = ProviderContainer(
      overrides: [nativeBridgeServiceProvider.overrideWithValue(bridge)]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('starts unknown and maps granted', () async {
    final bridge = FakeNativeBridge();
    final c = _container(bridge);
    expect(c.read(cameraPermissionProvider), CameraPermissionState.unknown);
    final s = await c.read(cameraPermissionProvider.notifier).ensure();
    expect(s, CameraPermissionState.granted);
    expect(c.read(cameraPermissionProvider), CameraPermissionState.granted);
  });

  test('denied then granted on a second ensure', () async {
    final bridge = FakeNativeBridge()
      ..permissionReplies = [
        CameraPermissionStatus.denied,
        CameraPermissionStatus.granted,
      ];
    final c = _container(bridge);
    final n = c.read(cameraPermissionProvider.notifier);
    expect(await n.ensure(), CameraPermissionState.denied);
    expect(await n.ensure(), CameraPermissionState.granted);
    expect(bridge.permissionRequests, 2);
  });

  test('permanentlyDenied and openSettings calls the bridge', () async {
    final bridge = FakeNativeBridge()
      ..permissionReplies = [CameraPermissionStatus.permanentlyDenied];
    final c = _container(bridge);
    final n = c.read(cameraPermissionProvider.notifier);
    expect(await n.ensure(), CameraPermissionState.permanentlyDenied);
    expect(await n.openSettings(), isTrue);
    expect(bridge.openSettingsCalls, 1);
  });

  test('concurrent ensure calls share one request', () async {
    final bridge = FakeNativeBridge();
    final c = _container(bridge);
    final n = c.read(cameraPermissionProvider.notifier);
    await Future.wait([n.ensure(), n.ensure()]);
    expect(bridge.permissionRequests, 1);
  });

  group('NativeBridgeService status mapping', () {
    Future<CameraPermissionStatus> ask(Object? Function() reply) {
      const channel = MethodChannel('test/permission');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => reply());
      addTearDown(() => TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
      return NativeBridgeService(commands: channel).requestCameraPermission();
    }

    test('maps the three status strings', () async {
      expect(await ask(() => 'granted'), CameraPermissionStatus.granted);
      expect(await ask(() => 'denied'), CameraPermissionStatus.denied);
      expect(await ask(() => 'permanentlyDenied'),
          CameraPermissionStatus.permanentlyDenied);
    });

    test('unknown reply and platform error become denied', () async {
      expect(await ask(() => 'weird'), CameraPermissionStatus.denied);
      expect(await ask(() => null), CameraPermissionStatus.denied);
      expect(await ask(() => throw PlatformException(code: 'x')),
          CameraPermissionStatus.denied);
    });
  });
}
