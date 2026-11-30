import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ai_orchestrator.dart';
import '../datamodels/route_event.dart';
import '../datamodels/tactile_preferences.dart';
import '../providers/ai_reader_provider.dart';
import '../providers/inference_override_provider.dart';
import '../providers/keyboard_provider.dart';
import '../providers/preferences_provider.dart';
import '../providers/remote_config_provider.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/app_typography.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/accessible_control.dart';
import '../ui/screens/policy_viewer_screen.dart';
import '../ui/screens/tactile_keyboard_screen.dart';
import '../ui/widgets/editorial_card.dart';
import '../ui/widgets/messages_card.dart';
import '../ui/widgets/screen_title.dart';

/// Calibration and Sensitivity screen: Morse unit and inter-letter gap,
/// a sample-word test and (debug builds only) the
/// Inference_Mode override selector.
class CalibrationScreen extends ConsumerStatefulWidget {
  const CalibrationScreen({super.key});

  /// Word pulsed by the Test button.
  static const String sampleWord = 'EAT';

  @override
  ConsumerState<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends ConsumerState<CalibrationScreen> {
  // Live values while a slider is being dragged. Null means "use stored prefs".
  double? _dragUnit;
  double? _dragGap;
  DateTime? _lastOpenAt;
  bool _keyboardOpen = false;
  DateTime? _lastPolicyOpenAt;
  bool _policyOpen = false;

  @override
  void initState() {
    super.initState();
    // The volume keys stay the system volume here (requirement 1.6); the
    // sliders are the only way to change the Morse unit.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref
          .read(tactileFeedbackProvider)
          .navigatedTo(PrimaryDestination.calibrationSensitivity));
    });
  }

  /// Pushes the tactile keyboard; ignores a second press within 500 ms
  /// and while the pushed route is still open.
  Future<void> _openKeyboardDebounced() async {
    final now = ref.read(keyboardClockProvider)();
    final last = _lastOpenAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 500)) {
      return;
    }
    if (_keyboardOpen) return;
    _lastOpenAt = now;
    _keyboardOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => const TactileKeyboardScreen(),
        ),
      );
    } finally {
      _keyboardOpen = false;
      _lastOpenAt = null;
    }
  }

  /// Pushes the policy viewer; ignores a second press within 500 ms
  /// and while the pushed route is still open (requirement 23.18).
  Future<void> _openPolicyDebounced(PolicyDocument document) async {
    final now = ref.read(keyboardClockProvider)();
    final last = _lastPolicyOpenAt;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 500)) {
      return;
    }
    if (_policyOpen) return;
    _lastPolicyOpenAt = now;
    _policyOpen = true;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => PolicyViewerScreen(document: document),
        ),
      );
    } finally {
      _policyOpen = false;
      _lastPolicyOpenAt = null;
    }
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
        title: const ScreenTitle(PrimaryDestination.calibrationSensitivity),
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
                  EditorialCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Tactile keyboard',
                            style: AppTypography.cardTitle
                                .copyWith(color: palette.ink),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        SizedBox(
                          width: double.infinity,
                          child: AccessibleControl(
                            label: 'Open tactile keyboard',
                            icon: Icons.keyboard,
                            fullWidth: true,
                            stateText: 'Ready',
                            onPressedHaptic: () => ref
                                .read(tactileFeedbackProvider)
                                .tactileConfirm(),
                            onPressed: _openKeyboardDebounced,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  const MessagesCard(),
                  const SizedBox(height: AppSpacing.md),
                  EditorialCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            'Privacy and terms',
                            style: AppTypography.cardTitle
                                .copyWith(color: palette.ink),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        SizedBox(
                          width: double.infinity,
                          child: AccessibleControl(
                            label: 'Privacy policy',
                            fullWidth: true,
                            stateText: 'Ready',
                            onPressedHaptic: () => ref
                                .read(tactileFeedbackProvider)
                                .tactileConfirm(),
                            onPressed: () => unawaited(
                                _openPolicyDebounced(PolicyDocument.privacy)),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        SizedBox(
                          width: double.infinity,
                          child: AccessibleControl(
                            label: 'Terms and conditions',
                            fullWidth: true,
                            stateText: 'Ready',
                            onPressedHaptic: () => ref
                                .read(tactileFeedbackProvider)
                                .tactileConfirm(),
                            onPressed: () => unawaited(
                                _openPolicyDebounced(PolicyDocument.terms)),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (kDebugMode) ...[
                    const SizedBox(height: AppSpacing.md),
                    const EditorialCard(child: _InferenceOverrideSelector()),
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
                  fullWidth: true,
                  fill: palette.pastelMint,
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
    return EditorialCard(
      child: Semantics(
        container: true,
        label: '$label, $semanticValue',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: AppSpacing.xs,
                children: [
                  Text(
                    label,
                    style: AppTypography.cardTitle
                        .copyWith(color: palette.ink),
                  ),
                  Text(
                    valueText,
                    style: AppTypography.bigNumber
                        .copyWith(color: palette.ink),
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
            style: AppTypography.cardTitle.copyWith(color: palette.ink),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final mode in InferenceModeName.values)
              AccessibleControl(
                label: mode.name,
                selected: current == mode,
                stateText: current == mode ? 'Selected' : 'Not selected',
                onPressed: () => notifier.set(mode),
              ),
            AccessibleControl(
              label: 'Use Remote Config value',
              selected: current == null,
              stateText: current == null ? 'Selected' : 'Not selected',
              onPressed: notifier.clear,
            ),
          ],
        ),
      ],
    );
  }
}
