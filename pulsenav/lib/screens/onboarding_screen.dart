import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../datamodels/user_profile.dart';
import '../providers/auth_provider.dart';
import '../providers/learning_session_provider.dart';
import '../services/document_paths.dart';
import '../services/firestore_service.dart';
import '../ui/app_colors.dart';
import '../ui/app_spacing.dart';
import '../ui/haptics/tactile_feedback.dart';
import '../ui/widgets/accessible_control.dart';
import 'learn_morse_screen.dart';

/// Guests cannot save to Firestore, so their completion lives in memory.
class GuestOnboardingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void markDone() => state = true;
}

final guestOnboardingDoneProvider =
    NotifierProvider<GuestOnboardingNotifier, bool>(GuestOnboardingNotifier.new);

/// True when the Quickstart was completed (stored profile or this session).
/// Defaults to false when no stored profile says it was completed.
final onboardingCompletedProvider = StreamProvider.autoDispose<bool>((ref) {
  final uid = ref.watch(authProvider.select((a) => a.value?.uid));
  final guestDone = ref.watch(guestOnboardingDoneProvider);
  if (uid == null) return Stream<bool>.value(guestDone);
  return ref
      .watch(firestoreServiceProvider)
      .watchDocument<UserProfile>(
          DocumentPaths.user(uid), UserProfile.fromJson)
      .map((p) => p?.onboardingDrillCompleted ?? false);
});

/// Sets `onboardingDrillCompleted` on the user profile. Guests only keep the
/// flag in memory. Writes a full valid [UserProfile] with `merge: false`
/// because the rules for users/{uid} require uid, isAnonymous, createdAt and
/// lastActiveAt. An existing profile is read first so other fields survive.
Future<void> markOnboardingCompleted(WidgetRef ref) async {
  final uid = ref.read(authProvider).value?.uid;
  if (uid == null) {
    ref.read(guestOnboardingDoneProvider.notifier).markDone();
    return;
  }
  try {
    final fs = ref.read(firestoreServiceProvider);
    final path = DocumentPaths.user(uid);
    UserProfile? existing;
    try {
      existing = await fs
          .watchDocument<UserProfile>(path, UserProfile.fromJson)
          .first
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      existing = null;
    }
    final now = DateTime.now().toUtc();
    final profile = (existing ??
            UserProfile(uid: uid, createdAt: now, lastActiveAt: now))
        .copyWith(onboardingDrillCompleted: true, lastActiveAt: now);
    await fs.setDocument<UserProfile>(
        path, profile, (p) => p.toJson(),
        merge: false);
  } catch (e) {
    debugPrint('Marking onboarding completed failed: $e');
  }
}

/// Quickstart onboarding: E, T, A, then AT and EAT in about two minutes.
/// Non-blocking: the user can skip at any time.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _started = false;

  @override
  void dispose() {
    // Stop vibration and reset the session if the user leaves mid-drill.
    if (_started) {
      final n = ref.read(learningSessionProvider.notifier);
      unawaited(n.end());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColorPalette.of(context);
    final haptic = ref.read(tactileFeedbackProvider).tactileConfirm;

    ref.listen<SessionPhase>(
      learningSessionProvider.select((s) => s.phase),
      (prev, next) {
        if (prev == SessionPhase.quickstart && next == SessionPhase.complete) {
          unawaited(markOnboardingCompleted(ref));
        }
      },
    );

    final phase = ref.watch(learningSessionProvider.select((s) => s.phase));
    final done = _started && phase == SessionPhase.complete;

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: AppBar(
        title: const Text('Quickstart'),
        backgroundColor: palette.surface,
        foregroundColor: palette.textPrimary,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            style: TextButton.styleFrom(
              minimumSize: const Size(AppSpacing.touchMin, AppSpacing.touchMin),
              foregroundColor: palette.textPrimary,
            ),
            child: Text(done ? 'Close' : 'Skip'),
          ),
        ],
      ),
      body: SafeArea(
        child: LearningDrillView(
          idleBuilder: (context) => ListView(
            padding: const EdgeInsets.all(AppSpacing.md),
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text('Feel your first letters',
                    style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: 24,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'In about 2 minutes you will learn E, T and A, then the '
                'words AT and EAT. Tap the top half of the screen to feel a '
                'prompt again. Use the bottom half to answer.',
                style: TextStyle(color: palette.textPrimary, fontSize: 18),
              ),
              const SizedBox(height: AppSpacing.lg),
              AccessibleControl(
                label: 'Start Quickstart',
                icon: Icons.play_arrow,
                stateText: 'Start',
                edgeAction: true,
                onPressedHaptic: haptic,
                onPressed: () {
                  setState(() => _started = true);
                  unawaited(ref
                      .read(learningSessionProvider.notifier)
                      .startQuickstart());
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              AccessibleControl(
                label: 'Skip for now',
                icon: Icons.skip_next,
                stateText: 'Skip',
                onPressedHaptic: haptic,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

