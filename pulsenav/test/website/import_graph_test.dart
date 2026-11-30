import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Feature: incoming-message-reader, Property 21: Web entry point import graph
/// exclusion.
///
/// **Validates: Requirements 21.2**
final _forbidden = RegExp(
  r'native_bridge_service|firebase_|cloud_firestore|package:camera|dart:io|'
  r'webview_flutter|lib/services/|(^|/)services/',
);

final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+([^;]*);''',
  multiLine: true,
);
final _uriPattern = RegExp(r'''['"]([^'"]+)['"]''');

/// Returns every URI string named by an import/export/part directive
/// (including conditional-import alternatives) in [source].
List<String> _directiveUris(String source) => [
  for (final m in _directive.allMatches(source))
    for (final u in _uriPattern.allMatches(m.group(1)!)) u.group(1)!,
];

void main() {
  test('lib/main_web.dart transitively imports no mobile-only module', () {
    final libDir = Directory('lib').absolute;
    final entry = File('lib/main_web.dart').absolute;
    expect(entry.existsSync(), isTrue);

    String norm(String p) => p.replaceAll('\\', '/');
    final visited = <String>{};
    final queue = <File>[entry];
    final violations = <String>[];

    while (queue.isNotEmpty) {
      final file = queue.removeLast();
      final path = norm(file.path);
      if (!visited.add(path)) continue;
      if (_forbidden.hasMatch(path)) {
        violations.add('path $path');
      }
      for (final uri in _directiveUris(file.readAsStringSync())) {
        if (_forbidden.hasMatch(uri)) {
          violations.add('$path imports "$uri"');
          continue;
        }
        File? target;
        if (uri.startsWith('package:pulsenav/')) {
          target = File(
            '${libDir.path}/${uri.substring('package:pulsenav/'.length)}',
          );
        } else if (!uri.contains(':')) {
          target = File.fromUri(file.uri.resolve(uri));
        }
        if (target != null) {
          if (!target.existsSync()) {
            violations.add('$path imports missing file "$uri"');
          } else {
            queue.add(target);
          }
        }
      }
    }

    expect(visited.length, greaterThan(5), reason: 'walker found the graph');
    expect(violations, isEmpty, reason: violations.join('\n'));
  });
}
