import 'package:flutter_test/flutter_test.dart'
    show expect, equals, isNull, isNotNull, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/incoming_message.dart';

Map<String, Object?> _map(
  String id,
  String pkg,
  String label,
  String sender,
  int at,
  bool unread,
  bool canReply,
) =>
    {
      'id': id,
      'appPackage': pkg,
      'appLabel': label,
      'sender': sender,
      'arrivedAtMs': at,
      'unread': unread,
      'canReply': canReply,
    };

void main() {
  // Feature: incoming-message-reader, Property 15: Incoming_Message round trip
  // **Validates: Requirements 14.11**
  property('valid maps parse and serialize back to an equal map', () {
    forAll(
      combine7(
        // Runes, not UTF-16 units: 32 runes is at most 64 units.
        string(minLength: 1, maxLength: 32),
        string(maxLength: 40),
        string(maxLength: 40),
        string(maxLength: 80),
        integer(min: 0, max: 1 << 40),
        boolean(),
        boolean(),
      ),
      (t) {
        final raw = _map(t.$1, t.$2, t.$3, t.$4, t.$5, t.$6, t.$7);
        final parsed = IncomingMessage.tryParse(raw);
        expect(parsed, isNotNull);
        expect(parsed!.toJson(), equals(raw));
        expect(IncomingMessage.tryParse(parsed.toJson()), equals(parsed));
      },
      maxExamples: 100,
    );
  });

  property('malformed maps return null and never throw', () {
    final base = _map('abc', 'com.x', 'X', 'Sam', 5, true, false);
    final keys = base.keys.toList();
    // mode: 0 remove key, 1 wrong type, 2 out-of-range (where applicable)
    forAll(
      combine2(
        integer(min: 0, max: keys.length - 1),
        integer(min: 0, max: 2),
      ),
      (t) {
        final key = keys[t.$1];
        final m = Map<String, Object?>.of(base);
        switch (t.$2) {
          case 0:
            m.remove(key);
            break;
          case 1:
            m[key] = base[key] is String ? 42 : 'wrong';
            break;
          default:
            if (key == 'id') {
              m[key] = t.$1 % 2 == 0 ? '' : 'x' * 65;
            } else if (key == 'arrivedAtMs') {
              m[key] = -1;
            } else {
              m[key] = null;
            }
        }
        IncomingMessage? result;
        try {
          result = IncomingMessage.tryParse(m);
        } catch (_) {
          expect(false, isTrue, reason: 'tryParse threw');
        }
        expect(result, isNull);
      },
      maxExamples: 100,
    );
  });

  property('non-map inputs return null', () {
    final inputs = <Object?>[
      null,
      42,
      'text',
      <Object?>[],
      <Object?, Object?>{},
      {1: 'a'},
      {'id': 'a', 'arrivedAtMs': 1.5},
    ];
    for (final i in inputs) {
      expect(IncomingMessage.tryParse(i), isNull);
    }
  });
}
