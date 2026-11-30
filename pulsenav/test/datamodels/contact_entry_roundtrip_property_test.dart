import 'package:flutter_test/flutter_test.dart' show expect, equals, isNotNull;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/datamodels/contact_entry.dart';

void main() {
  // Feature: incoming-message-reader, Property 16: Contact page round trip.
  // Validates: Requirements 12.32
  property('parse then serialize a listContactPage result gives equal maps', () {
    final entryMap = combine3(
      // Tokens are opaque ASCII identifiers; length is checked in UTF-16 units.
      string(
        minLength: 1,
        maxLength: 64,
        characterSet: CharacterSet.alphanum(CharacterEncoding.ascii),
      ),
      string(maxLength: 40),
      string(maxLength: 20),
    ).map((t) => <String, dynamic>{
          'token': t.$1,
          'displayName': t.$2,
          'label': t.$3,
        });

    forAll(
      list(entryMap, maxLength: 20),
      (maps) {
        final parsed = maps.map(ContactEntry.tryParse).toList();
        for (final p in parsed) {
          expect(p, isNotNull);
        }
        final back = parsed.map((e) => e!.toJson()).toList();
        expect(back, equals(maps));
        // Models also survive a second parse.
        expect(back.map(ContactEntry.tryParse).toList(), equals(parsed));
      },
      maxExamples: 100,
    );
  });

  property('malformed maps return null and never throw', () {
    forAll(
      combine2(string(maxLength: 80), integer()),
      (pair) {
        final (s, n) = pair;
        expect(ContactEntry.tryParse({'token': '', 'displayName': s, 'label': s}), equals(null));
        expect(ContactEntry.tryParse({'token': 'a' * 65, 'displayName': s, 'label': s}), equals(null));
        expect(ContactEntry.tryParse({'token': 't', 'displayName': n, 'label': s}), equals(null));
        expect(ContactEntry.tryParse({'token': 't', 'displayName': s}), equals(null));
        expect(ContactEntry.tryParse(n), equals(null));
      },
      maxExamples: 100,
    );
  });
}
