// Validates: Requirements 22.16
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legal URLs are defined only in core/legal_urls.dart', () {
    final urls = [
      'https://pulse-nav.web.app/privacy',
      'https://pulse-nav.web.app/terms',
    ];
    final offenders = <String>[];
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue, reason: 'run from the pulsenav root');

    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      if (normalized.endsWith('lib/core/legal_urls.dart')) continue;
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final url in urls) {
          if (lines[i].contains(url)) {
            offenders.add('$normalized:${i + 1} contains $url');
          }
        }
      }
    }

    expect(offenders, isEmpty,
        reason: 'Use LegalUrls instead:\n${offenders.join('\n')}');
  });
}
