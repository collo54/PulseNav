// Validates: Requirements 15.9, 22.4, 22.5
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/message_disclosures.dart';

const _start = '<!-- data-safety-answers:start -->';
const _end = '<!-- data-safety-answers:end -->';

String _decodeEntities(String s) {
  const named = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
  };
  return s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);'), (m) {
    final e = m.group(1)!;
    if (e.startsWith('#x')) {
      return String.fromCharCode(int.parse(e.substring(2), radix: 16));
    }
    if (e.startsWith('#')) {
      return String.fromCharCode(int.parse(e.substring(1)));
    }
    return named[e] ?? m.group(0)!;
  });
}

String _normalize(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

String _pageText(String html) => _normalize(
    _decodeEntities(html.replaceAll(RegExp(r'<[^>]*>'), ' ')));

String _block(String source, String name) {
  final a = source.indexOf(_start);
  final b = source.indexOf(_end);
  expect(a, isNonNegative, reason: '$name has no start marker');
  expect(b, greaterThan(a), reason: '$name has no end marker after start');
  return _normalize(source.substring(a + _start.length, b));
}

File _find(List<String> candidates) =>
    candidates.map(File.new).firstWhere((f) => f.existsSync(),
        orElse: () => throw StateError('Not found: ${candidates.join(', ')}'));

void main() {
  late String html;
  late String doc;

  setUpAll(() {
    html = _find(['web/privacy/index.html']).readAsStringSync();
    doc = _find(['../docs/play-data-disclosure.md', 'docs/play-data-disclosure.md'])
        .readAsStringSync();
  });

  test('privacy page contains the Prominent_Disclosure character for character',
      () {
    expect(_pageText(html), contains(_normalize(ProminentDisclosure.text)));
  });

  test('privacy page contains the Contacts_Disclosure character for character',
      () {
    expect(_pageText(html), contains(_normalize(ContactsDisclosure.text)));
  });

  test('data-safety-answers block equals the one in play-data-disclosure.md',
      () {
    expect(_block(html, 'privacy page'), _block(doc, 'play-data-disclosure.md'));
  });
}
