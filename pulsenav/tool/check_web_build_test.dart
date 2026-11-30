// Tests for tool/check_web_build.dart (requirement 22, criteria 15 and 17).
// Run from pulsenav/: flutter test tool/check_web_build_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'check_web_build.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('check_web_build_');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  File write(String rel, String text) {
    final f = File('${root.path}/$rel')..createSync(recursive: true);
    f.writeAsStringSync(text);
    return f;
  }

  test('clean build passes', () {
    write('index.html', '<html></html>');
    write('privacy/index.html', '<p>owner@example.com</p>');
    write('terms/index.html', '<p>Terms</p>');
    expect(checkWebBuild(root), isEmpty);
  });

  test('an .apk or .aab file fails and is named', () {
    write('index.html', '<html></html>');
    write('downloads/pulsenav.apk', 'x');
    write('bundle.AAB', 'x');
    final problems = checkWebBuild(root);
    expect(problems, hasLength(2));
    expect(problems.any((p) => p.contains('downloads/pulsenav.apk')), isTrue);
    expect(problems.any((p) => p.contains('bundle.AAB')), isTrue);
  });

  test('an owner placeholder under privacy or terms fails, naming file and token', () {
    write('privacy/index.html', '<p>[[OWNER: contact email]]</p>');
    write('terms/index.html', '<p>Law: [[OWNER: governing law]]</p>');
    final problems = checkWebBuild(root);
    expect(problems, hasLength(2));
    expect(
      problems.any((p) =>
          p.contains('privacy/index.html') &&
          p.contains('[[OWNER: contact email]]')),
      isTrue,
    );
    expect(
      problems.any((p) =>
          p.contains('terms/index.html') &&
          p.contains('[[OWNER: governing law]]')),
      isTrue,
    );
  });

  test('an owner placeholder outside privacy and terms is ignored', () {
    write('docs/notes.html', '[[OWNER: x]]');
    expect(checkWebBuild(root), isEmpty);
  });

  test('run returns 2 for a missing build, 1 for problems, 0 when clean', () {
    expect(run(['${root.path}/missing']), 2);
    write('privacy/index.html', '[[OWNER: x]]');
    expect(run([root.path]), 1);
    write('privacy/index.html', 'ok');
    expect(run([root.path]), 0);
  });
}
