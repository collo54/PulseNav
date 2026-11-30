// Validates: Requirements 21.16
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/website/page_scaffold.dart';

import 'website_test_utils.dart';

List<String> _sentences(String text) => text
    .split(RegExp(r'(?<=[.!?])\s+'))
    .map((s) => s.trim().replaceAll(RegExp(r'[.!?]+$'), ''))
    .where((s) => s.isNotEmpty)
    .toList();

void main() {
  final claims = File('test/website/claims.txt')
      .readAsLinesSync()
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toSet();

  for (final path in websitePaths) {
    testWidgets('every sentence on $path is a reviewed claim', (tester) async {
      await pumpWebsitePage(tester, path);
      final unlisted = <String>[];
      for (final p in tester.widgetList<Paragraph>(find.byType(Paragraph))) {
        for (final s in _sentences(p.text)) {
          if (!claims.contains(s)) unlisted.add(s);
        }
      }
      expect(unlisted, isEmpty,
          reason: 'Page $path has claims not in claims.txt: $unlisted');
    });
  }
}
