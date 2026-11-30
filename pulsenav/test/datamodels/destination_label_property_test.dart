import 'package:flutter_test/flutter_test.dart' show expect, equals, isTrue;
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/summary_sanitizer.dart';
import 'package:pulsenav/core/supported_characters.dart';
import 'package:pulsenav/datamodels/destination_option.dart';

Arbitrary<String> _fromAlphabet(String alphabet, int min, int max) =>
    list(
      constantFrom<String>(alphabet.runes.map(String.fromCharCode).toList()),
      minLength: min,
      maxLength: max,
    ).map((l) => l.join());

void main() {
  // Feature: incoming-message-reader, Property 19: Destination label composition.
  // Validates: Requirements 9.12
  final Arbitrary<String> names = oneOf([
    // Empty, short and over-length arbitrary names.
    constant(''),
    string(maxLength: 8),
    string(minLength: 13, maxLength: 60),
    // Latin names with accents, digits, punctuation and spaces.
    _fromAlphabet('abcXYZ 019.,éÉüñÅøß-', 0, 40),
    // Non-Latin scripts.
    _fromAlphabet('Ωαβγ你好世界привет日本語한국어مرحبا', 0, 30),
  ]).map((v) => v as String);

  property('reply and message sender labels are letter + reduced name cut to 12',
      () {
    forAll(names, (name) {
      var expected = SummarySanitizer.reduceToSupported(name);
      if (expected.length > 12) expected = expected.substring(0, 12);

      final reply = DestinationLabel.build(
        DestinationOptionKind.reply,
        senderName: name,
      );
      final sender = DestinationLabel.build(
        DestinationOptionKind.messageSender,
        senderName: name,
      );
      expect(reply, equals('R$expected'));
      expect(sender, equals('M$expected'));
      expect(reply.length <= 13, isTrue);
      // Every character after the letter is supported.
      expect(dropUnsupportedCharacters(reply.substring(1)),
          equals(reply.substring(1)));
    }, maxExamples: 200);
  });

  property('contact and share labels are the option letter alone', () {
    forAll(names, (name) {
      expect(
        DestinationLabel.build(DestinationOptionKind.contact, senderName: name),
        equals('C'),
      );
      expect(
        DestinationLabel.build(DestinationOptionKind.share, senderName: name),
        equals('S'),
      );
    }, maxExamples: 100);
  });

  property('a missing or unsupported-only sender name leaves only the letter',
      () {
    expect(DestinationLabel.build(DestinationOptionKind.reply), equals('R'));
    expect(
      DestinationLabel.build(DestinationOptionKind.messageSender,
          senderName: '你好'),
      equals('M'),
    );
  });
}
