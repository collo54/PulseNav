import 'supported_characters.dart';

/// Precomposed Latin letters whose NFD form is a base letter plus combining
/// marks. Dart has no built-in normalizer, so this covers Latin-1 Supplement
/// and Latin Extended-A. Letters with no NFD decomposition (Ø, Æ, Ł, Đ, ß)
/// are intentionally absent.
const Map<String, String> _baseLetters = {
  'A': 'ÀÁÂÃÄÅĀĂĄǍ',
  'C': 'ÇĆĈĊČ',
  'D': 'Ď',
  'E': 'ÈÉÊËĒĔĖĘĚ',
  'G': 'ĜĞĠĢ',
  'H': 'Ĥ',
  'I': 'ÌÍÎÏĨĪĬĮİ',
  'J': 'Ĵ',
  'K': 'Ķ',
  'L': 'ĹĻĽ',
  'N': 'ÑŃŅŇ',
  'O': 'ÒÓÔÕÖŌŎŐǑ',
  'R': 'ŔŖŘ',
  'S': 'ŚŜŞŠ',
  'T': 'ŢŤ',
  'U': 'ÙÚÛÜŨŪŬŮŰŲǓ',
  'W': 'Ŵ',
  'Y': 'ÝŶŸ',
  'Z': 'ŹŻŽ',
};

final Map<String, String> _decomposition = () {
  final m = <String, String>{};
  _baseLetters.forEach((base, composed) {
    for (final rune in composed.runes) {
      final upper = String.fromCharCode(rune);
      m[upper] = base;
      m[upper.toLowerCase()] = base.toLowerCase();
    }
  });
  return m;
}();

bool _isCombiningMark(int rune) =>
    (rune >= 0x0300 && rune <= 0x036F) ||
    (rune >= 0x1AB0 && rune <= 0x1AFF) ||
    (rune >= 0x1DC0 && rune <= 0x1DFF) ||
    (rune >= 0x20D0 && rune <= 0x20FF) ||
    (rune >= 0xFE20 && rune <= 0xFE2F);

String _stripAccents(String raw) {
  final out = StringBuffer();
  for (final rune in raw.runes) {
    if (_isCombiningMark(rune)) continue;
    final ch = String.fromCharCode(rune);
    out.write(_decomposition[ch] ?? ch);
  }
  return out.toString();
}

/// Null means unusable (requirements 7.9-7.11).
abstract final class SummarySanitizer {
  static const int maxWords = 5;
  static const int maxLength = 40;

  /// The sanitizer rules of requirement 7.9 without the word and length
  /// limits. Returns an empty string when nothing supported remains.
  static String reduceToSupported(String raw) {
    final kept = dropUnsupportedCharacters(_stripAccents(raw).toUpperCase());
    return kept.split(' ').where((w) => w.isNotEmpty).join(' ');
  }

  static String? sanitize(String raw) {
    final upper = _stripAccents(raw).toUpperCase();
    final kept = dropUnsupportedCharacters(upper);
    final words = kept.split(' ').where((w) => w.isNotEmpty).toList();
    var s = words.take(maxWords).join(' ');
    if (s.length > maxLength) s = s.substring(0, maxLength);
    s = s.replaceAll(RegExp(r' +$'), '');
    return s.isEmpty ? null : s;
  }
}

/// Deterministic summary used when the model gives no usable text
/// (requirements 7.12-7.13).
abstract final class SummaryFallback {
  static const String emptyFallback = 'NEW MESSAGE';

  static String fallback(String body) =>
      SummarySanitizer.sanitize(body) ?? emptyFallback;
}
