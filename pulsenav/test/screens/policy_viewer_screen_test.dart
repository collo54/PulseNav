
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulsenav/providers/telemetry_provider.dart';
import 'package:pulsenav/ui/screens/policy_viewer_screen.dart';
import 'package:webview_flutter/webview_flutter.dart';
// Transitive dependency used only to build the fake platform.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

/// Widget tests for PolicyViewerScreen (requirement 23.5, 23.7, 23.10,
/// 23.12, 23.19) using a fake WebViewPlatform.

class _FakeController extends PlatformWebViewController {
  _FakeController(super.params) : super.implementation();

  final List<String> loadedRequests = [];
  final List<String> loadedAssets = [];
  final List<String> calls = [];
  JavaScriptMode? jsMode;
  bool failAsset = false;
  bool failRequest = false;
  int clearLocalStorageCount = 0;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {
    jsMode = javaScriptMode;
    calls.add('js');
  }

  @override
  Future<void> setPlatformNavigationDelegate(
      PlatformNavigationDelegate handler) async {
    delegate = handler as _FakeDelegate;
    calls.add('delegate');
  }

  late _FakeDelegate delegate;

  @override
  Future<void> clearLocalStorage() async {
    clearLocalStorageCount++;
    calls.add('clearStorage');
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    calls.add('loadRequest');
    if (failRequest) throw Exception('load failed');
    loadedRequests.add(params.uri.toString());
  }

  @override
  Future<void> loadFlutterAsset(String key) async {
    calls.add('loadAsset');
    if (failAsset) throw Exception('asset failed');
    loadedAssets.add(key);
  }
}

class _FakeDelegate extends PlatformNavigationDelegate {
  _FakeDelegate(super.params) : super.implementation();

  NavigationRequestCallback? onNavigationRequest;
  PageEventCallback? onPageStarted;
  PageEventCallback? onPageFinished;
  WebResourceErrorCallback? onWebResourceError;

  @override
  Future<void> setOnNavigationRequest(
      NavigationRequestCallback cb) async => onNavigationRequest = cb;
  @override
  Future<void> setOnPageStarted(PageEventCallback cb) async =>
      onPageStarted = cb;
  @override
  Future<void> setOnPageFinished(PageEventCallback cb) async =>
      onPageFinished = cb;
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback cb) async =>
      onWebResourceError = cb;
  @override
  Future<void> setOnProgress(ProgressCallback cb) async {}
  @override
  Future<void> setOnUrlChange(UrlChangeCallback cb) async {}
}

class _FakeWidget extends PlatformWebViewWidget {
  _FakeWidget(super.params) : super.implementation();
  @override
  Widget build(BuildContext context) => const SizedBox(key: Key('fake-web'));
}

class _FakeCookies extends PlatformWebViewCookieManager {
  _FakeCookies(super.params) : super.implementation();
  static int clears = 0;
  @override
  Future<bool> clearCookies() async {
    clears++;
    return true;
  }
}

class _FakePlatform extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(
          PlatformWebViewControllerCreationParams params) =>
      _FakeController(params);
  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
          PlatformNavigationDelegateCreationParams params) =>
      _FakeDelegate(params);
  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
          PlatformWebViewWidgetCreationParams params) =>
      _FakeWidget(params);
  @override
  PlatformWebViewCookieManager createPlatformCookieManager(
          PlatformWebViewCookieManagerCreationParams params) =>
      _FakeCookies(params);
}

class _Harness {
  _Harness(this.controller, this.announcements);
  final _FakeController controller;
  final List<String> announcements;
  _FakeDelegate get delegate => controller.delegate;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  bool offline = false,
  bool failAsset = false,
  bool failRequest = false,
  PolicyDocument document = PolicyDocument.privacy,
  bool wrapInNavigator = false,
}) async {
  final announcements = <String>[];
  tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<dynamic>(
    SystemChannels.accessibility,
    (message) async {
      if (message is Map && message['data'] is Map) {
        final text = (message['data'] as Map)['message'];
        if (text is String) announcements.add(text);
      }
      return null;
    },
  );
  addTearDown(() => tester.binding.defaultBinaryMessenger
      .setMockDecodedMessageHandler<dynamic>(
          SystemChannels.accessibility, null));

  late _FakeController fake;
  final platform = _FakePlatform();
  WebViewPlatform.instance = platform;
  WebViewController factory() {
    final c = _FakeController(const PlatformWebViewControllerCreationParams())
      ..failAsset = failAsset
      ..failRequest = failRequest;
    fake = c;
    return WebViewController.fromPlatform(c);
  }

  final screen = ProviderScope(
    overrides: [
      connectivityCheckProvider.overrideWithValue(() async =>
          [offline ? ConnectivityResult.none : ConnectivityResult.wifi]),
    ],
    child: MaterialApp(
      home: wrapInNavigator
          ? Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PolicyViewerScreen(
                          document: document, controllerFactory: factory),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            )
          : PolicyViewerScreen(document: document, controllerFactory: factory),
    ),
  );
  await tester.pumpWidget(screen);
  if (wrapInNavigator) {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }
  await tester.pump();
  return _Harness(fake, announcements);
}

void main() {
  setUp(() {
    _FakeCookies.clears = 0;
  });

  testWidgets('disables JavaScript, clears web data first, loads hosted URL',
      (tester) async {
    final h = await _pump(tester);
    expect(h.controller.jsMode, JavaScriptMode.disabled);
    expect(h.controller.loadedRequests, ['https://pulse-nav.web.app/privacy']);
    expect(_FakeCookies.clears, greaterThanOrEqualTo(1));
    expect(h.controller.clearLocalStorageCount, greaterThanOrEqualTo(1));
    expect(h.controller.calls.indexOf('clearStorage'),
        lessThan(h.controller.calls.indexOf('loadRequest')));
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(h.announcements, contains('Privacy Policy'));
    // Unmount; dispose clears again and cancels the timer.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 9));
    expect(h.controller.loadedAssets, isEmpty);
  });

  testWidgets('terms document shows its title and URL', (tester) async {
    final h = await _pump(tester, document: PolicyDocument.terms);
    expect(find.text('Terms and conditions'), findsOneWidget);
    expect(h.controller.loadedRequests, ['https://pulse-nav.web.app/terms']);
  });

  testWidgets('8000 ms timeout loads the bundled copy once', (tester) async {
    final h = await _pump(tester);
    await tester.pump(const Duration(milliseconds: 7999));
    expect(h.controller.loadedAssets, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(h.controller.loadedAssets, ['web/privacy/index.html']);
    expect(h.announcements, contains('Showing offline copy'));
    await tester.pump(const Duration(seconds: 20));
    expect(h.controller.loadedAssets, hasLength(1));
  });

  testWidgets('onPageFinished before 8000 ms cancels the fallback',
      (tester) async {
    final h = await _pump(tester);
    h.delegate.onPageStarted?.call('https://pulse-nav.web.app/privacy');
    await tester.pump();
    expect(h.announcements, contains('Loading'));
    await tester.pump(const Duration(milliseconds: 3000));
    h.delegate.onPageFinished?.call('https://pulse-nav.web.app/privacy');
    await tester.pump(const Duration(seconds: 10));
    expect(h.controller.loadedAssets, isEmpty);
    expect(h.announcements, isNot(contains('Showing offline copy')));
  });

  testWidgets('main-frame error loads the bundled copy once, even with timer',
      (tester) async {
    final h = await _pump(tester);
    h.delegate.onWebResourceError?.call(const WebResourceError(
        errorCode: -2, description: 'x', isForMainFrame: true));
    await tester.pump();
    expect(h.controller.loadedAssets, ['web/privacy/index.html']);
    await tester.pump(const Duration(seconds: 10));
    expect(h.controller.loadedAssets, hasLength(1));
    expect(h.announcements.where((a) => a == 'Showing offline copy'),
        hasLength(1));
  });

  testWidgets('sub-frame error is ignored', (tester) async {
    final h = await _pump(tester);
    h.delegate.onWebResourceError?.call(const WebResourceError(
        errorCode: -2, description: 'x', isForMainFrame: false));
    await tester.pump();
    expect(h.controller.loadedAssets, isEmpty);
    await tester.pump(const Duration(milliseconds: 8000));
  });

  testWidgets('offline at open skips the hosted load', (tester) async {
    final h = await _pump(tester, offline: true);
    expect(h.controller.loadedRequests, isEmpty);
    expect(h.controller.loadedAssets, ['web/privacy/index.html']);
    expect(h.announcements, contains('Showing offline copy'));
  });

  testWidgets('bundled copy failure shows unavailable and announces',
      (tester) async {
    final h = await _pump(tester, offline: true, failAsset: true);
    await tester.pump();
    expect(find.text('This document is unavailable'), findsOneWidget);
    expect(h.announcements, contains('This document is unavailable'));
    expect(find.byType(WebViewWidget), findsNothing);
  });

  testWidgets('bundled copy error after timeout shows unavailable',
      (tester) async {
    final h = await _pump(tester);
    await tester.pump(kPolicyLoadTimeout);
    h.delegate.onWebResourceError?.call(const WebResourceError(
        errorCode: -2, description: 'x', isForMainFrame: true));
    await tester.pump();
    expect(find.text('This document is unavailable'), findsOneWidget);
  });

  testWidgets('Back_Control is 56x56, labelled, and closes the viewer',
      (tester) async {
    final h = await _pump(tester, offline: true, failAsset: true,
        wrapInNavigator: true);
    expect(find.text('This document is unavailable'), findsOneWidget);
    final back = find.bySemanticsLabel('Back');
    expect(back, findsOneWidget);
    final size = tester.getSize(find.byType(InkWell).first);
    expect(size.width, greaterThanOrEqualTo(56));
    expect(size.height, greaterThanOrEqualTo(56));
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(PolicyViewerScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
    expect(h.controller.clearLocalStorageCount, greaterThanOrEqualTo(2));
  });

  testWidgets('system back pops the viewer (PopScope allows pop)',
      (tester) async {
    await _pump(tester, wrapInNavigator: true);
    expect(find.byType(PolicyViewerScreen), findsOneWidget);
    final popScope = tester.widget<PopScope>(find.descendant(
        of: find.byType(PolicyViewerScreen),
        matching: find.byType(PopScope)));
    expect(popScope.canPop, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PolicyViewerScreen), findsNothing);
  });

  testWidgets('navigation delegate allows policy hosts and blocks others',
      (tester) async {
    final h = await _pump(tester);
    Future<NavigationDecision> decide(String url) async =>
        (await h.delegate.onNavigationRequest!(
            NavigationRequest(url: url, isMainFrame: true))) ==
                NavigationDecision.navigate
            ? NavigationDecision.navigate
            : NavigationDecision.prevent;
    expect(await decide('https://pulse-nav.web.app/terms'),
        NavigationDecision.navigate);
    expect(await decide('mailto:a@b.c'), NavigationDecision.prevent);
    expect(await decide('https://example.com/'), NavigationDecision.prevent);
    await tester.pump(kPolicyLoadTimeout);
  });
}
