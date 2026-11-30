import 'package:material_ui/material_ui.dart';

import 'page_scaffold.dart';
import 'pages/download_page.dart';
import 'pages/features_page.dart';
import 'pages/home_page.dart';
import 'pages/how_it_works_page.dart';
import 'pages/privacy_summary_page.dart';

/// Maps paths to pages. Any unknown path shows Home (requirement 21.15).
abstract final class WebsiteRouter {
  static Widget pageFor(String? path) => switch (path) {
        WebsiteRoutes.features => const FeaturesPage(),
        WebsiteRoutes.howItWorks => const HowItWorksPage(),
        WebsiteRoutes.privacySummary => const PrivacySummaryPage(),
        WebsiteRoutes.download => const DownloadPage(),
        _ => const HomePage(),
      };

  static Route<void> onGenerateRoute(RouteSettings settings) {
    return MaterialPageRoute<void>(
      settings: settings,
      builder: (_) => pageFor(settings.name),
    );
  }
}
