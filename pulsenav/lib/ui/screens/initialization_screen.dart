import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers/app_startup_provider.dart';
import '../app_colors.dart';
import '../app_spacing.dart';
import '../haptics/tactile_control.dart';

/// Shown while the native bridge is binding, and when binding fails.
/// Never navigates to a camera screen.
class InitializationScreen extends ConsumerWidget {
  const InitializationScreen({super.key});

  static const String unavailableMessage =
      'Native bridge unavailable. PulseNav cannot start.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStartupProvider);
    final firebaseError = ref.watch(firebaseInitErrorProvider);
    final palette = AppColorPalette.of(context);
    final failed = state == StartupState.bridgeUnavailable;
    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  failed ? unavailableMessage : 'Starting PulseNav',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (firebaseError != null) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  'Cloud services unavailable: $firebaseError',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.textPrimary),
                ),
              ],
              if (failed) ...[
                const SizedBox(height: AppSpacing.lg),
                TactileControl(
                  label: 'Retry',
                  icon: Icons.refresh,
                  edgeAction: true,
                  onPressed: () =>
                      ref.read(appStartupProvider.notifier).retry(),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
