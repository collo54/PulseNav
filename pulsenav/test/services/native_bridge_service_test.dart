
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/app_constants.dart';
import 'package:pulsenav/core/app_exceptions.dart';
import 'package:pulsenav/datamodels/message_bridge_models.dart';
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

  group('message methods', () {
    Map<String, Object?> msg(String id) => {
          'id': id,
          'appPackage': 'com.example.chat',
          'appLabel': 'Chat',
          'sender': 'Ann',
          'arrivedAtMs': 5,
          'unread': true,
          'canReply': false,
        };

    test('getNotificationAccessState parses and rejects malformed', () async {
      mock((_) async => {'granted': true, 'connected': false});
      final s = await service.getNotificationAccessState();
      expect(s!.granted, isTrue);
      expect(s.connected, isFalse);
      expect(calls.single.method, kCmdGetNotificationAccessState);

      mock((_) async => {'granted': 'yes'});
      expect(await service.getNotificationAccessState(), isNull);
    });

    test('boolean commands return the native result, false on null', () async {
      mock((_) async => true);
      expect(await service.openNotificationAccessSettings(), isTrue);
      expect(await service.rebindListener(), isTrue);
      expect(await service.clearMessages(), isTrue);
      mock((_) async => null);
      expect(await service.openAppInfoSettings(), isFalse);
    });

    test('listMessages drops malformed entries', () async {
      mock((_) async => [msg('a'), {'id': 'bad'}, 'junk', msg('b')]);
      final list = await service.listMessages();
      expect(list.map((m) => m.id), ['a', 'b']);
      expect(calls.single.method, kCmdListMessages);
    });

    test('listMessages returns empty for a null or non-list reply', () async {
      mock((_) async => null);
      expect(await service.listMessages(), isEmpty);
    });

    test('getMessageText returns text, null for unknown or malformed',
        () async {
      mock((_) async => 'Hello');
      expect(await service.getMessageText('a'), 'Hello');
      expect(calls.single.arguments, {'id': 'a'});
      mock((_) async => null);
      expect(await service.getMessageText('a'), isNull);
      mock((_) async => 42);
      expect(await service.getMessageText('a'), isNull);
      mock((_) async => 'x' * (kMessageTextMaxLength + 1));
      expect(await service.getMessageText('a'), isNull);
    });

    test('markRead sends the id and returns the result', () async {
      mock((_) async => true);
      expect(await service.markRead('a'), isTrue);
      expect(calls.single.method, kCmdMarkRead);
      expect(calls.single.arguments, {'id': 'a'});
    });

    test('summarizeMessage parses a summary and tolerates unknown id',
        () async {
      mock((_) async => {'summary': 'HI', 'route': kRouteCloud});
      final s = await service.summarizeMessage(
          id: 'a', cloudModel: 'm', inferenceMode: 'PREFER_ON_DEVICE');
      expect(s!.summary, 'HI');
      expect(s.route, kRouteCloud);
      expect(calls.single.arguments,
          {'id': 'a', 'cloudModel': 'm', 'inferenceMode': 'PREFER_ON_DEVICE'});

      mock((_) async => {'summary': null});
      final none = await service.summarizeMessage(
          id: 'a', cloudModel: 'm', inferenceMode: 'PREFER_ON_DEVICE');
      expect(none!.summary, isNull);

      mock((_) async => {'summary': 5, 'route': 'nope'});
      expect(
          await service.summarizeMessage(
              id: 'a', cloudModel: 'm', inferenceMode: 'PREFER_ON_DEVICE'),
          isNull);
    });

    test('setAllowedApps sends entries and returns the result', () async {
      mock((_) async => true);
      final ok = await service.setAllowedApps(
          [const AllowedApp(package: 'com.a.b', label: 'A', enabled: true)]);
      expect(ok, isTrue);
      expect(calls.single.arguments, {
        'entries': [
          {'package': 'com.a.b', 'enabled': true}
        ]
      });
    });

    test('getAllowedApps drops malformed entries', () async {
      mock((_) async => [
            {'package': 'com.a.b', 'label': 'A', 'enabled': true},
            {'package': ''},
          ]);
      final apps = await service.getAllowedApps();
      expect(apps.single.package, 'com.a.b');
    });

    test('invalid arguments are rejected before calling native', () async {
      mock((_) async => true);
      expect(service.getMessageText(''), throwsA(isA<InvalidArgumentsException>()));
      expect(service.markRead('x' * 65),
          throwsA(isA<InvalidArgumentsException>()));
      expect(
          service.summarizeMessage(
              id: 'a', cloudModel: 'm', inferenceMode: 'BOGUS'),
          throwsA(isA<InvalidArgumentsException>()));
      expect(
          service.setAllowedApps([
            const AllowedApp(package: 'nodot', label: 'A', enabled: true)
          ]),
          throwsA(isA<InvalidArgumentsException>()));
      expect(
          service.setAllowedApps([
            const AllowedApp(package: 'com.a.b', label: 'A', enabled: true),
            const AllowedApp(package: 'COM.a.b', label: 'B', enabled: true),
          ]),
          throwsA(isA<InvalidArgumentsException>()));
      await Future<void>.delayed(Duration.zero);
      expect(calls, isEmpty);
    });

    test('maps invalid_arguments from native', () {
      mock((_) async => throw PlatformException(
          code: 'invalid_arguments', message: 'bad'));
      expect(service.listMessages(),
          throwsA(isA<InvalidArgumentsException>()));
    });

    test('maps other platform errors and a missing plugin', () {
      mock((_) async => throw PlatformException(code: 'boom'));
      expect(service.clearMessages(),
          throwsA(isA<NativeBridgeUnavailableException>()));
      messenger.setMockMethodCallHandler(channel, null);
      expect(service.listMessages(),
          throwsA(isA<NativeBridgeUnavailableException>()));
    });
  });

  group('messageEvents', () {
    const eventChannel = EventChannel(kTelemetryChannelName);

    tearDown(() => messenger.setMockStreamHandler(eventChannel, null));

    test('parses message events and drops other or malformed ones', () async {
      messenger.setMockStreamHandler(
        eventChannel,
        MockStreamHandler.inline(onListen: (_, sink) {
          sink.success({
            'type': kEventMessagePosted,
            'id': 'a',
            'appPackage': 'com.a.b',
            'canReply': true,
            'arrivedAtMs': 7,
          });
          sink.success({'type': 'frame'});
          sink.success({'type': kEventMessageRemoved}); // missing id
          sink.success({'type': kEventMessageRemoved, 'id': 'a'});
          sink.success({'type': kEventListenerState, 'connected': 'x'});
          sink.success({'type': kEventListenerState, 'connected': true});
          sink.endOfStream();
        }),
      );
      final svc = NativeBridgeService(
          commands: channel, telemetry: eventChannel);
      final events = await svc.messageEvents.toList();
      expect(events, const [
        MessagePosted(
            id: 'a', appPackage: 'com.a.b', canReply: true, arrivedAtMs: 7),
        MessageRemoved(id: 'a'),
        ListenerStateChanged(connected: true),
      ]);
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
