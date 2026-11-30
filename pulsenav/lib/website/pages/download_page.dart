import 'package:material_ui/material_ui.dart';

import '../../core/download_urls.dart';
import '../external_link.dart';
import '../page_scaffold.dart';

class DownloadPage extends StatelessWidget {
  const DownloadPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageScaffold(
      title: 'Download',
      children: [
        Paragraph('The download is an external link and is not hosted on this site.'),
        ExternalLink(
          label: 'Download PulseNav',
          url: DownloadUrls.externalDownload,
          semanticsLabel: 'Download PulseNav, opens an external site',
        ),
        SectionHeading('Play Protect warning'),
        Paragraph(
          'Google Play Protect can show a warning when you install PulseNav from outside Google Play.',
        ),
        Paragraph(
          'PulseNav uses notification access, which Play Protect treats as higher risk.',
        ),
        SectionHeading('Allow restricted settings'),
        Paragraph(
          'On Android 13 and later, the Notification access switch can be greyed out after a sideloaded install.',
        ),
        Paragraph(
          'Open App info for PulseNav, tap the menu, and choose Allow restricted settings.',
        ),
      ],
    );
  }
}
