import 'package:material_ui/material_ui.dart';

import '../page_scaffold.dart';

class FeaturesPage extends StatelessWidget {
  const FeaturesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageScaffold(
      title: 'Features',
      children: [
        SectionHeading('Live Reader'),
        Paragraph(
          'The Live Reader finds the word under your fingertip in the camera view and delivers it as Morse code through vibration.',
        ),
        Paragraph(
          'Smart Glance reads the area around your fingertip.',
        ),
        Paragraph(
          'Deep Verify reads the full camera frame for dense documents such as prescriptions and receipts.',
        ),
        SectionHeading('Tactile Keyboard'),
        Paragraph(
          'The Tactile Keyboard lets you write a message by touch, without sound.',
        ),
        SectionHeading('Message Reader'),
        Paragraph(
          'The Message Reader reads incoming notifications from messaging apps that you allow.',
        ),
        Paragraph(
          'Each message is summarized in at most 5 words and delivered through vibration.',
        ),
        Paragraph(
          'You can reply to a message, or hand it off to your own messaging app, and you press send there.',
        ),
        SectionHeading('Contact page'),
        Paragraph(
          'The Contact page lets you pick who a message goes to, four contacts per page.',
        ),
      ],
    );
  }
}
