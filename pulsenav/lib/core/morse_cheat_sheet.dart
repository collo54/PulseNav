import 'morse_codec.dart';

enum CheatSheetSection { letters, numbers, symbols }

class CheatSheetEntry {
  const CheatSheetEntry({
    required this.char,
    required this.section,
    required this.name,
    required this.pattern,
  });

  /// The supported character.
  final String char;
  final CheatSheetSection section;

  /// Display name: the symbol name for a symbol, otherwise the character.
  final String name;

  /// `MorseCodec.toMorseString(char)`.
  final String pattern;
}

/// Reference data for the Morse cheat sheet (requirements 10.39 to 10.47).
/// Generated from [MorseCodec.table]; there is no second table.
abstract final class MorseCheatSheet {
  static const Map<String, String> _symbolNames = {
    '.': 'Period',
    ',': 'Comma',
    '?': 'Question mark',
    '/': 'Slash',
    '-': 'Hyphen',
  };

  static CheatSheetSection _sectionOf(String ch) {
    final u = ch.codeUnitAt(0);
    if (u >= 0x41 && u <= 0x5A) return CheatSheetSection.letters;
    if (u >= 0x30 && u <= 0x39) return CheatSheetSection.numbers;
    return CheatSheetSection.symbols;
  }

  /// Display name of [char]: the name of a known symbol, otherwise [char].
  static String symbolName(String char) => _symbolNames[char] ?? char;

  /// Every codec character exactly once, ordered Letters, Numbers, Symbols
  /// (codec order inside a section).
  static List<CheatSheetEntry> entries() {
    final all = <CheatSheetEntry>[
      for (final ch in MorseCodec.table.keys)
        CheatSheetEntry(
          char: ch,
          section: _sectionOf(ch),
          name: _sectionOf(ch) == CheatSheetSection.symbols
              ? symbolName(ch)
              : ch,
          pattern: MorseCodec.toMorseString(ch),
        ),
    ];
    return [
      for (final s in CheatSheetSection.values)
        ...all.where((e) => e.section == s),
    ];
  }

  /// Entries whose lower-cased character or name contains the trimmed,
  /// lower-cased [query], in the original order. An empty query returns all.
  static List<CheatSheetEntry> filter(String query) {
    final q = query.trim().toLowerCase();
    final all = entries();
    if (q.isEmpty) return all;
    return [
      for (final e in all)
        if (e.char.toLowerCase().contains(q) || e.name.toLowerCase().contains(q))
          e,
    ];
  }

  /// Pattern in words for Semantics: ".-" becomes "dot dash".
  static String patternInWords(String pattern) => pattern
      .split('')
      .where((c) => c == '.' || c == '-')
      .map((c) => c == '.' ? 'dot' : 'dash')
      .join(' ');

  /// Semantics label: "A, dot dash" or "Question mark, dot dot dash dash dot dot".
  static String semanticsLabel(CheatSheetEntry e) {
    final words = patternInWords(e.pattern);
    return e.section == CheatSheetSection.symbols
        ? '${e.name}, $words'
        : '${e.char}, $words';
  }
}
