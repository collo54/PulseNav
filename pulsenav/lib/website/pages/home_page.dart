import 'package:material_ui/material_ui.dart';

import '../page_scaffold.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageScaffold(
      title: 'PulseNav',
      children: [
        Paragraph(
          'PulseNav is an Android app for Deafblind users who may not speak.',
        ),
        Paragraph('PulseNav uses no audio and no voice input.'),
        Paragraph(
          'PulseNav gives information through touch, with vibration patterns and Morse code.',
        ),
      ],
    );
  }
}
