// Validates: Requirements 21.12, 21.13, 21.14
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/ui/app_theme.dart';

import 'website_test_utils.dart';

void main() {
  for (final path in websitePaths) {
    for (final width in [360.0, 768.0, 1280.0]) {
      for (final scale in [1.0, 2.0]) {
        for (final mode in AppThemeMode.values) {
          testWidgets('$path at ${width}dp, x$scale, ${mode.name}: no overflow, '
              '48dp hit areas', (tester) async {
            await pumpWebsitePage(tester, path,
                width: width, textScale: scale, mode: mode);
            expect(tester.takeException(), isNull);
            for (final b in tester.widgetList(find.byType(TextButton))) {
              final size = tester.getSize(find.byWidget(b));
              expect(size.width, greaterThanOrEqualTo(48));
              expect(size.height, greaterThanOrEqualTo(48));
            }
          });
        }
      }
    }

    testWidgets('$path: every link and nav button is reachable by Tab',
        (tester) async {
      await pumpWebsitePage(tester, path, width: 1280);
      final total = find.byType(TextButton).evaluate().length;
      expect(total, greaterThan(0));
      final focused = <FocusNode>{};
      for (var i = 0; i < total + 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final f = FocusManager.instance.primaryFocus;
        if (f != null) focused.add(f);
      }
      expect(focused.length, greaterThanOrEqualTo(total));
    });
  }
}
