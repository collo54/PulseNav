import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../ui/app_spacing.dart';

/// A keyboard-focusable link that opens [url] when the visitor activates it.
///
/// Nothing is requested until the visitor activates the link (requirement
/// 21.14). A [url] that is not a valid absolute URI does nothing.
class ExternalLink extends StatelessWidget {
  const ExternalLink({
    super.key,
    required this.label,
    required this.url,
    this.semanticsLabel,
  });

  final String label;
  final String url;
  final String? semanticsLabel;

  Future<void> _open() async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: TextButton(
        onPressed: _open,
        style: TextButton.styleFrom(
          minimumSize: const Size(AppSpacing.touchMin, AppSpacing.touchMin),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        child: Text(
          label,
          style: const TextStyle(decoration: TextDecoration.underline),
        ),
      ),
    );
  }
}
