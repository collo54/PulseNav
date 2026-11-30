import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Feature: incoming-message-reader, Property 23: Bundled policy copy byte-identity
// **Validates: Requirements 23.6**
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final document in const ['privacy', 'terms']) {
    test('bundled $document asset equals the repository source bytes',
        () async {
      final path = 'web/$document/index.html';
      final bundled = (await rootBundle.load(path)).buffer.asUint8List();
      final source = await File(path).readAsBytes();
      expect(bundled, isNotEmpty);
      expect(bundled, orderedEquals(source));
    });
  }
}
