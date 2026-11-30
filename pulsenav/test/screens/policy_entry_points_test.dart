// Validates: Requirements 23.1, 23.2, 23.18
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/core/message_disclosures.dart';
import 'package:pulsenav/providers/keyboard_provider.dart';
import 'package:pulsenav/providers/message_consent_provider.dart';
import 'package:pulsenav/screens/calibration_screen.dart';
import 'package:pulsenav/ui/app_theme.dart';
import 'package:pulsenav/ui/haptics/tactile_control.dart';
import 'package:pulsenav/ui/screens/message_reader_screen.dart';
import 'package:pulsenav/ui/screens/notification_setup_screen.dart';
import 'package:pulsenav/ui/screens/policy_viewer_screen.dart';
import 'package:pulsenav/ui/widgets/accessible_control.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Transitive dependency used only to build the fake platform.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../support/fakes.dart';

/// Minimal fake web view platform: the entry points only need the viewer to
/// open. Unimplemented controller calls throw and the viewer already catches
/// them.
class _FakeController extends PlatformWebViewController {
  _FakeController(super.params) : super.implementation();

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
}

class _FakeWidget extends PlatformWebViewWidget {
  _FakeWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox();
}

class _FakePlatform extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(
          PlatformWebViewControllerCreationParams params) =>
      _FakeController(params);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
          PlatformWebViewWidgetCreationParams params) =>
      _FakeWidget(params);
}

class _PushCounter extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushes++;
  }
}

Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 30));
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .popUntil((r) => r.isFirst);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<_PushCounter> _pumpCalibration(
    WidgetTester tester, DateTime Function() clock) async {
  WebViewPlatform.instance = _FakePlatform();
  SharedPreferences.setMockInitialValues({});
  final store = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(360, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final observer = _PushCounter();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ...fakeOverrides(bridge: FakeNativeBridge()),
      messageConsentPrefsProvider.overrideWithValue(Future.value(store)),
      keyboardClockProvider.overrideWithValue(clock),
    ],
    child: MaterialApp(
      theme: AppTheme.build(AppThemeMode.light),
      navigatorObservers: [observer],
      home: const CalibrationScreen(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return observer;
}

Finder _control(String label) => find.widgetWithText(AccessibleControl, label);

void main() {
  group('Calibration "Privacy and terms" card', () {
    testWidgets('sits after the Messages card with two labelled 56 dp controls',
        (tester) async {
      await _pumpCalibration(tester, () => DateTime(2024));

      final messages = tester.getTopLeft(find.text('Messages')).dy;
      final card = tester.getTopLeft(find.text('Privacy and terms')).dy;
      expect(card, greaterThan(messages));
      expect(find.text('Open message reader'), findsOneWidget);
      expect(tester.getTopLeft(find.text('Open message reader')).dy,
          lessThan(card));

      final handle = tester.ensureSemantics();
      for (final label in ['Privacy policy', 'Terms and conditions']) {
        expect(_control(label), findsOneWidget);
        expect(tester.getSize(_control(label)).height,
            greaterThanOrEqualTo(56),
            reason: label);
        expect(tester.getSemantics(_control(label)).label, contains(label));
        // Privacy policy comes first within the card.
        expect(tester.getTopLeft(_control(label)).dy, greaterThan(card));
      }
      expect(tester.getTopLeft(_control('Privacy policy')).dy,
          lessThan(tester.getTopLeft(_control('Terms and conditions')).dy));
      handle.dispose();
      await _drain(tester);
    });

    testWidgets('card title is exposed as a header', (tester) async {
      await _pumpCalibration(tester, () => DateTime(2024));
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.text('Privacy and terms')),
        matchesSemantics(label: 'Privacy and terms', isHeader: true),
      );
      handle.dispose();
      await _drain(tester);
    });

    for (final entry in {
      'Privacy policy': 'Privacy Policy',
      'Terms and conditions': 'Terms and conditions',
    }.entries) {
      testWidgets('"${entry.key}" opens the matching viewer', (tester) async {
        await _pumpCalibration(tester, () => DateTime(2024));
        tester.widget<AccessibleControl>(_control(entry.key)).onPressed!();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(PolicyViewerScreen), findsOneWidget);
        expect(find.text(entry.value), findsWidgets);
        await _drain(tester);
      });
    }

    testWidgets('a second press within 500 ms pushes no second viewer',
        (tester) async {
      final observer = await _pumpCalibration(tester, () => DateTime(2024));
      final before = observer.pushes;
      final privacy = tester.widget<AccessibleControl>(_control('Privacy policy'));
      final terms =
          tester.widget<AccessibleControl>(_control('Terms and conditions'));
      privacy.onPressed!();
      privacy.onPressed!();
      terms.onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(observer.pushes - before, 1);
      expect(find.byType(PolicyViewerScreen), findsOneWidget);
      await _drain(tester);
    });

    testWidgets('a press is accepted again after the viewer closes',
        (tester) async {
      final observer = await _pumpCalibration(tester, () => DateTime(2024));
      final before = observer.pushes;
      tester.widget<AccessibleControl>(_control('Privacy policy')).onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PolicyViewerScreen), findsNothing);

      tester.widget<AccessibleControl>(_control('Terms and conditions')).onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(observer.pushes - before, 2);
      expect(find.byType(PolicyViewerScreen), findsOneWidget);
      await _drain(tester);
    });
  });

  group('Notification_Setup_Screen "Read the privacy policy"', () {
    Future<ProviderContainer> pumpSetup(WidgetTester tester) async {
      WebViewPlatform.instance = _FakePlatform();
      SharedPreferences.setMockInitialValues({});
      final store = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(360, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...fakeOverrides(bridge: FakeNativeBridge()),
          messageConsentPrefsProvider.overrideWithValue(Future.value(store)),
        ],
        child: MaterialApp(
          theme: AppTheme.build(AppThemeMode.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => NotificationSetupScreen(
                      readerBuilder: (_) => const MessageReaderScreen(),
                    ),
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      return ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    }

    Finder policyControl() => find
        .widgetWithText(TactileControl, NotificationSetupTexts.readPolicy)
        .first;

    testWidgets('sits right after the disclosure and before the consent choices',
        (tester) async {
      await pumpSetup(tester);
      final disclosure =
          tester.getBottomLeft(find.text(ProminentDisclosure.text)).dy;
      final policy = tester.getTopLeft(policyControl()).dy;
      final consent = tester
          .getTopLeft(find.widgetWithText(TactileControl, 'Use AI summaries'))
          .dy;
      expect(policy, greaterThan(disclosure));
      expect(policy, lessThan(consent));
      expect(tester.getSize(policyControl()).height, greaterThanOrEqualTo(56));

      final handle = tester.ensureSemantics();
      expect(tester.getSemantics(policyControl()).label,
          contains(NotificationSetupTexts.readPolicy));
      handle.dispose();
      await _drain(tester);
    });

    testWidgets('opens the viewer and leaves consent and screen state unchanged',
        (tester) async {
      final c = await pumpSetup(tester);
      await tester.tap(policyControl());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PolicyViewerScreen), findsOneWidget);
      expect(c.read(messageConsentProvider).summaryConsent,
          AiSummaryConsent.unanswered);

      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.byType(PolicyViewerScreen), findsNothing);
      expect(find.byType(NotificationSetupScreen), findsOneWidget);
      expect(find.byType(MessageReaderScreen), findsNothing);
      expect(c.read(messageConsentProvider).summaryConsent,
          AiSummaryConsent.unanswered);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(MessageConsentNotifier.consentKey), isNull);
      for (final label in ['Use AI summaries', 'Keep messages on this phone']) {
        expect(
            tester
                .widget<TactileControl>(
                    find.widgetWithText(TactileControl, label))
                .selected,
            isFalse,
            reason: label);
      }
      await _drain(tester);
    });

    testWidgets('a second press within 500 ms pushes one viewer',
        (tester) async {
      await pumpSetup(tester);
      final control = tester.widget<TactileControl>(policyControl());
      control.onPressed!();
      control.onPressed!();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PolicyViewerScreen), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(PolicyViewerScreen), findsNothing);
      await _drain(tester);
    });
  });
}
