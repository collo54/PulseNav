import 'package:material_ui/material_ui.dart';

import '../../core/legal_urls.dart';
import '../external_link.dart';
import '../page_scaffold.dart';

class PrivacySummaryPage extends StatelessWidget {
  const PrivacySummaryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageScaffold(
      title: 'Privacy summary',
      children: [
        Paragraph(
          'PulseNav sends message text to the cloud only when you turn on AI summaries and the phone cannot summarize it on the device.',
        ),
        Paragraph('PulseNav stores no message.'),
        Paragraph('Your contacts are processed on the phone only.'),
        Paragraph('The full documents are linked below.'),
        Wrap(
          children: [
            ExternalLink(
              label: 'Privacy policy',
              url: LegalUrls.privacyPolicy,
            ),
            ExternalLink(
              label: 'Terms and conditions',
              url: LegalUrls.terms,
            ),
          ],
        ),
      ],
    );
  }
}
