// Validates: Requirements 21.9
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsenav/core/legal_urls.dart';
import 'package:pulsenav/website/external_link.dart';
import 'package:pulsenav/website/footer.dart';

import 'website_test_utils.dart';

void main() {
  for (final path in websitePaths) {
    testWidgets('footer on $path has exactly the two legal links',
        (tester) async {
      await pumpWebsitePage(tester, path);
      expect(find.byType(FooterLinks), findsOneWidget);
      final links = tester.widgetList<ExternalLink>(find.descendant(
          of: find.byType(FooterLinks), matching: find.byType(ExternalLink)));
      expect(links.map((l) => l.url).toList(),
          [LegalUrls.privacyPolicy, LegalUrls.terms]);
    });
  }
}
