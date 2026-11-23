import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/providers/ai_reader_provider.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/widgets/ai_distillation_card.dart';

import '../support/fakes.dart';

class _LowBridge extends FakeNativeBridge {
  @override
  Future<Map<String, dynamic>> runSmartGlance({
    required bool useCloudFallback,
    required int maxWords,
    bool deepVerify = false,
    String? cloudModel,
    String? inferenceMode,
    String? inferenceModeOverride,
  }) async =>
      {'distilledText': 'EXIT', 'confidence': 0.1};
}

void main() {
  testWidgets('low confidence shows message, warning icon and live region',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(ProviderScope(
      overrides: fakeOverrides(bridge: _LowBridge()),
      child: MaterialApp(
        theme: AppTheme.build(AppThemeMode.light),
        home: const Scaffold(body: SingleChildScrollView(child: AiDistillationCard())),
      ),
    ));
    final c = ProviderScope.containerOf(tester.element(find.byType(AiDistillationCard)));
    await tester.runAsync(() => c.read(aiReaderProvider.notifier).runSmartGlance());
    await tester.pump();

    expect(find.text('Could not read. Try Deep Verify'), findsOneWidget);
    expect(find.byIcon(Icons.warning), findsOneWidget);
    expect(find.text('EXIT'), findsNothing);
    final node = tester.getSemantics(find.bySemanticsLabel('Could not read. Try Deep Verify'));
    expect(node.flagsCollection.isLiveRegion, isTrue);
    handle.dispose();
  });
}
