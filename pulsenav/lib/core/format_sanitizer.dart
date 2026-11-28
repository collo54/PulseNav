import 'keyboard_character_list.dart';

/// Null means unusable (requirement 9.7).
abstract final class FormatSanitizer {
  static const int maxLength = 120;

  static final Set<String> _allowed = {
    ...KeyboardCharacterList.characters,
    ' ',
  };

  /// Applies the six ordered steps of requirement 9.6: uppercase, drop
  /// characters outside [KeyboardCharacterList.characters] and space,
  /// collapse space runs, trim, truncate to [maxLength], trim again.
  static String? sanitize(String raw) {
    final upper = raw.toUpperCase();

    final kept = StringBuffer();
    for (final rune in upper.runes) {
      final ch = String.fromCharCode(rune);
      if (_allowed.contains(ch)) kept.write(ch);
    }

    var s = kept.toString().replaceAll(RegExp(r' {2,}'), ' ');
    s = _trimSpaces(s);
    if (s.length > maxLength) s = s.substring(0, maxLength);
    s = _trimSpaces(s);

    return s.isEmpty ? null : s;
  }

  static String _trimSpaces(String s) {
    var start = 0;
    var end = s.length;
    while (start < end && s[start] == ' ') {
      start++;
    }
    while (end > start && s[end - 1] == ' ') {
      end--;
    }
    return s.substring(start, end);
  }
}
