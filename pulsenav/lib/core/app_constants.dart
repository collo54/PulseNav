import '../datamodels/app_remote_config.dart';
import '../datamodels/morse_learning_profile.dart';

/// Channel names. Must match the `const val` values in PulseNavBridge.kt.
const String kCommandsChannelName = 'com.pulsenav.app/commands';
const String kTelemetryChannelName = 'com.pulsenav.app/telemetry';

/// Tactile keyboard command names. Must match the Kotlin bridge.
const String kCmdFormatMessage = 'formatMessage';
const String kCmdSetGestureExclusionRects = 'setGestureExclusionRects';

/// Incoming message reader command names. Must match BridgeContract.kt.
const String kCmdGetNotificationAccessState = 'getNotificationAccessState';
const String kCmdOpenNotificationAccessSettings =
    'openNotificationAccessSettings';
const String kCmdOpenAppInfoSettings = 'openAppInfoSettings';
const String kCmdRebindListener = 'rebindListener';
const String kCmdGetAllowedApps = 'getAllowedApps';
const String kCmdSetAllowedApps = 'setAllowedApps';
const String kCmdListMessages = 'listMessages';
const String kCmdGetMessageText = 'getMessageText';
const String kCmdMarkRead = 'markRead';
const String kCmdClearMessages = 'clearMessages';
const String kCmdSummarizeMessage = 'summarizeMessage';
const String kCmdSendReply = 'sendReply';
const String kCmdLaunchSmsCompose = 'launchSmsCompose';
const String kCmdShareText = 'shareText';
const String kCmdPickContact = 'pickContact';
const String kCmdGetContactPermissionState = 'getContactPermissionState';
const String kCmdRequestContactPermission = 'requestContactPermission';
const String kCmdListContactPage = 'listContactPage';
const String kCmdClearContactList = 'clearContactList';

/// Telemetry EventChannel `type` values for the message reader.
const String kEventMessagePosted = 'messagePosted';
const String kEventMessageRemoved = 'messageRemoved';
const String kEventListenerState = 'listenerState';

/// `sendReply` result strings.
const String kResultHanded = 'handed';
const String kResultNoReplyAction = 'no_reply_action';
const String kResultExpired = 'expired';

/// Result strings shared by `sendReply`, `launchSmsCompose` and `shareText`.
const String kResultDuplicate = 'duplicate';
const String kResultFailed = 'failed';

/// `launchSmsCompose` and `shareText` result strings.
const String kResultLaunched = 'launched';
const String kResultNoNumber = 'no_number';
const String kResultNoApp = 'no_app';

/// `pickContact` result strings.
const String kResultPicked = 'picked';
const String kResultCancelled = 'cancelled';

/// `requestContactPermission` result strings.
const String kResultGranted = 'granted';
const String kResultDenied = 'denied';
const String kResultBlocked = 'blocked';

/// `listContactPage` status strings.
const String kStatusOk = 'ok';
const String kStatusNoPermission = 'no_permission';
const String kStatusFailed = 'failed';

/// `recipient.kind` values for `launchSmsCompose`.
const String kRecipientKindMessageId = 'messageId';
const String kRecipientKindContactToken = 'contactToken';
const String kRecipientKindContactEntry = 'contactEntry';

/// `summarizeMessage` route values.
const String kRouteOnDevice = 'on_device';
const String kRouteCloud = 'cloud';

/// Argument bounds for the tactile keyboard commands. Dart checks them
/// before the call; Kotlin `ArgValidator` checks them again.
const int kFormatMessageMaxLength = 100;
const int kMaxGestureExclusionRects = 8;

/// Argument and result bounds for the message commands (requirement 14.1).
const int kMessageIdMaxLength = 64;
const int kMessageTextMaxLength = 500;
const int kMaxAllowedAppEntries = 30;
const int kMaxStoredMessages = 20;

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
