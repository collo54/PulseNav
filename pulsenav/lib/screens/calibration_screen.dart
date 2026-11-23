import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ai_orchestrator.dart';
import '../datamodels/route_event.dart';
import '../datamodels/tactile_preferences.dart';
import '../providers/ai_reader_provider.dart';
import '../providers/inference_override_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/remote_config_provider.dart';
import '../services/native_bridge_provider.dart';
import '../services/native_bridge_service.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/accessible_control.dart';
import '../ui/widgets/account_linking_entry.dart';

/// Calibration and Sensitivity screen: Morse unit and inter-letter gap,
/// a sample-word test, volume-key tuning and (debug builds only) the
/// Inference_Mode override selector.
class CalibrationScreen extends ConsumerStatefulWidget {
  const CalibrationScreen({super.key});

  /// Word pulsed by the Test button.
  static const String sampleWord = 'EAT';

  /// Volume-key step is applied natively; this is the step shown in help text.
  static const int volumeKeyStepMs = 10;

  @override
  ConsumerState<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends ConsumerState<CalibrationScreen> {
  late final NativeBridgeService _bridge;
  StreamSubscription<Object?>? _volumeSub;

  // Live values while a slider is being dragged. Null means "use stored prefs".
  double? _dragUnit;
  double? _dragGap;

  @override
  void initState() {
    super.initState();
    _bridge = ref.read(nativeBridgeServiceProvider);
    _setVolumeKeys(true);
    try {
      _volumeSub = _bridge.volumeKeyEvents.listen(
        (event) {
          // The bridge already clamps and steps by 10 ms; apply its value.
          if (!mounted) return;
          final current = ref.read(preferencesProvider);
          unawaited(_save(current.copyWith(morseUnitMs: event.morseUnitMs)));
        },
        onError: (Object _) {},
      );
    } catch (_) {}
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref
          .read(tactileFeedbackProvider)
          .navigatedTo(PrimaryDestination.calibrationSensitivity));
    });
  }

  @override
  void dispose() {
    _volumeSub?.cancel();
    _setVolumeKeys(false);
    super.dispose();
  }

  void _setVolumeKeys(bool active) {
    try {
      unawaited(_bridge.setVolumeKeysActive(active).catchError((Object _) {}));
    } catch (_) {}
  }

  Future<void> _save(TactilePreferences prefs) async {
    try {
      await ref.read(preferencesProvider.notifier).save(prefs);
    } catch (e) {
      debugPrint('Calibration save failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final prefs = ref.watch(preferencesProvider);
    final hasStored = ref.watch(hasStoredPreferencesProvider);
    final rc = ref.watch(remoteConfigProvider);
    final effectiveUnit = RemoteConfigResolver.effectiveMorseUnitMs(
      rc,
      hasStored ? prefs : null,
    );
    final unit = (_dragUnit ?? effectiveUnit.toDouble());
    final gap = (_dragGap ?? prefs.interLetterGapMultiplier);

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: const Text('Calibration and Sensitivity'),
        backgroundColor: palette.surface,
        foregroundColor: palette.textPrimary,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  _ValueSlider(
                    label: 'Morse unit',
                    valueText: '${unit.round()} ms',
                    semanticValue: '${unit.round()} milliseconds',
                    value: unit.clamp(
                      TactilePreferences.morseUnitMsMin.toDouble(),
                      TactilePreferences.morseUnitMsMax.toDouble(),
                    ),
                    min: TactilePreferences.morseUnitMsMin.toDouble(),
                    max: TactilePreferences.morseUnitMsMax.toDouble(),
                    divisions: TactilePreferences.morseUnitMsMax -
                        TactilePreferences.morseUnitMsMin,
                    onChanged: (v) => setState(() => _dragUnit = v),
                    onChangeEnd: (v) async {
                      final saved = ref
                          .read(preferencesProvider)
                          .copyWith(morseUnitMs: v.round());
                      await _save(saved);
                      if (mounted) setState(() => _dragUnit = null);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _ValueSlider(
                    label: 'Inter-letter gap',
                    valueText: '${gap.toStringAsFixed(1)} units',
                    semanticValue: '${gap.toStringAsFixed(1)} units',
                    value: gap.clamp(
                      TactilePreferences.interLetterGapMin,
                      TactilePreferences.interLetterGapMax,
                    ),
                    min: TactilePreferences.interLetterGapMin,
                    max: TactilePreferences.interLetterGapMax,
                    divisions: 30,
                    onChanged: (v) => setState(() => _dragGap = v),
                    onChangeEnd: (v) async {
                      final rounded = (v * 10).round() / 10;
                      final saved = ref
                          .read(preferencesProvider)
                          .copyWith(interLetterGapMultiplier: rounded);
                      await _save(saved);
                      if (mounted) setState(() => _dragGap = null);
                    },
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Volume up and down change the Morse unit by '
                    '${CalibrationScreen.volumeKeyStepMs} ms.',
                    style: TextStyle(color: palette.textSecondary),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Semantics(
                    header: true,
                    child: Text(
                      'Account',
                      style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  const AccountLinkingEntry(),
                  if (kDebugMode) ...[
                    const SizedBox(height: AppSpacing.lg),
                    const _InferenceOverrideSelector(),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SizedBox(
                width: double.infinity,
                child: AccessibleControl(
                  label: 'Test Sample Word (EAT)',
                  icon: Icons.vibration,
                  edgeAction: true,
                  stateText: 'Ready',
                  onPressed: () => unawaited(
                    ref
                        .read(aiReaderProvider.notifier)
                        .pulseWord(CalibrationScreen.sampleWord),
                  ),
                  onPressedHaptic: () =>
                      ref.read(tactileFeedbackProvider).tactileConfirm(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ValueSlider extends StatelessWidget {
  const _ValueSlider({
    required this.label,
    required this.valueText,
    required this.semanticValue,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final String valueText;
  final String semanticValue;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    return Semantics(
      container: true,
      label: '$label, $semanticValue',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(label,
                      style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700)),
                ),
                Text(
                  valueText,
                  style: AppTypography.tabular(TextStyle(
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          SizedBox(
            height: AppSpacing.touchMin,
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              label: valueText,
              semanticFormatterCallback: (_) => semanticValue,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ],
      ),
    );
  }
}

class _InferenceOverrideSelector extends ConsumerWidget {
  const _InferenceOverrideSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = AppColorPalette.of(context);
    final current = ref.watch(inferenceModeOverrideProvider);
    final notifier = ref.read(inferenceModeOverrideProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Debug: Inference mode override',
            style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final mode in InferenceModeName.values) ...[
          AccessibleControl(
            label: mode.name,
            selected: current == mode,
            stateText: current == mode ? 'Selected' : 'Not selected',
            onPressed: () => notifier.set(mode),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        AccessibleControl(
          label: 'Use Remote Config value',
          selected: current == null,
          stateText: current == null ? 'Selected' : 'Not selected',
          onPressed: notifier.clear,
        ),
      ],
    );
  }
}
