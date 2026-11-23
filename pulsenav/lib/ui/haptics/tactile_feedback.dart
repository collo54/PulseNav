import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/native_bridge_provider.dart';
import '../../services/native_bridge_service.dart';
import '../morse_haptic_signatures.dart';

/// The four primary destinations. [pulseCount] is the Activity-Start pulse count.
enum PrimaryDestination {
  liveTactileReader(1, 'Live Tactile Reader', 'Reader'),
  learnMorseDrill(2, 'Learn Morse Drill', 'Drill'),
  calibrationSensitivity(3, 'Calibration and Sensitivity', 'Tune'),
  practiceDecksCaregiverSync(
    4,
    'Practice Decks and Caregiver Sync',
    'Decks',
  );

  const PrimaryDestination(this.pulseCount, this.label, this.shortLabel);
  final int pulseCount;

  /// Full name, used as the Semantics label.
  final String label;

  /// Short visible name for the navigation bar and the app bar title.
  final String shortLabel;
}

/// Haptic output built on Flutter's [HapticFeedback] and the native bridge.
/// Never produces audio, and never throws into the caller.
class TactileFeedback {
  TactileFeedback(this._bridge);

  /// Null when the bridge is not bound.
  final NativeBridgeService? _bridge;

  /// Failure pattern used before the bridge exists: heavyImpact x3.
  static Future<void> playStartupErrorPattern() async {
    for (var i = 0; i < 3; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 150));
      try {
        await HapticFeedback.heavyImpact();
      } catch (_) {}
    }
  }

  /// Short confirmation tick. The platform call starts before this returns
  /// and nothing slow is awaited first.
  void tactileConfirm() {
    try {
      unawaited(HapticFeedback.selectionClick().catchError((_) {}));
    } catch (_) {}
  }

  /// Plays Activity-Start for [destination]. Uses the bridge waveform, and
  /// falls back to [HapticFeedback] when the bridge is missing or throws.
  Future<void> navigatedTo(PrimaryDestination destination) async {
    final wave = MorseHapticSignatures.activityStart(destination.pulseCount);
    final bridge = _bridge;
    if (bridge != null) {
      try {
        await bridge.pulseRawWaveform(wave.timings, wave.amplitudes);
        return;
      } catch (_) {}
    }
    for (var i = 0; i < destination.pulseCount; i++) {
      if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        await HapticFeedback.heavyImpact();
      } catch (_) {}
    }
  }
}

final tactileFeedbackProvider = Provider<TactileFeedback>(
  (ref) => TactileFeedback(ref.watch(nativeBridgeServiceProvider)),
);

