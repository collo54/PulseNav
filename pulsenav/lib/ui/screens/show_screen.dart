import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/show_screen_fit.dart';
import '../../providers/keyboard_provider.dart';
import '../../services/native_bridge_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../app_typography.dart';
import '../haptics/tactile_control.dart';
import '../haptics/tactile_feedback.dart';

/// Shows the confirmed Formatted_Message in large letters (requirement 11).
///
/// The sentShown() cue is played once by the reducer's ReviewConfirm effects
/// (requirements 10.1, 11.13), so this screen never plays it. This screen
/// copies [message] to the clipboard once, in [State.initState], so rotation
/// and font-scale changes (which rebuild but keep the State) never recopy.
class ShowScreen extends ConsumerStatefulWidget {
  const ShowScreen({super.key, required this.message});

  /// The Formatted_Message (1 to 120 characters, uppercase).
  final String message;

  static const String copiedText = 'Message copied';
  static const String copyFailedText = 'Copy failed';

  @override
  ConsumerState<ShowScreen> createState() => _ShowScreenState();
}

class _ShowScreenState extends ConsumerState<ShowScreen> {
  String? _status;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_copyOnce());
    // Keep-screen-on stays in effect while the Show_Screen is shown (11.10).
    final bridge = ref.read(nativeBridgeServiceProvider);
    unawaited(bridge.setKeepScreenOn(true).catchError((Object _) {}));
  }

  Future<void> _copyOnce() async {
    String result;
    try {
      await Clipboard.setData(ClipboardData(text: widget.message));
      result = ShowScreen.copiedText;
    } catch (_) {
      result = ShowScreen.copyFailedText;
    }
    if (!mounted) return;
    setState(() => _status = result);
  }

  /// Done and system back share this path (requirement 11.9).
  void _close({required bool confirmHaptic}) {
    if (_closed) return;
    _closed = true;
    if (confirmHaptic) {
      ref.read(tactileFeedbackProvider).tactileConfirm();
    }
    ref.read(keyboardProvider.notifier).onShowScreenClosed();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final background = palette.isHighContrast
        ? const Color(0xFF000000)
        : palette.canvas;
    final textColor =
        palette.isHighContrast ? const Color(0xFFFFD600) : palette.ink;
    final baseStyle = TextStyle(
      fontFamily: AppTypography.fontFamily,
      fontWeight: FontWeight.w800,
      color: textColor,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(confirmHaptic: true);
      },
      child: Scaffold(
        backgroundColor: background,
        body: Column(
          children: [
            Expanded(
              child: SafeArea(
                bottom: false,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    const pad = AppSpacing.md;
                    final box = Size(
                      (constraints.maxWidth - 2 * pad).clamp(0, double.infinity),
                      (constraints.maxHeight - 2 * pad)
                          .clamp(0, double.infinity),
                    );
                    final fit = fitShowScreenText(
                      text: widget.message,
                      box: box,
                      baseStyle: baseStyle,
                      textDirection: Directionality.of(context),
                    );
                    final text = Text(
                      widget.message,
                      textAlign: TextAlign.center,
                      textScaler: TextScaler.noScaling,
                      style: baseStyle.copyWith(fontSize: fit.fontSize),
                    );
                    return Padding(
                      padding: const EdgeInsets.all(pad),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: fit.needsScroll
                                ? SingleChildScrollView(
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: text,
                                    ),
                                  )
                                : Center(child: text),
                          ),
                          // Positioned, so this 1x1 node never sizes the Stack
                          // (a non-positioned child would shrink it to 1 px wide
                          // and push the message off centre).
                          if (_status != null)
                            Positioned(
                              left: 0,
                              top: 0,
                              child: Semantics(
                                liveRegion: true,
                                label: _status,
                                child: const SizedBox(width: 1, height: 1),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: SizedBox(
                width: double.infinity,
                child: TactileControl(
                  label: 'Done',
                  edgeAction: true,
                  fullWidth: true,
                  onPressed: () => _close(confirmHaptic: false),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
