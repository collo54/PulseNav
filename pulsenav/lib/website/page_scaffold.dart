import 'package:material_ui/material_ui.dart';

import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import 'footer.dart';

/// Route paths of the Project_Website.
abstract final class WebsiteRoutes {
  static const String home = '/';
  static const String features = '/features';
  static const String howItWorks = '/how-it-works';
  static const String privacySummary = '/privacy-summary';
  static const String download = '/download';
}

/// Common frame of every page: title, navigation, body and the footer.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.children,
  });

  final String title;
  final List<Widget> children;

  static const List<(String, String)> _nav = [
    ('Home', WebsiteRoutes.home),
    ('Features', WebsiteRoutes.features),
    ('How it works', WebsiteRoutes.howItWorks),
    ('Privacy summary', WebsiteRoutes.privacySummary),
    ('Download', WebsiteRoutes.download),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      for (final (label, route) in _nav)
                        Semantics(
                          button: true,
                          label: label,
                          excludeSemantics: true,
                          child: TextButton(
                            onPressed: () => Navigator.of(context)
                                .pushNamed(route),
                            child: Text(label),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Semantics(
                    header: true,
                    child: Text(title, style: AppTypography.heroReadout),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  ...children,
                  const SizedBox(height: AppSpacing.xl),
                  Divider(color: theme.dividerColor),
                  const FooterLinks(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One paragraph of page copy. Each sentence must be on `claims.txt`.
class Paragraph extends StatelessWidget {
  const Paragraph(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: Text(text, style: AppTypography.body.copyWith(fontSize: 17)),
      );
}

/// A section heading inside a page.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(
          top: AppSpacing.md,
          bottom: AppSpacing.xs,
        ),
        child: Semantics(
          header: true,
          child: Text(text, style: AppTypography.cardTitle),
        ),
      );
}
