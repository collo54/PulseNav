import 'package:material_ui/material_ui.dart';

import '../page_scaffold.dart';

class HowItWorksPage extends StatelessWidget {
  const HowItWorksPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageScaffold(
      title: 'How it works',
      children: [
        Paragraph(
          'PulseNav first tries to analyze text on your phone.',
        ),
        Paragraph(
          'When the phone cannot do it and you have allowed it, PulseNav uses Google Gemini through Firebase AI Logic in the cloud.',
        ),
        Paragraph(
          'The result is short, and PulseNav delivers it as haptic patterns and International Morse Code.',
        ),
      ],
    );
  }
}
