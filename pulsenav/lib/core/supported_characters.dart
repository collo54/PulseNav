import 'keyboard_character_list.dart';

final Set<String> _allowed = {
  ...KeyboardCharacterList.characters,
  ' ',
};

/// Keeps only characters in [KeyboardCharacterList.characters] plus space.
/// Shared by FormatSanitizer and SummarySanitizer; not part of either's API.
String dropUnsupportedCharacters(String s) {
  final kept = StringBuffer();
  for (final rune in s.runes) {
    final ch = String.fromCharCode(rune);
    if (_allowed.contains(ch)) kept.write(ch);
  }
  return kept.toString();
}
