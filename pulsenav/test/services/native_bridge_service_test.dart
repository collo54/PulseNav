
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/app_constants.dart';
import 'package:pulsenav/core/app_exceptions.dart';
import 'package:pulsenav/services/native_bridge_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(kCommandsChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late NativeBridgeService service;
  final calls = <MethodCall>[];

  void mock(Future<Object?> Function(MethodCall) handler) {
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  Future<String?> format() => service.formatMessage(
        text: 'HELLO',
        cloudModel: 'gemini-3.8-flash',
        inferenceMode: 'PREFER_ON_DEVICE',
      );

  setUp(() {
    calls.clear();
    service = NativeBridgeService(commands: channel);
  });

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('formatMessage', () {
    test('returns the model text on an ok payload', () async {
      mock((_) async => {'status': 'ok', 'text': 'Hello'});
      expect(await format(), 'Hello');
      expect(calls.single.method, kCmdFormatMessage);
      expect(calls.single.arguments, {
        'text': 'HELLO',
        'cloudModel': 'gemini-3.8-flash',
        'inferenceMode': 'PREFER_ON_DEVICE',
      });
    }); // Requirement 9.3

    test('returns null on noResult', () async {
      mock((_) async => {'status': 'noResult'});
      expect(await format(), isNull);
    }); // Requirement 9.4

    test('maps invalid_arguments to InvalidArgumentsException', () async {
      mock((_) async => throw PlatformException(
          code: 'invalid_arguments', message: 'bad'));
      expect(format(), throwsA(isA<InvalidArgumentsException>()));
    });

    test('maps a missing plugin to NativeBridgeUnavailableException', () async {
      // No handler registered: the channel throws MissingPluginException.
      expect(format(), throwsA(isA<NativeBridgeUnavailableException>()));
    });

    test('rejects bad arguments before calling native', () async {
      mock((_) async => {'status': 'ok', 'text': 'x'});
      expect(
        service.formatMessage(
            text: '', cloudModel: 'm', inferenceMode: 'PREFER_ON_DEVICE'),
        throwsA(isA<InvalidArgumentsException>()),
      );
      expect(
        service.formatMessage(
            text: 'a', cloudModel: 'm', inferenceMode: 'PREFER_ON_DEVICE'),
        throwsA(isA<InvalidArgumentsException>()),
      );
      expect(calls, isEmpty);
    });
  });

  group('setGestureExclusionRects', () {
    test('sends rounded rects', () async {
      mock((_) async => null);
      await service
          .setGestureExclusionRects([const Rect.fromLTRB(0, 0, 10.4, 20.6)]);
      expect(calls.single.method, kCmdSetGestureExclusionRects);
      expect(calls.single.arguments, {
        'rects': [
          {'left': 0, 'top': 0, 'right': 10, 'bottom': 21}
        ]
      });
    });

    test('fails soft when the bridge is missing', () async {
      await service
          .setGestureExclusionRects([const Rect.fromLTRB(0, 0, 10, 10)]);
    }); // Requirement 8.3

    test('fails soft on a platform error', () async {
      mock((_) async => throw PlatformException(code: 'boom'));
      await service
          .setGestureExclusionRects([const Rect.fromLTRB(0, 0, 10, 10)]);
    });

    test('still throws for an invalid rect', () {
      expect(
        service.setGestureExclusionRects([const Rect.fromLTRB(5, 5, 5, 9)]),
        throwsA(isA<InvalidArgumentsException>()),
      );
    });
  });
}
