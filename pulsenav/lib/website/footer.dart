import 'package:material_ui/material_ui.dart';

import '../core/legal_urls.dart';
import '../ui/app_spacing.dart';
import 'external_link.dart';

/// Footer shown on every page: exactly the two legal links (requirement 21.9).
class FooterLinks extends StatelessWidget {
  const FooterLinks({super.key});

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      children: [
        ExternalLink(label: 'Privacy policy', url: LegalUrls.privacyPolicy),
        ExternalLink(label: 'Terms and conditions', url: LegalUrls.terms),
      ],
    );
  }
}
