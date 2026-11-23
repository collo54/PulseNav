import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ai_orchestrator.dart';
import '../core/morse_codec.dart';
import '../datamodels/telemetry_frame.dart';
import '../datamodels/tactile_read_result.dart';
import '../datamodels/volume_key_event.dart';
import '../layouts/adaptive_shell.dart';
import '../providers/ai_reader_provider.dart';
import '../providers/camera_permission_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/remote_config_provider.dart';
import '../providers/telemetry_provider.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/haptics/tactile_control.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/camera_permission_panel.dart';
import '../ui/widgets/deep_verify_controls.dart';
import '../ui/widgets/morse_oscilloscope.dart';
import '../ui/widgets/rotated_preview_box.dart';
import '../ui/widgets/telemetry_badges.dart';

/// Live Tactile Reader: camera area with fingertip reticle and ROI overlay,
/// status pills, Oscilloscope and mode controls.
///
/// The native CameraX pipeline owns the camera and renders its preview into a
/// Flutter texture. This screen shows that texture (rotated and letterboxed to
/// the upright preview geometry, 4:3 until known) and draws the telemetry-driven overlay on top of it. Without a
/// texture it draws the overlay over a placeholder area.
class LiveReaderScreen extends ConsumerStatefulWidget {
  const LiveReaderScreen({super.key});

  @override
  ConsumerState<LiveReaderScreen> createState() => _LiveReaderScreenState();
}

class _LiveReaderScreenState extends ConsumerState<LiveReaderScreen>
    with WidgetsBindingObserver {
  late final NativeBridgeService _bridge;
  StreamSubscription<VolumeKeyEvent>? _volumeSub;
  bool _active = false;
  bool _disposing = false;
  bool _cameraFailed = false;
  bool _starting = false;
  int? _previewTextureId;

  @override
  void initState() {
    super.initState();
    _bridge = ref.read(nativeBridgeServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref
          .read(tactileFeedbackProvider)
          .navigatedTo(PrimaryDestination.liveTactileReader));
      _activate();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_active) {
        // Back from the app settings (or a system dialog). Only a permanent
        // denial is re-checked here: it shows no dialog, so this cannot loop.
        if (ref.read(cameraPermissionProvider) ==
            CameraPermissionState.permanentlyDenied) {
          unawaited(_startCamera());
        }
      } else {
        _activate();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _deactivate();
    }
  }

  Future<void> _activate() async {
    if (_active) return;
    _active = true;
    _volumeSub = _bridge.volumeKeyEvents.listen(
      _onVolumeKey,
      onError: (Object _) {},
    );
    try {
      await _bridge.setVolumeKeysActive(true);
    } catch (e) {
      debugPrint('LiveReaderScreen activate failed: ${e.runtimeType}');
    }
    await _startCamera();
  }

  /// Checks or requests the CAMERA permission, then starts the pipeline only
  /// when it is granted (the 5 s limit covers the start, not the dialog).
  Future<void> _startCamera() async {
    if (_starting || !_active) return;
    _starting = true;
    try {
      final permission =
          await ref.read(cameraPermissionProvider.notifier).ensure();
      if (!mounted || !_active) return;
      if (permission != CameraPermissionState.granted) {
        setState(() {
          _cameraFailed = false;
          _previewTextureId = null;
        });
        return;
      }
      final ok = await _bridge.startCameraPipeline();
      final textureId = ok ? await _bridge.getPreviewTextureId() : null;
      // Re-seed the geometry from the running pipeline (the event may have
      // fired before anyone listened).
      if (ok && mounted) ref.invalidate(previewGeometryProvider);
      if (mounted) {
        setState(() {
          _cameraFailed = !ok;
          _previewTextureId = textureId;
        });
      }
    } catch (e) {
      debugPrint('LiveReaderScreen camera start failed: ${e.runtimeType}');
      if (mounted) setState(() => _cameraFailed = true);
    } finally {
      _starting = false;
    }
  }

  void _announcePermission(CameraPermissionState? prev, CameraPermissionState next) {
    if (prev == next) return;
    final text = switch (next) {
      CameraPermissionState.denied =>
        'Camera permission needed. Activate Allow camera.',
      CameraPermissionState.permanentlyDenied =>
        'Camera permission needed. Activate Open app settings to allow the camera.',
      CameraPermissionState.granted when prev != CameraPermissionState.unknown =>
        'Camera permission granted',
      _ => null,
    };
    if (text == null || !mounted) return;
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      text,
      Directionality.of(context),
      assertiveness: Assertiveness.assertive,
    ));
  }

  Future<void> _deactivate() async {
    if (!_active) return;
    _active = false;
    unawaited(_volumeSub?.cancel());
    _volumeSub = null;
    // The native side releases the texture on stop; stop showing the dead id.
    if (mounted && !_disposing) setState(() => _previewTextureId = null);
    try {
      await _bridge.stopCameraPipeline();
      await _bridge.setVolumeKeysActive(false);
    } catch (e) {
      debugPrint('LiveReaderScreen deactivate failed: ${e.runtimeType}');
    }
  }

  void _onVolumeKey(VolumeKeyEvent e) {
    final notifier = ref.read(preferencesProvider.notifier);
    final prefs = ref.read(preferencesProvider);
    final effective = RemoteConfigResolver.effectiveMorseUnitMs(
      ref.read(remoteConfigProvider),
      ref.read(hasStoredPreferencesProvider) ? prefs : null,
    );
    if (effective == e.morseUnitMs) return;
    unawaited(notifier
        .save(prefs.copyWith(morseUnitMs: e.morseUnitMs))
        .catchError((Object err) {
      debugPrint('save morseUnitMs failed: ${err.runtimeType}');
    }));
  }

  @override
  void dispose() {
    _disposing = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_deactivate());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    ref.listen<CameraPermissionState>(cameraPermissionProvider, _announcePermission);
    final permission = ref.watch(cameraPermissionProvider);
    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: DeepVerifyLongPressDetector(
          child: AdaptiveShell(
            camera: _CameraPanel(
              cameraFailed: _cameraFailed,
              textureId: _previewTextureId,
              permission: permission,
              onAllowCamera: () => unawaited(_startCamera()),
              onOpenSettings: () => unawaited(
                  ref.read(cameraPermissionProvider.notifier).openSettings()),
            ),
            oscilloscope: const _OscilloscopePanel(),
            quickControls: const _ModeControls(),
          ),
        ),
      ),
    );
  }
}

class _OscilloscopePanel extends ConsumerWidget {
  const _OscilloscopePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final frame = ref.watch(telemetryProvider).value;
    final result = ref.watch(aiReaderProvider.select((s) => s.lastResult));
    final raw = frame?.ocrSnippet ?? result?.rawOcrSnippet ?? '';
    final morse = (result != null && result.morsePreview.isNotEmpty)
        ? result.morsePreview
        : MorseCodec.toMorseString(raw);
    return MorseOscilloscope(
      symbol: frame?.symbol ?? MorseSymbol.idle,
      timestampMs: frame?.timestampMs ?? 0,
      rawText: raw,
      morseString: morse,
    );
  }
}

class _ModeControls extends ConsumerWidget {
  const _ModeControls();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reader = ref.watch(aiReaderProvider);
    final notifier = ref.read(aiReaderProvider.notifier);
    final spell = reader.mode == ReadingMode.spell;
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        TactileControl(
          label: 'Spell mode',
          icon: Icons.spellcheck,
          selected: spell,
          stateText: spell ? 'Active' : 'Off',
          onPressed: () => notifier.setMode(ReadingMode.spell),
        ),
        TactileControl(
          label: 'Smart Glance mode',
          icon: Icons.auto_awesome,
          selected: !spell,
          stateText: !spell ? 'Active' : 'Off',
          onPressed: () => notifier.setMode(ReadingMode.smartGlance),
        ),
        if (spell)
          TactileControl(
            label: reader.playing ? 'Stop pulses' : 'Spell word',
            icon: reader.playing ? Icons.stop : Icons.touch_app,
            stateText: reader.playing ? 'Playing' : 'Ready',
            onPressed: () {
              final word = ref.read(telemetryProvider).value?.ocrSnippet ?? '';
              notifier.onSpellTap(word);
            },
          )
        else
          TactileControl(
            label: 'Smart Glance',
            icon: Icons.center_focus_strong,
            stateText: reader.busy ? 'Busy' : 'Ready',
            onPressed: reader.busy ? null : () => notifier.runSmartGlance(),
          ),
        if (!spell) const DeepVerifyButton(),
      ],
    );
  }
}

/// Pills above the camera area with the telemetry overlay.
class _CameraPanel extends StatelessWidget {
  const _CameraPanel({
    required this.cameraFailed,
    required this.permission,
    required this.onAllowCamera,
    required this.onOpenSettings,
    this.textureId,
  });

  final bool cameraFailed;
  final int? textureId;
  final CameraPermissionState permission;
  final VoidCallback onAllowCamera;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final needsPermission = permission == CameraPermissionState.denied ||
        permission == CameraPermissionState.permanentlyDenied;
    final preview = needsPermission
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: AppColorPalette.of(context).surface,
              border:
                  Border.all(color: AppColorPalette.of(context).borderSubtle),
              borderRadius: AppSpacing.borderRadiusLg,
            ),
            child: CameraPermissionPanel(
              permanentlyDenied:
                  permission == CameraPermissionState.permanentlyDenied,
              onAllowCamera: onAllowCamera,
              onOpenSettings: onOpenSettings,
            ),
          )
        : _CameraPreview(cameraFailed: cameraFailed, textureId: textureId);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.hasBoundedHeight) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const TelemetryBadges(),
              const SizedBox(height: AppSpacing.xs),
              Expanded(child: preview),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const TelemetryBadges(),
            const SizedBox(height: AppSpacing.xs),
            SizedBox(height: 300, child: preview),
          ],
        );
      },
    );
  }
}

class _CameraPreview extends ConsumerStatefulWidget {
  const _CameraPreview({required this.cameraFailed, this.textureId});

  final bool cameraFailed;

  /// Flutter texture id of the native CameraX preview, or null when none.
  final int? textureId;

  @override
  ConsumerState<_CameraPreview> createState() => _CameraPreviewState();
}

class _CameraPreviewState extends ConsumerState<_CameraPreview> {
  /// Last announced tracking state; null until the first frame arrives.
  bool? _announcedTracking;
  static String _alignmentText(AlignmentState a) => switch (a) {
        AlignmentState.locked => 'LOCKED under text',
        AlignmentState.near => 'NEAR text',
        AlignmentState.none => 'NO TEXT nearby',
      };

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<TelemetryFrame>>(telemetryProvider, (_, next) {
      final f = next.value;
      if (f == null) return;
      final was = _announcedTracking;
      _announcedTracking = f.tracking;
      // Announce each transition once, not each frame. The initial state is silent.
      if (was != null && was != f.tracking) {
        unawaited(SemanticsService.sendAnnouncement(
          View.of(context),
          f.tracking ? 'Hand tracking restored' : 'Tracking unavailable',
          Directionality.of(context),
          assertiveness: Assertiveness.assertive,
        ));
      }
    });
    final palette = AppColorPalette.of(context);
    final frame = ref.watch(telemetryProvider).value;
    final notReady = frame == null;
    final tracking = frame != null && frame.tracking;
    final textureId = widget.cameraFailed ? null : widget.textureId;
    final geometry = ref.watch(previewGeometryProvider).value;
    final overlay = tracking
        ? ExcludeSemantics(
            child: CustomPaint(
              painter: _OverlayPainter(
                frame: frame,
                roiColor: palette.borderStrong,
                reticleColor: switch (frame.alignment) {
                  AlignmentState.locked => palette.alignmentLocked,
                  AlignmentState.near => palette.alignmentNear,
                  AlignmentState.none => palette.textSecondary,
                },
              ),
            ),
          )
        : null;
    final String label;
    if (textureId != null) {
      label = tracking
          ? 'Camera active, finger tracked. Fingertip ${_alignmentText(frame.alignment)}.'
          : 'Camera active, tracking unavailable';
    } else if (tracking) {
      label = 'Camera view. Fingertip ${_alignmentText(frame.alignment)}.';
    } else {
      label = notReady
          ? 'Camera view. Camera not ready.'
          : 'Camera view. Tracking unavailable.';
    }
    return Semantics(
      container: true,
      label: label,
      child: ClipRRect(
        borderRadius: AppSpacing.borderRadiusLg,
        child: Container(
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border.all(color: palette.borderSubtle),
            borderRadius: AppSpacing.borderRadiusLg,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (textureId != null)
                // Upright, letterboxed preview (4:3 until the geometry is
                // known). The overlay shares this box so the normalized
                // telemetry coordinates line up with the picture.
                RotatedPreviewBox(
                  geometry: geometry,
                  overlay: overlay,
                  child: ExcludeSemantics(child: Texture(textureId: textureId)),
                )
              else ...[
                Center(
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.videocam, color: palette.textSecondary),
                        Text(
                          widget.cameraFailed
                              ? 'Camera unavailable'
                              : 'Camera preview (native pipeline)',
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
                ?overlay,
              ],
              if (tracking)
                Positioned(
                  left: AppSpacing.xs,
                  bottom: AppSpacing.xs,
                  child: ExcludeSemantics(
                    child: _OverlayLabel(
                      icon: switch (frame.alignment) {
                        AlignmentState.locked => Icons.check_circle,
                        AlignmentState.near => Icons.adjust,
                        AlignmentState.none => Icons.help_outline,
                      },
                      text: _alignmentText(frame.alignment),
                    ),
                  ),
                )
              else
                Positioned(
                  left: AppSpacing.xs,
                  top: AppSpacing.xs,
                  child: _OverlayLabel(
                    icon: Icons.back_hand_outlined,
                    text: notReady ? 'Camera not ready' : 'TRACKING UNAVAILABLE',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OverlayLabel extends StatelessWidget {
  const _OverlayLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
      decoration: BoxDecoration(
        color: palette.canvas,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.borderStrong, width: 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: palette.textPrimary),
          const SizedBox(width: AppSpacing.xxs),
          Text(text,
              style: TextStyle(
                  color: palette.textPrimary, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Draws the ROI box and fingertip reticle from one telemetry frame.
/// The reticle shape differs per state (ring, ring with dot, double ring).
class _OverlayPainter extends CustomPainter {
  _OverlayPainter({
    required this.frame,
    required this.roiColor,
    required this.reticleColor,
  });

  final TelemetryFrame frame;
  final Color roiColor, reticleColor;

  @override
  void paint(Canvas canvas, Size size) {
    final roi = frame.roi;
    canvas.drawRect(
      Rect.fromLTRB(roi.left * size.width, roi.top * size.height,
          roi.right * size.width, roi.bottom * size.height),
      Paint()
        ..color = roiColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    final c = Offset(frame.fingerX * size.width, frame.fingerY * size.height);
    final p = Paint()
      ..color = reticleColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawCircle(c, 16, p);
    if (frame.alignment != AlignmentState.none) {
      canvas.drawCircle(c, 4, p..style = PaintingStyle.fill);
    }
    if (frame.alignment == AlignmentState.locked) {
      canvas.drawCircle(c, 24, p..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _OverlayPainter old) =>
      old.frame != frame ||
      old.roiColor != roiColor ||
      old.reticleColor != reticleColor;
}
