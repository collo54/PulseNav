import 'package:flutter_test/flutter_test.dart';
import 'package:kiri_check/kiri_check.dart';
import 'package:pulsenav/core/morse_cheat_sheet.dart';
import 'package:pulsenav/core/morse_codec.dart';

void main() {
  final entries = MorseCheatSheet.entries();

  test('entries equal the codec table, each exactly once', () {
    expect(entries.map((e) => e.char).toSet(), MorseCodec.table.keys.toSet());
    expect(entries.length, MorseCodec.table.length);
    for (final e in entries) {
      expect(e.pattern, MorseCodec.toMorseString(e.char));
    }
  });

  test('sections come in the order Letters, Numbers, Symbols', () {
    final order = entries.map((e) => e.section.index).toList();
    expect(order, [...order]..sort());
    expect(entries.where((e) => e.section == CheatSheetSection.letters).length,
        26);
    expect(entries.where((e) => e.section == CheatSheetSection.numbers).length,
        10);
    expect(
        entries
            .where((e) => e.section == CheatSheetSection.symbols)
            .map((e) => e.char),
        containsAll(['.', ',', '?', '/', '-']));
  });

  test('symbol names and semantics labels', () {
    expect(MorseCheatSheet.symbolName('?'), 'Question mark');
    expect(MorseCheatSheet.symbolName('.'), 'Period');
    expect(MorseCheatSheet.symbolName('#'), '#');
    String label(String ch) => MorseCheatSheet.semanticsLabel(
        entries.firstWhere((e) => e.char == ch));
    expect(label('A'), 'A, dot dash');
    expect(label('?'), 'Question mark, dot dot dash dash dot dot');
  });

  test('empty and whitespace queries return all entries', () {
    expect(MorseCheatSheet.filter('').length, entries.length);
    expect(MorseCheatSheet.filter('   ').length, entries.length);
  });

  // Feature: pulsenav-tactile-reader, Property 44: Cheat sheet entries equal the codec table
  // **Validates: Requirements 10.39, 10.40, 10.44, 10.47**
  property('Property 44: cheat sheet entries equal the codec table', () {
    forAll(
      string(maxLength: 8),
      (query) {
        final all = MorseCheatSheet.entries();
        expect(all.map((e) => e.char).toSet(), MorseCodec.table.keys.toSet());
        expect(all.length, MorseCodec.table.length);
        for (final e in all) {
          expect(e.pattern, MorseCodec.toMorseString(e.char));
        }
        final order = all.map((e) => e.section.index).toList();
        expect(order, [...order]..sort());

        final q = query.trim().toLowerCase();
        final expected = [
          for (final e in all)
            if (q.isEmpty ||
                e.char.toLowerCase().contains(q) ||
                e.name.toLowerCase().contains(q))
              e.char,
        ];
        expect(MorseCheatSheet.filter(query).map((e) => e.char), expected);
      },
      maxExamples: 200,
    );
  });

  property('Property 44: filter by a symbol name or a character finds it', () {
    final all = MorseCheatSheet.entries();
    forAll(
      combine2(integer(min: 0, max: all.length - 1), boolean()),
      (v) {
        final e = all[v.$1];
        final q = v.$2 ? e.name.toUpperCase() : e.char.toLowerCase();
        expect(MorseCheatSheet.filter(q).map((x) => x.char), contains(e.char));
      },
      maxExamples: 100,
    );
  });
}
