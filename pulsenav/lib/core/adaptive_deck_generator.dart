import 'dart:math';

import '../datamodels/morse_learning_profile.dart';
import '../datamodels/practice_deck.dart';
import 'app_exceptions.dart';

/// Options for [AdaptiveDeckGenerator.generate]. Out-of-range values are
/// clamped by the generator.
class AdaptiveDeckOptions {
  static const int minDeckSize = 1, maxDeckSize = 20;
  static const int minWordLength = 2, maxMaxWordLength = 3;

  final int deckSize; // 1..20, default 10
  final int maxWordLength; // 2..3, default 3
  final int topLetters; // default 3
  final int topPairs; // default 3

  const AdaptiveDeckOptions({
    this.deckSize = 10,
    this.maxWordLength = 3,
    this.topLetters = 3,
    this.topPairs = 3,
  });
}

class AdaptiveDeckResult {
  final PracticeDeck deck; // id 'adaptive_current', sourceType aiAdaptive
  final List<String> focusLetters; // <= topLetters
  final List<(String, String)> focusPairs; // <= topPairs

  const AdaptiveDeckResult({
    required this.deck,
    required this.focusLetters,
    required this.focusPairs,
  });
}

/// Builds confusion-targeted practice decks on device. Pure Dart. The output
/// is deterministic for a given profile, options and [Random] seed.
class AdaptiveDeckGenerator {
  static const String deckId = 'adaptive_current';
  static const String deckTitle = 'Adaptive Practice';

  /// Small built-in list of 2 and 3 letter words (A-Z only).
  static const List<String> wordList = [
    'AT', 'AN', 'AS', 'AM', 'AD', 'AH', 'AX', 'AI', 'AB', 'BE', 'BY', 'DO',
    'GO', 'HE', 'HI', 'IF', 'IN', 'IS', 'IT', 'JO', 'LO', 'ME', 'MY', 'NO',
    'OF', 'OH', 'ON', 'OR', 'OX', 'PI', 'SO', 'TO', 'UP', 'US', 'WE', 'YE',
    'ACT', 'AID', 'AIM', 'AIR', 'ALL', 'AND', 'ANT', 'ARE', 'ARM', 'ART',
    'ASK', 'ATE', 'BAG', 'BAT', 'BED', 'BIG', 'BIT', 'BOX', 'BUS', 'BUT',
    'CAB', 'CAN', 'CAP', 'CAR', 'CAT', 'COT', 'CUP', 'CUT', 'DAD', 'DAY',
    'DIG', 'DOG', 'DOT', 'EAR', 'EAT', 'EGG', 'END', 'EYE', 'FAN', 'FAR',
    'FAT', 'FIG', 'FIN', 'FIT', 'FIX', 'FOX', 'FUN', 'GAS', 'GET', 'GOT',
    'GUM', 'GUN', 'HAT', 'HEN', 'HIT', 'HOT', 'HUG', 'ICE', 'INK', 'JAM',
    'JAR', 'JET', 'JOB', 'JOG', 'JUG', 'KEY', 'KID', 'KIT', 'LAP', 'LEG',
    'LET', 'LID', 'LIP', 'LOG', 'LOT', 'MAD', 'MAN', 'MAP', 'MAT', 'MET',
    'MIX', 'MOM', 'MUD', 'MUG', 'NAP', 'NET', 'NOT', 'NUT', 'OAK', 'OIL',
    'OLD', 'ONE', 'OUR', 'OUT', 'OWL', 'PAN', 'PEN', 'PET', 'PIG', 'PIN',
    'POT', 'RAG', 'RAN', 'RAT', 'RED', 'RIB', 'RID', 'RUG', 'RUN', 'SAD',
    'SAT', 'SAW', 'SEA', 'SET', 'SIT', 'SIX', 'SKI', 'SKY', 'SUN', 'TAG',
    'TAN', 'TAP', 'TEA', 'TEN', 'THE', 'TIN', 'TIP', 'TOE', 'TOP', 'TOY',
    'URN', 'USE', 'VAN', 'VET', 'WAS', 'WAX', 'WEB', 'WET', 'WIG', 'WIN',
    'YAK', 'YES', 'YET', 'ZIP', 'ZOO',
  ];

  final Random _random;

  AdaptiveDeckGenerator({Random? random}) : _random = random ?? Random();

  /// Generates a deck from the local [profile]. Throws
  /// [AdaptiveDeckException] when fewer than 2 distinct unlocked letters exist.
  AdaptiveDeckResult generate(
    MorseLearningProfile profile,
    AdaptiveDeckOptions opts,
    DateTime now,
  ) {
    final unlocked = _normalizeUnlocked(profile.unlockedLetters);
    if (unlocked.length < 2) {
      throw const AdaptiveDeckException(
          'At least 2 unlocked letters are needed for an adaptive deck');
    }
    final unlockedSet = unlocked.toSet();
    final deckSize = opts.deckSize
        .clamp(AdaptiveDeckOptions.minDeckSize, AdaptiveDeckOptions.maxDeckSize);
    final maxLen = opts.maxWordLength.clamp(
        AdaptiveDeckOptions.minWordLength, AdaptiveDeckOptions.maxMaxWordLength);
    final topLetters = max(0, opts.topLetters);
    final topPairs = max(0, opts.topPairs);

    final focusLetters = _topErrorLetters(profile, unlocked, topLetters);
    final focusPairs = _topPairs(profile, unlockedSet, topPairs);

    // Letter weights: confused-pair letters count most, then error letters.
    final weight = {for (final l in unlocked) l: 1.0};
    for (final l in focusLetters) {
      weight[l] = weight[l]! + 2;
    }
    for (final (a, b) in focusPairs) {
      weight[a] = weight[a]! + 3;
      weight[b] = weight[b]! + 3;
    }

    final candidates = <String>[
      for (final w in wordList)
        if (w.length >= 2 &&
            w.length <= maxLen &&
            w.split('').every(unlockedSet.contains))
          w,
    ];

    final prompts = <String>[];
    final used = <String>{};

    // Static words first, sampled without replacement by weight.
    final pool = List<String>.of(candidates);
    while (prompts.length < deckSize && pool.isNotEmpty) {
      final i = _pickIndex(pool.map((w) => _wordWeight(w, weight)).toList());
      final w = pool.removeAt(i);
      prompts.add(w);
      used.add(w);
    }

    // Pseudo-words fill the rest. Retry to avoid repeats, then allow them.
    while (prompts.length < deckSize) {
      String? word;
      for (var attempt = 0; attempt < 20; attempt++) {
        final len = 2 + _random.nextInt(maxLen - 1);
        final sb = StringBuffer();
        for (var k = 0; k < len; k++) {
          sb.write(unlocked[_pickIndex([for (final l in unlocked) weight[l]!])]);
        }
        word = sb.toString();
        if (!used.contains(word)) break;
      }
      prompts.add(word!);
      used.add(word);
    }

    // Shuffle so static and pseudo words are mixed (deterministic per seed).
    prompts.shuffle(_random);

    final target = <String>[];
    for (final l in focusLetters) {
      if (!target.contains(l)) target.add(l);
    }
    for (final (a, b) in focusPairs) {
      if (!target.contains(a)) target.add(a);
      if (!target.contains(b)) target.add(b);
    }

    final deck = PracticeDeck(
      id: deckId,
      title: deckTitle,
      description: 'Practice built from your recent mistakes.',
      prompts: List.unmodifiable(prompts),
      targetLetters: List.unmodifiable(target),
      sourceType: DeckSourceType.aiAdaptive,
      updatedAt: now.toUtc(),
    );
    return AdaptiveDeckResult(
      deck: deck,
      focusLetters: List.unmodifiable(focusLetters),
      focusPairs: List.unmodifiable(focusPairs),
    );
  }

  static final RegExp _valid = RegExp(r'^[A-Z0-9]$');

  static List<String> _normalizeUnlocked(List<String> raw) {
    final out = <String>[];
    for (final l in raw) {
      final u = l.toUpperCase();
      if (_valid.hasMatch(u) && !out.contains(u)) out.add(u);
    }
    return out;
  }

  static List<String> _topErrorLetters(
      MorseLearningProfile p, List<String> unlocked, int n) {
    final rates = <String, double>{};
    for (final l in unlocked) {
      final s = p.letterStats[l];
      if (s == null || s.attempts <= 0) continue;
      final rate = 1 - s.correct / s.attempts;
      if (rate > 0) rates[l] = rate;
    }
    final keys = rates.keys.toList()
      ..sort((a, b) {
        final c = rates[b]!.compareTo(rates[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    return keys.take(n).toList();
  }

  static List<(String, String)> _topPairs(
      MorseLearningProfile p, Set<String> unlocked, int n) {
    final counts = <(String, String), int>{};
    p.confusionMatrix.forEach((e, row) {
      final expected = e.toUpperCase();
      if (!unlocked.contains(expected)) return;
      row.forEach((r, count) {
        final responded = r.toUpperCase();
        if (responded == expected || !unlocked.contains(responded)) return;
        if (count < 1) return;
        final key = (expected, responded);
        counts[key] = (counts[key] ?? 0) + count;
      });
    });
    final keys = counts.keys.toList()
      ..sort((a, b) {
        final c = counts[b]!.compareTo(counts[a]!);
        if (c != 0) return c;
        final d = a.$1.compareTo(b.$1);
        return d != 0 ? d : a.$2.compareTo(b.$2);
      });
    return keys.take(n).toList();
  }

  static double _wordWeight(String w, Map<String, double> weight) {
    var total = 0.0;
    for (final c in w.split('')) {
      total += weight[c] ?? 1.0;
    }
    return total;
  }

  int _pickIndex(List<double> weights) {
    final total = weights.fold<double>(0, (a, b) => a + b);
    var r = _random.nextDouble() * total;
    for (var i = 0; i < weights.length; i++) {
      r -= weights[i];
      if (r < 0) return i;
    }
    return weights.length - 1;
  }
}
