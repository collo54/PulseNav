import 'morse_codec.dart';

/// The 41 supported characters in fixed order (A-Z, 0-9, `. , ? / -`).
///
/// Built from [MorseCodec.table] keys, so a character missing from the codec
/// is dropped and trips the debug length assertion instead of silently
/// desyncing the keyboard from the Morse table.
abstract final class KeyboardCharacterList {
  static const int expectedLength = 41;

  static const List<String> _order = [
    'A', 'B', 'C', 'D', 'E', 'F', 'G', 'H', 'I', 'J', 'K', 'L', 'M', //
    'N', 'O', 'P', 'Q', 'R', 'S', 'T', 'U', 'V', 'W', 'X', 'Y', 'Z',
    '0', '1', '2', '3', '4', '5', '6', '7', '8', '9',
    '.', ',', '?', '/', '-',
  ];

  static final List<String> characters = _build();

  static List<String> _build() {
    final list = List<String>.unmodifiable(
      _order.where(MorseCodec.table.containsKey),
    );
    assert(
      list.length == expectedLength &&
          MorseCodec.table.length == expectedLength,
      'KeyboardCharacterList must hold exactly $expectedLength characters '
      'matching MorseCodec.table.',
    );
    return list;
  }
}
