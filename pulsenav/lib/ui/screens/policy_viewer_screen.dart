import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
// Transitive dependency of webview_flutter; only used for setTextZoom.
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/legal_urls.dart';
import '../../core/policy_navigation_filter.dart';
import '../../providers/telemetry_provider.dart';

enum PolicyDocument { privacy, terms }

/// Builds the web view controller. Tests inject a fake-platform controller.
typedef WebViewControllerFactory = WebViewController Function();

WebViewController _defaultControllerFactory() => WebViewController();

/// Time the hosted page gets to finish loading before the bundled copy loads.
const Duration kPolicyLoadTimeout = Duration(milliseconds: 8000);

/// In-app viewer for the Privacy Policy and the Terms (requirement 23).
///
/// Never touches `volumeKeysActive` or any native bridge command.
class PolicyViewerScreen extends ConsumerStatefulWidget {
  const PolicyViewerScreen({
    super.key,
    required this.document,
    this.controllerFactory = _defaultControllerFactory,
  });

  final PolicyDocument document;
  final WebViewControllerFactory controllerFactory;

  @override
  ConsumerState<PolicyViewerScreen> createState() => _PolicyViewerScreenState();
}

class _PolicyViewerScreenState extends ConsumerState<PolicyViewerScreen> {
  late final WebViewController _controller;
  Timer? _fallbackTimer;
  bool _usingBundled = false;
  bool _unavailable = false;
  bool _disposed = false;
  int? _lastZoom;
  bool _announcedTitle = false;

  String get _title => widget.document == PolicyDocument.privacy
      ? 'Privacy Policy'
      : 'Terms and conditions';

  String get _url => widget.document == PolicyDocument.privacy
      ? LegalUrls.privacyPolicy
      : LegalUrls.terms;

  @override
  void initState() {
    super.initState();
    _controller = widget.controllerFactory();
    unawaited(_start());
  }

  Future<void> _clearWebData() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
    try {
      await _controller.clearLocalStorage();
    } catch (_) {}
  }

  Future<void> _start() async {
    try {
      await _controller.setJavaScriptMode(JavaScriptMode.disabled);
      await _controller.setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) =>
            PolicyNavigationFilter.decide(request.url) ==
                    PolicyNavDecision.allow
                ? NavigationDecision.navigate
                : NavigationDecision.prevent,
        onPageStarted: (_) => _announce('Loading'),
        onPageFinished: (_) => _fallbackTimer?.cancel(),
        onWebResourceError: (error) {
          if (error.isForMainFrame == false) return;
          if (_usingBundled) {
            _showUnavailable();
          } else {
            unawaited(_fallbackToBundled());
          }
        },
      ));
    } catch (_) {}
    await _clearWebData();
    if (_disposed) return;

    var offline = false;
    try {
      final r = await ref.read(connectivityCheckProvider)();
      offline = r.isEmpty || r.every((e) => e == ConnectivityResult.none);
    } catch (_) {}
    if (_disposed) return;
    if (offline) {
      await _fallbackToBundled();
      return;
    }
    try {
      await _controller.loadRequest(Uri.parse(_url));
    } catch (_) {
      await _fallbackToBundled();
      return;
    }
    if (_disposed || _usingBundled) return;
    _fallbackTimer = Timer(kPolicyLoadTimeout, () {
      unawaited(_fallbackToBundled());
    });
  }

  /// Loads the bundled copy once. Later calls do nothing.
  Future<void> _fallbackToBundled() async {
    if (_usingBundled || _disposed) return;
    _usingBundled = true;
    _fallbackTimer?.cancel();
    _announce('Showing offline copy');
    try {
      await _controller
          .loadFlutterAsset('web/${widget.document.name}/index.html');
    } catch (_) {
      _showUnavailable();
    }
  }

  void _showUnavailable() {
    if (_disposed || !mounted || _unavailable) return;
    setState(() => _unavailable = true);
    _announce('This document is unavailable');
  }

  void _announce(String text) {
    if (_disposed || !mounted) return;
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      text,
      Directionality.of(context),
    ));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final zoom = MediaQuery.textScalerOf(context).scale(100).round();
    if (zoom != _lastZoom) {
      _lastZoom = zoom;
      final platform = _controller.platform;
      if (platform is AndroidWebViewController) {
        unawaited(platform.setTextZoom(zoom).catchError((_) {}));
      }
    }
    if (!_announcedTitle) {
      _announcedTitle = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _announce(_title));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _fallbackTimer?.cancel();
    unawaited(_clearWebData());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leadingWidth: 72,
          leading: Semantics(
            button: true,
            label: 'Back',
            excludeSemantics: true,
            child: SizedBox(
              width: 56,
              height: 56,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => Navigator.of(context).maybePop(),
                child: const Center(child: Icon(Icons.arrow_back)),
              ),
            ),
          ),
          title: Text(_title),
        ),
        body: _unavailable
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Semantics(
                    liveRegion: true,
                    child: const Text(
                      'This document is unavailable',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            : WebViewWidget(controller: _controller),
      ),
    );
  }
}
