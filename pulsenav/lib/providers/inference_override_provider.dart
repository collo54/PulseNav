import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../datamodels/route_event.dart';

/// Debug-only Inference_Mode override (requirement 6.11). In memory only:
/// starts `null` on every app start and is never written to Remote Config,
/// Firestore or preferences. `null` means "use the Remote Config value".
class InferenceModeOverrideNotifier extends Notifier<InferenceModeName?> {
  @override
  InferenceModeName? build() => null;

  /// Sets the override for following Smart Glance requests.
  void set(InferenceModeName? mode) => state = mode;

  /// Back to "use the Remote Config value".
  void clear() => state = null;
}

final inferenceModeOverrideProvider =
    NotifierProvider<InferenceModeOverrideNotifier, InferenceModeName?>(
  InferenceModeOverrideNotifier.new,
);
