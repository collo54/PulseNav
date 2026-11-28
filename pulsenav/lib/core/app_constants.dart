import '../datamodels/app_remote_config.dart';
import '../datamodels/morse_learning_profile.dart';

/// Channel names. Must match the `const val` values in PulseNavBridge.kt.
const String kCommandsChannelName = 'com.pulsenav.app/commands';
const String kTelemetryChannelName = 'com.pulsenav.app/telemetry';

/// Tactile keyboard command names. Must match the Kotlin bridge.
const String kCmdFormatMessage = 'formatMessage';
const String kCmdSetGestureExclusionRects = 'setGestureExclusionRects';

/// Argument bounds for the tactile keyboard commands. Dart checks them
/// before the call; Kotlin `ArgValidator` checks them again.
const int kFormatMessageMaxLength = 100;
const int kMaxGestureExclusionRects = 8;

/// Fixed 3-letter curriculum blocks (Plaisier et al. 2020). Block `i` holds
/// the letters of `kBlocks[i]`. The UI groups letters by this constant, not by
/// `MorseLearningProfile.curriculumOrder`.
const List<String> kBlocks = [
  'AFK',
  'MOT',
  'ISB',
  'CDE',
  'GHJ',
  'LNP',
  'QRU',
  'VWX',
  'YZ',
];

/// Default curriculum order: A,F,K,M,O,T,I,S,B,C,D,E,G,H,J,L,N,P,Q,R,U,V,W,X,Y,Z.
const List<String> kDefaultCurriculumOrder =
    MorseLearningProfile.defaultCurriculumOrder;

/// Remote Config keys.
const String kRcMorseUnitMs = 'morse_unit_ms';
const String kRcMorseMinPerceptibleMs = 'morse_min_perceptible_ms';
const String kRcEnableCloudFallback = 'enable_cloud_fallback';
const String kRcMaxDistilledWords = 'max_distilled_words';
const String kRcAlignmentTickIntervalMs = 'alignment_tick_interval_ms';
const String kRcLearningBlockPassRate = 'learning_block_pass_rate';
const String kRcCloudFallbackModel = 'cloud_fallback_model';
const String kRcDeepVerifyModel = 'deep_verify_model';
const String kRcAiInferenceMode = 'ai_inference_mode';

/// Compiled Remote Config defaults (requirement 5.4).
const AppRemoteConfig kDefaultRemoteConfig = AppRemoteConfig();

/// The same defaults as a key to value map, for `setDefaults(...)`.
final Map<String, Object> kRemoteConfigDefaults =
    Map<String, Object>.unmodifiable(kDefaultRemoteConfig.toJson());
