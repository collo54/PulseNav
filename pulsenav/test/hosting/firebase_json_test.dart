// Hosting_Config checks (requirement 22, criteria 10, 11, 14, 15).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _loadConfig() {
  final file = File('../firebase.json');
  expect(file.existsSync(), isTrue, reason: 'run tests from pulsenav/');
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

void main() {
  late Map<String, dynamic> config;
  late Map<String, dynamic> hosting;

  setUpAll(() {
    config = _loadConfig();
    hosting = config['hosting'] as Map<String, dynamic>;
  });

  test('public, cleanUrls, trailingSlash and ignore', () {
    expect(hosting['public'], 'pulsenav/build/web');
    expect(hosting['cleanUrls'], isTrue);
    expect(hosting['trailingSlash'], isFalse);
    expect(
      hosting['ignore'],
      containsAll(['firebase.json', '**/.*', '**/node_modules/**']),
    );
  });

  test('existing firestore, remoteconfig and auth sections are present', () {
    expect(config['firestore'], isA<Map>());
    expect(config['remoteconfig'], isA<Map>());
    expect(config['auth'], isA<Map>());
  });

  test('no rewrite sends /privacy or /terms to /index.html', () {
    final rewrites = (hosting['rewrites'] as List? ?? const [])
        .cast<Map<String, dynamic>>();
    for (final r in rewrites) {
      final source = r['source'] as String;
      // A rewrite that names a policy path would shadow the static page.
      expect(source.contains('privacy'), isFalse, reason: 'rewrite $source');
      expect(source.contains('terms'), isFalse, reason: 'rewrite $source');
      // Firebase applies rewrites only when no file matches, so only the
      // catch-all may reach /index.html, and the policy files must exist.
      if (r['destination'] == '/index.html') {
        expect(source, '**', reason: 'unexpected rewrite source $source');
      }
    }
  });

  test('no predeploy hook', () {
    expect(hosting.containsKey('predeploy'), isFalse);
    expect(jsonEncode(config).contains('predeploy'), isFalse);
  });

  test('policy files exist under build/web when a build exists', () {
    final build = Directory('build/web');
    if (!build.existsSync()) {
      markTestSkipped('build/web does not exist');
      return;
    }
    expect(File('build/web/privacy/index.html').existsSync(), isTrue);
    expect(File('build/web/terms/index.html').existsSync(), isTrue);
  });
}
