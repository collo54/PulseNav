import '../datamodels/tactile_preferences.dart';

enum MorseSegmentKind { on, off }

class MorseSegment {
  final MorseSegmentKind kind;
  final int ms;
  final int amplitude; // 0 for off

  const MorseSegment(this.kind, this.ms, this.amplitude);

  @override
  bool operator ==(Object other) =>
      other is MorseSegment &&
      other.kind == kind &&
      other.ms == ms &&
      other.amplitude == amplitude;

  @override
  int get hashCode => Object.hash(kind, ms, amplitude);

  @override
  String toString() => 'MorseSegment(${kind.name}, $ms, $amplitude)';
}

class MorseTiming {
  final int unitMs; // T, 60..250
  final double intraCharGapMultiplier;
  final double interLetterGapMultiplier; // 3.0..6.0
  final double wordGapMultiplier; // 7.0..10.0
  final int dotAmplitude;
  final int dashAmplitude;
  final bool wordBoundaryThudEnabled;

  const MorseTiming({
    this.unitMs = 250,
    this.intraCharGapMultiplier = 1.0,
    this.interLetterGapMultiplier = 6.0,
    this.wordGapMultiplier = 7.0,
    this.dotAmplitude = 220,
    this.dashAmplitude = 255,
    this.wordBoundaryThudEnabled = true,
  });

  factory MorseTiming.fromPreferences(TactilePreferences p) => MorseTiming(
        unitMs: p.morseUnitMs,
        intraCharGapMultiplier: p.intraCharGapMultiplier,
        interLetterGapMultiplier: p.interLetterGapMultiplier,
        wordGapMultiplier: p.wordGapMultiplier,
        dotAmplitude: p.dotAmplitude,
        dashAmplitude: p.dashAmplitude,
        wordBoundaryThudEnabled: p.wordBoundaryThudEnabled,
      );
}

class MorseCodec {
  MorseCodec._();

  static const int thudMs = 30;
  static const int thudAmplitude = 70;

  static const Map<String, String> table = {
    'A': '.-',
    'B': '-...',
    'C': '-.-.',
    'D': '-..',
    'E': '.',
    'F': '..-.',
    'G': '--.',
    'H': '....',
    'I': '..',
    'J': '.---',
    'K': '-.-',
    'L': '.-..',
    'M': '--',
    'N': '-.',
    'O': '---',
    'P': '.--.',
    'Q': '--.-',
    'R': '.-.',
    'S': '...',
    'T': '-',
    'U': '..-',
    'V': '...-',
    'W': '.--',
    'X': '-..-',
    'Y': '-.--',
    'Z': '--..',
    '0': '-----',
    '1': '.----',
    '2': '..---',
    '3': '...--',
    '4': '....-',
    '5': '.....',
    '6': '-....',
    '7': '--...',
    '8': '---..',
    '9': '----.',
    '.': '.-.-.-',
    ',': '--..--',
    '?': '..--..',
    '/': '-..-.',
    '-': '-....-',
  };

  static final Map<String, String> _reverse = {
    for (final e in table.entries) e.value: e.key,
  };

  static bool isSupported(String ch) => table.containsKey(ch.toUpperCase());

  /// Uppercases, treats unsupported characters as word boundaries and
  /// collapses repeated boundaries. "ab#cd" -> ["AB", "CD"].
  static List<String> normalizeToWords(String text) {
    final words = <String>[];
    final cur = StringBuffer();
    for (final rune in text.toUpperCase().runes) {
      final ch = String.fromCharCode(rune);
      if (table.containsKey(ch)) {
        cur.write(ch);
      } else if (cur.isNotEmpty) {
        words.add(cur.toString());
        cur.clear();
      }
    }
    if (cur.isNotEmpty) words.add(cur.toString());
    return words;
  }

  /// Letters separated by ' ', words by ' / '.
  static String toMorseString(String text) => normalizeToWords(text)
      .map((w) => w.split('').map((c) => table[c]!).join(' '))
      .join(' / ');

  static int _round(double v) => v.round(); // half away from zero

  static List<MorseSegment> buildSegments(String text, MorseTiming t) {
    final out = <MorseSegment>[];

    void off(int ms) {
      if (ms <= 0) return;
      if (out.isNotEmpty && out.last.kind == MorseSegmentKind.off) {
        final last = out.removeLast();
        out.add(MorseSegment(MorseSegmentKind.off, last.ms + ms, 0));
      } else {
        out.add(MorseSegment(MorseSegmentKind.off, ms, 0));
      }
    }

    void on(int ms, int amp) =>
        out.add(MorseSegment(MorseSegmentKind.on, ms, amp));

    final intra = _round(t.intraCharGapMultiplier * t.unitMs);
    final letterGap = _round(t.interLetterGapMultiplier * t.unitMs);
    final wordGap = _round(t.wordGapMultiplier * t.unitMs);

    final words = normalizeToWords(text);
    for (var w = 0; w < words.length; w++) {
      if (w > 0) {
        if (t.wordBoundaryThudEnabled) on(thudMs, thudAmplitude);
        off(wordGap);
      }
      final word = words[w];
      for (var i = 0; i < word.length; i++) {
        if (i > 0) off(letterGap);
        final code = table[word[i]]!;
        for (var s = 0; s < code.length; s++) {
          if (s > 0) off(intra);
          if (code[s] == '.') {
            on(t.unitMs, t.dotAmplitude);
          } else {
            on(3 * t.unitMs, t.dashAmplitude);
          }
        }
      }
    }
    return out;
  }

  /// Flat arrays for VibrationEffect.createWaveform. timings[0] is the
  /// initial off (0). Adjacent off segments are merged.
  static ({List<int> timings, List<int> amplitudes}) toWaveform(
      List<MorseSegment> s) {
    final timings = <int>[0];
    final amplitudes = <int>[0];
    for (final seg in s) {
      if (seg.kind == MorseSegmentKind.off && amplitudes.last == 0) {
        timings[timings.length - 1] += seg.ms;
      } else {
        timings.add(seg.ms);
        amplitudes.add(seg.kind == MorseSegmentKind.off ? 0 : seg.amplitude);
      }
    }
    return (timings: timings, amplitudes: amplitudes);
  }

  /// Inverse of [toMorseString]. Unknown letter codes are skipped.
  static String decode(String morseString) {
    final words = <String>[];
    for (final w in morseString.trim().split(' / ')) {
      final letters = w
          .split(' ')
          .where((c) => c.isNotEmpty)
          .map((c) => _reverse[c] ?? '')
          .join();
      if (letters.isNotEmpty) words.add(letters);
    }
    return words.join(' ');
  }
}
