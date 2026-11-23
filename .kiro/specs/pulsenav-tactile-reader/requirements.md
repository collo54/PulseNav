# Requirements Document

## Introduction

PulseNav Tactile Reader Edition is an offline-first Point-to-Read haptic OCR application for Deafblind users on a standard Android phone. The user points a finger at printed text, the app finds the word under the fingertip with on-device OCR, distills it to one or two short words, and delivers it as vibrotactile International Morse Code. The app supports vibrotactile International Morse Code ONLY. This choice is justified by Plaisier et al. 2020 and Kutner & Hadzidedic MIO 2022.

The system has two parts, all inside `pulsenav-workspace/`:

- A Flutter app in `pulsenav/` for UI, state, theming, and Firebase access.
- A Kotlin Android native pipeline (CameraX, MediaPipe, ML Kit, haptics, on-device AI) reached from Flutter through typed Platform Channels (MethodChannel and EventChannel), not ffigen.

There is no custom backend. All logic runs on the client, using Firebase Auth, Cloud Firestore, Remote Config, App Check and Firebase AI Logic hybrid inference, with Firestore Security Rules protecting data. On-device AI uses the ML Kit Prompt API through Firebase AI Logic, and AICore manages the on-device model.

PulseNav is a hackathon entry whose core judged requirement is a generative AI app built on the Firebase AI Logic Hybrid Inference SDK: prompts run on-device when a local model is available and fall back to the cloud when it is not. Flutter owns UI and state, and AI calls are bridged over MethodChannel and EventChannel to the native Android firebase-ai Kotlin SDK configured with InferenceMode.PREFER_ON_DEVICE. The SDK's PREFER_ON_DEVICE routing is the core of the app, and the app must make its routing visible to judges. The developer's test phone (Redmi Note 14) has no AICore on-device model, so on that phone every request must fall back cleanly to cloud Gemini through the SDK, while the same build runs on-device automatically on supported phones. App Check debug tokens are accepted for judging.

### Build Sequence

1. Specs 00 and 01: scaffold, theme, layouts, channels, and volume keys.
2. Specs 02, 03 and 04: datamodels, document_paths, offline firestore_service, anonymous auth with linking, App Check, and Remote Config.
3. Specs 06 and 05: TactileReaderHaptics.kt, FingerOcrAnalyzer.kt, HybridTactileExtractor.kt (Firebase AI Logic hybrid inference), and the Flutter Morse Oscilloscope.
4. Specs 07 and 08: Adaptive Morse Learning screen, on-device adaptive deck generation, caregiver deck sharing, and Firestore Security Rules.

### Target Directory Structure

```text
pulsenav-workspace/
├── firestore.rules
├── remoteconfig.template.json
└── pulsenav/
    ├── LICENSE                      (Apache-2.0)
    ├── README.md
    ├── pubspec.yaml
    ├── android/app/src/main/kotlin/com/pulsenav/app/
    │   ├── PulseNavApplication.kt
    │   ├── MainActivity.kt
    │   ├── bridge/PulseNavBridge.kt
    │   ├── haptics/TactileReaderHaptics.kt
    │   ├── vision/FingerOcrAnalyzer.kt
    │   └── ai/HybridTactileExtractor.kt
    └── lib/
        ├── main.dart
        ├── core/
        │   ├── ai_orchestrator.dart
        │   ├── morse_codec.dart
        │   ├── learning_metrics.dart
        │   ├── adaptive_deck_generator.dart
        │   ├── weekly_summary_calculator.dart
        │   ├── app_constants.dart
        │   └── app_exceptions.dart
        ├── datamodels/
        │   ├── user_profile.dart
        │   ├── tactile_preferences.dart
        │   ├── tactile_read_result.dart
        │   ├── scan_session_record.dart
        │   ├── telemetry_frame.dart
        │   ├── morse_learning_profile.dart
        │   ├── drill_attempt.dart
        │   ├── practice_deck.dart
        │   └── app_remote_config.dart
        ├── services/
        │   ├── permissions/android_permissions_service.dart
        │   ├── firebase_auth_service.dart
        │   ├── app_check_service.dart
        │   ├── firestore_service.dart
        │   ├── document_paths.dart
        │   ├── remote_config_service.dart
        │   └── native_bridge_service.dart
        ├── providers/
        │   ├── app_startup_provider.dart
        │   ├── auth_provider.dart
        │   ├── preferences_provider.dart
        │   ├── remote_config_provider.dart
        │   ├── telemetry_provider.dart
        │   ├── ai_reader_provider.dart
        │   ├── learning_session_provider.dart
        │   └── theme_provider.dart
        ├── ui/
        │   ├── app_colors.dart
        │   ├── app_typography.dart
        │   ├── app_spacing.dart
        │   ├── app_theme.dart
        │   ├── morse_haptic_signatures.dart
        │   └── widgets/
        │       ├── morse_oscilloscope.dart
        │       ├── telemetry_badges.dart
        │       └── three_zone_morse_keypad.dart
        ├── layouts/
        │   ├── adaptive_shell.dart
        │   ├── mobile_reader_layout.dart
        │   └── tablet_split_layout.dart
        └── screens/
            ├── onboarding_screen.dart
            ├── live_reader_screen.dart
            ├── learn_morse_screen.dart
            ├── calibration_screen.dart
            └── caregiver_decks_screen.dart
```

## Glossary

- **PulseNav_App**: The complete system made of the Flutter app in `pulsenav/` and its Kotlin Android native pipeline.
- **Native_Bridge**: The Kotlin side of the Platform Channels (`bridge/PulseNavBridge.kt`) that exposes MethodChannel `com.pulsenav.app/commands` and EventChannel `com.pulsenav.app/telemetry`.
- **Native_Bridge_Service**: The Dart service in `native_bridge_service.dart` that calls the MethodChannel and parses EventChannel events.
- **Main_Activity**: The Android `MainActivity.kt` that hosts the Flutter engine, owns the Android lifecycle, and intercepts physical volume keys.
- **Haptics_Engine**: `TactileReaderHaptics.kt`, the Kotlin component that renders Morse and alignment vibration patterns.
- **Finger_OCR_Analyzer**: `FingerOcrAnalyzer.kt`, the CameraX ImageAnalysis component that tracks the fingertip and runs OCR.
- **Hybrid_Extractor**: `HybridTactileExtractor.kt`, the Kotlin component that runs Firebase AI Logic hybrid inference (on-device ML Kit Prompt API with a cloud-hosted Gemini fallback).
- **Morse_Codec**: `morse_codec.dart`, the Dart encoder that converts text to Morse symbols with timing and amplitude.
- **Learning_Metrics**: `learning_metrics.dart`, the Dart module that computes Normalized_Levenshtein_Distance and updates the Confusion_Matrix.
- **AI_Reader_Provider**: `ai_reader_provider.dart`, the provider that coordinates reading results, haptic playback, and session recording.
- **Theme_Provider**: `theme_provider.dart`, the provider that holds the current AppThemeMode (light, dark, highContrast).
- **Design_System**: The color, typography, spacing, and theme tokens in `pulsenav/lib/ui/`.
- **Haptic_Signatures**: `morse_haptic_signatures.dart`, the pure builders for Activity-Start, error, and Category_Prefix vibration patterns.
- **Adaptive_Shell**: `adaptive_shell.dart`, the widget that chooses a layout from viewport width.
- **Mobile_Reader_Layout**: The single-pane layout used below 600dp.
- **Tablet_Split_Layout**: The two-pane layout used at 600dp and above.
- **Live_Reader_Screen**: The screen that shows the camera preview, fingertip reticle, ROI, status pills, and Oscilloscope.
- **Calibration_Screen**: The screen where the user adjusts morseUnitMs and interLetterGapMultiplier.
- **Learn_Morse_Screen**: The screen that hosts the adaptive Morse course and drills.
- **Oscilloscope**: `morse_oscilloscope.dart`, the widget that animates the live dot and dash timeline.
- **Three_Zone_Keypad**: `three_zone_morse_keypad.dart`, the edge-anchored DOT, SUBMIT/SPACE, and DASH input widget.
- **Firestore_Service**: `firestore_service.dart`, the offline-first typed wrapper around Cloud Firestore.
- **Document_Paths**: `document_paths.dart`, the single source of Firestore paths.
- **Auth_Service**: `firebase_auth_service.dart`, the Dart service for anonymous sign-in and credential linking.
- **App_Check_Service**: `app_check_service.dart`, the Dart service that activates Firebase App Check.
- **Application_Class**: `PulseNavApplication.kt`, the Android Application subclass.
- **Remote_Config_Service**: `remote_config_service.dart`, the Dart service for Firebase Remote Config.
- **Datamodel**: An immutable Dart class in `lib/datamodels/`.
- **TactilePreferences**: The Datamodel holding the user's haptic timing, amplitude, and theme settings.
- **TactileReadResult**: The Datamodel holding one distilled reading result.
- **ScanSessionRecord**: The Datamodel persisted for each reading session.
- **TelemetryFrame**: The Datamodel streamed over the EventChannel describing fingertip, ROI, OCR, and Morse state.
- **MorseLearningProfile**: The Datamodel holding a learner's curriculum progress and statistics.
- **Confusion_Matrix**: A map from expected letter to responded letter to count of substitutions.
- **DrillAttempt**: The Datamodel recording one drill answer.
- **PracticeDeck**: The Datamodel holding a list of practice prompts.
- **AppRemoteConfig**: The Datamodel holding Remote Config values.
- **T**: One Morse unit, equal to morseUnitMs, default 80 ms.
- **Landmark_8**: The index fingertip landmark (index 8) of the MediaPipe Hand Landmarker.
- **ROI**: The region of interest above Landmark_8 in which OCR text is extracted.
- **Reference_Height**: The upright analysis frame height of 720 px for which the ROI offsets and width are defined, and from which they are scaled to the actual upright frame height.
- **Context_Crop**: The label-sized region of the upright frame that a Smart_Glance_Mode request sends instead of the ROI: about 60 percent of the upright frame width and 35 percent of its height, anchored above Landmark_8 and clamped to the frame, or the full upright frame when no fingertip is tracked.
- **Low_Confidence_Result**: A Smart_Glance_Mode result with confidence below 0.3, or with a distilled text of UNKNOWN, BLANK, NO TEXT or empty.
- **Try_Deep_Verify_Hint**: The distinct haptic pattern that tells the user a Smart_Glance_Mode result could not be read and that Deep_Verify can be tried.
- **Spell_Mode**: The reading mode that pulses the single word under the finger in Morse.
- **Smart_Glance_Mode**: The reading mode that distills a whole label into 1 to 3 words with AI.
- **Category_Prefix**: A short haptic pattern played before a result to indicate its category (dosage, hazard, price, room).
- **Normalized_Levenshtein_Distance**: The Levenshtein distance between expected and responded text divided by expected length, clamped to 0..1.
- **High_Contrast_Theme**: The AppThemeMode.highContrast theme with a #FFD600 primary on a #000000 canvas.
- **On_Device_Model**: The on-device generative model managed by AICore and accessed through the ML Kit Prompt API by Firebase AI Logic (`firebase-ai-ondevice`). The app does not choose its name or version.
- **Inference_Mode**: The Firebase AI Logic InferenceMode setting: PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD or ONLY_IN_CLOUD.
- **Cloud_Fallback_Model**: The low-latency online multimodal model named by Remote Config key cloud_fallback_model, default `gemini-3.8-flash`, passed as modelName to the hybrid GenerativeModel.
- **Deep_Verify_Model**: The high-accuracy cloud model named by Remote Config key deep_verify_model, default `gemini-4-hydrogen`, used for Deep Verify requests with Inference_Mode PREFER_IN_CLOUD.
- **Deep_Verify**: A user-triggered reading of a dense multi-column document, prescription or receipt that sends the full camera frame instead of the ROI.
- **Adaptive_Deck_Generator**: `adaptive_deck_generator.dart`, the on-device Dart module that builds confusion-targeted practice decks.
- **Weekly_Summary_Calculator**: `weekly_summary_calculator.dart`, the on-device Dart module that computes weekly learning summaries.
- **Security_Rules**: The Firestore Security Rules in `firestore.rules`.

## Requirements

### Requirement 1: Flutter-Kotlin Native Bridge and Hardware Lifecycle

**User Story:** As a Deafblind user, I want the Flutter app and the Android native pipeline to communicate reliably, so that camera, haptics and AI work together without delay.

#### Acceptance Criteria

1. WHEN the Flutter engine initializes in `pulsenav/lib/main.dart`, THE PulseNav_App SHALL bind MethodChannel `com.pulsenav.app/commands` and EventChannel `com.pulsenav.app/telemetry` before opening the camera screen. (REQ-00.1)
2. IF binding of the MethodChannel or EventChannel fails during initialization, THEN THE PulseNav_App SHALL NOT open the camera screen, SHALL deliver a haptic error pattern and an on-screen error indication stating that the native bridge is unavailable, and SHALL remain on the initialization screen.
3. WHEN the Android pipeline tracks Landmark_8, extracts ROI OCR text, or triggers a Morse dot or dash vibration, THE Native_Bridge SHALL stream serialized TelemetryFrame payloads over the EventChannel at 15 to 30 FPS, with no more than 100 ms between the triggering event and the emission of its TelemetryFrame, without blocking the ImageAnalysis thread for more than 5 ms per frame. (REQ-00.2)
4. WHEN the Android lifecycle enters onPause() or onDestroy(), THE Main_Activity SHALL call vibrator.cancel() and unbind all CameraX use cases within 200 ms. (REQ-00.3)
5. WHEN the user presses physical Volume Up or Volume Down while volumeKeysActive is true, THE Main_Activity SHALL intercept onKeyDown, emit a channel event that increases (Volume Up) or decreases (Volume Down) morseUnitMs by 10 ms, and suppress the system media volume popup. (REQ-00.4)
6. IF a morseUnitMs adjustment would result in a value outside 60 to 250 ms, THEN THE Main_Activity SHALL keep morseUnitMs at its current value, SHALL still suppress the system volume popup, and SHALL deliver a single haptic tick indicating the limit was reached.
7. THE Native_Bridge_Service SHALL expose `startCameraPipeline()` returning Future<bool> and `stopCameraPipeline()` returning Future<void> on MethodChannel `com.pulsenav.app/commands`.
8. IF `startCameraPipeline()` fails because camera permission is denied or the camera is unavailable, THEN THE Native_Bridge_Service SHALL complete the Future with false within 5 seconds and SHALL leave no CameraX use case bound.
9. THE Native_Bridge_Service SHALL expose `pulseMorse` with parameters text, unitMs, charGapMultiplier, wordGapMultiplier, dotAmplitude, dashAmplitude and optional String categoryPrefix, returning Future<void>.
10. THE Native_Bridge_Service SHALL expose `pulseRawWaveform` (List<int> timings, List<int> amplitudes), `pulseAlignmentTick` (bool locked) and `stopHaptics()`.
11. THE Native_Bridge_Service SHALL expose `runSmartGlance` with parameters `useCloudFallback` (bool), `maxWords` (int), optional `deepVerify` (bool, default false), optional `cloudModel` (String), optional `inferenceMode` (String) and optional debug-only `inferenceModeOverride` (String), returning Future<Map<String,dynamic>>; `setReadingMode` with mode "spell" or "glance"; and `setVolumeKeysActive` (bool active), which Flutter calls when Live_Reader_Screen or Calibration_Screen becomes active (true) or inactive (false) and which sets volumeKeysActive in Main_Activity.
12. IF a command is invoked with a missing parameter, a parameter of the wrong type (including any `runSmartGlance` or `setVolumeKeysActive` parameter), an `inferenceMode` or `inferenceModeOverride` value other than PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD or ONLY_IN_CLOUD, a `setReadingMode` mode other than "spell" or "glance", or `pulseRawWaveform` lists of unequal length, THEN THE Native_Bridge_Service SHALL complete the Future with a PlatformException indicating invalid arguments and SHALL NOT start any vibration or change the reading mode.
13. WHEN an event arrives on the telemetry EventChannel, THE Native_Bridge_Service SHALL parse it into a TelemetryFrame containing normalized finger X and Y in [0..1], ROI rectangle, raw OCR snippet, alignment state, current Morse symbol ("dot", "dash", "gap" or "idle"), active character, and timestamp.
14. IF a telemetry event is malformed, has finger X or Y outside [0..1], or has a Morse symbol other than "dot", "dash", "gap" or "idle", THEN THE Native_Bridge_Service SHALL discard that event, continue processing subsequent events, and SHALL NOT throw an unhandled exception.
15. THE PulseNav_App SHALL reach the Kotlin/JVM pipeline only through typed Platform Channels, not ffigen.
16. THE PulseNav_App SHALL include an Apache-2.0 LICENSE file at `pulsenav/LICENSE`.
17. THE PulseNav_App SHALL include `pulsenav/README.md` that explains the hybrid routing design, how to register an App Check debug token, and the expected routing on a device without AICore support (cloud fallback) and on a supported device (on-device).
18. THE Native_Bridge SHALL include in every telemetry frame event an optional boolean field `tracking`, and THE Native_Bridge_Service SHALL treat an absent `tracking` field as true.
19. IF a telemetry event has a `tracking` field that is not a boolean, THEN THE Native_Bridge_Service SHALL discard that event under criterion 14.
20. WHEN the AlignmentStateMachine reports TrackingLost, THE Finger_OCR_Analyzer SHALL emit a telemetry frame with `tracking` false, finger and ROI fields zeroed and alignment "none", and WHILE no finger is found THE Finger_OCR_Analyzer SHALL keep emitting such frames at the telemetry rate instead of staying silent.
21. THE PulseNav_App SHALL support portrait, reverse portrait, landscape and reverse landscape orientations and SHALL NOT lock the screen orientation, and THE Main_Activity SHALL handle orientation, screen size and density configuration changes without recreating the activity, so that the camera pipeline, haptic playback, volume-key state and the current screen state continue uninterrupted.
22. WHEN the Live_Reader_Screen becomes active and the CAMERA permission is not granted, THE PulseNav_App SHALL request the permission at runtime through the dedicated Native_Bridge command `requestCameraPermission`, which completes with the status string "granted", "denied" or "permanentlyDenied", and SHALL start the camera pipeline only after the permission is granted; the 5 second limit of `startCameraPipeline` in criterion 8 applies to starting the pipeline, not to the time the user needs to answer the system dialog.
23. IF the CAMERA permission is denied, THEN THE Live_Reader_Screen SHALL show a visible and announced "Camera permission needed" state with a control that asks for the permission again and, when the system no longer shows the permission dialog (status "permanentlyDenied", which the native side derives from `shouldShowRequestPermissionRationale` being false after a denied request), a control that opens the app settings, and SHALL NOT crash or show an indefinite progress indicator.
24. THE PulseNav_App SHALL declare the INTERNET and CAMERA permissions in the main Android manifest so that release builds can reach Firebase AI Logic, Firebase Auth, Cloud Firestore and Firebase Remote Config.

### Requirement 2: Global Material 3 Design System and Zero-Sight Accessibility UI

**User Story:** As a Deafblind user, caregiver or partially sighted user, I want a zero-audio, high-contrast, edge-anchored interface with tactile confirmation, so that I can operate the app without sight or hearing.

#### Acceptance Criteria

1. THE Design_System SHALL centralize all color, surface, border, typography and spacing tokens in `pulsenav/lib/ui/` so that one token change updates every screen and layout. (REQ-01.1)
2. THE Theme_Provider SHALL support AppThemeMode.light, AppThemeMode.dark and AppThemeMode.highContrast. (REQ-01.2)
3. WHILE AppThemeMode.highContrast is active, THE Design_System SHALL render #FFD600 primary on a #000000 canvas with a contrast ratio of at least 14.8:1 and 2dp structural borders. (REQ-01.2)
4. WHEN the user navigates to a primary destination, THE Haptic_Signatures SHALL emit its Activity-Start Haptic Signature: Live Tactile Reader 1 pulse, Learn Morse Drill 2 pulses, Calibration and Sensitivity 3 pulses, Practice Decks and Caregiver Sync 4 pulses, each pulse 100 ms at amplitude 200 with 100 ms gaps. (REQ-01.3)
5. WHEN the viewport width is less than 600dp, THE Adaptive_Shell SHALL render Mobile_Reader_Layout. (REQ-01.4)
6. WHEN the viewport width is 600dp or more, THE Adaptive_Shell SHALL render Tablet_Split_Layout with Camera and Finger ROI overlay in the left pane and Live Morse Oscilloscope, AI Distillation Card and Quick Controls in the right pane. (REQ-01.4)
7. THE PulseNav_App SHALL give every interactive control a minimum hit area of 56x56dp, a minimum height of 72dp for primary edge-anchored actions, a complete Semantics label, and a state indicator that does not rely on color alone. (REQ-01.5)
8. THE Design_System SHALL define AppColorPalette as a ThemeExtension with fields canvas, surface, surfaceElevated, borderSubtle, borderStrong, primary, onPrimary, secondary, morseDotActive, morseDashActive, alignmentNear, alignmentLocked, offlineBadge, cloudFallbackBadge, textPrimary, textSecondary and danger, each non-null in the Light, Dark and High-Contrast palettes.
9. THE Design_System SHALL define the Light palette as canvas #F7F8FA, cards #FFFFFF, text #111827, accent #0052CC, dot #D97706 and locked #059669.
10. THE Design_System SHALL define the Dark palette as canvas #0B0E14, elevated #151A23, text #F3F4F6, accent #4DA3FF, dot #FFB020 and locked #34D399.
11. THE Design_System SHALL define the High-Contrast palette as canvas #000000, surface #0A0A0A with 2dp #FFD600 borders, primary #FFD600 and secondary text #FFFFFF.
12. THE Design_System SHALL apply FontFeature.tabularFigures() to WPM values, millisecond timings, Levenshtein scores and live Morse sequences.
13. THE Design_System SHALL define spacing tokens xxs=4, xs=8, sm=12, md=16, lg=24, xl=32, touchMin=56, edgeActionHeight=72, radiusMd=14 and radiusLg=20, all in dp.
14. THE Design_System SHALL provide `static ThemeData build(AppThemeMode mode)` in `app_theme.dart` that injects AppColorPalette into ThemeData.extensions and styles FilledButton, OutlinedButton, Slider, Card and NavigationBar.
15. THE Haptic_Signatures SHALL provide pure builders activityStart(int index) for index 1 to 4, resetSwipeBuzz() producing 1200 ms at amplitude 230, and categoryPrefix(TactileCategory), each returning the same output for the same input with no side effects.
16. THE Haptic_Signatures SHALL define Category_Prefix patterns as alternating vibrate and pause durations in ms: dosage double sharp tap [45,70,45], hazard rapid triple [50,50,50,50,50], price rising double pulse (two pulses, the second at higher amplitude than the first), and room single firm knock [70].
17. IF activityStart receives an index outside 1 to 4, THEN THE Haptic_Signatures SHALL throw an argument error and emit no haptic output.
18. THE PulseNav_App SHALL produce no audio output for any interaction.
19. WHEN the user presses any control, THE PulseNav_App SHALL emit a tactile confirmation within 50 ms of the press.
20. IF haptic hardware is unavailable, THEN THE PulseNav_App SHALL complete the pressed control's action without error and show a visible state change on that control within 100 ms.
21. WHEN a TactileReadResult reaches the AI_Reader_Provider or the `tracking` flag of the telemetry changes, THE PulseNav_App SHALL announce the distilled text with its category, or the tracking change, to assistive technology through a semantics live region within 500 ms.
22. THE Live_Reader_Screen SHALL show the CameraX preview in the left pane through a Flutter Texture, SHALL exclude the preview from the accessibility tree, and SHALL expose a text description of the camera and tracking state (for example "Camera active, finger tracked") with the ROI and fingertip reticle overlay drawn on top.
23. THE AI Distillation Card SHALL show the distilled text, the category as an icon plus text, the Morse preview, the route (on-device or cloud) as an icon plus text, the confidence, and a Replay control of at least 72dp height that replays the last result and increments replayCount in the recorded ScanSessionRecord.
24. THE Design_System SHALL keep text contrast at least 4.5:1 in the Light and Dark palettes, and every screen SHALL render without overflow at a font scale of 200 percent.
25. THE PulseNav_App SHALL provide a bottom NavigationBar at least 72dp high with the four primary destinations (Live Tactile Reader, Learn Morse Drill, Calibration and Sensitivity, Practice Decks and Caregiver Sync), SHALL emit the Activity-Start Haptic Signature on each switch, and SHALL give each destination a Semantics label in a logical focus order.
26. THE Native_Bridge SHALL report the preview geometry (upright width, upright height and the clockwise rotation in degrees to apply to the preview texture) to Flutter on request and SHALL emit an updated preview event on every change of that geometry.
27. THE Live_Reader_Screen SHALL render the preview texture rotated and sized from the reported preview geometry, with the aspect ratio of the upright frame for the current orientation, letterboxed rather than cropped, and SHALL draw the ROI box and fingertip reticle from normalized telemetry in the same box as the picture so that they line up with it.
28. WHEN the viewport width changes because the device orientation changes, THE Adaptive_Shell SHALL choose Mobile_Reader_Layout or Tablet_Split_Layout from the current viewport width, so that a phone in landscape at 600dp or wider uses Tablet_Split_Layout, and THE PulseNav_App SHALL preserve in-progress screen and session state across the layout change.
29. THE Haptic_Signatures SHALL provide a pure builder tryDeepVerifyHint() producing two pulses of 300 ms at amplitude 200 separated by one 150 ms gap, returning the same output for the same input with no side effects, and this pattern SHALL differ from every activityStart pattern, from resetSwipeBuzz() and from the haptic error pattern.
30. WHEN a Low_Confidence_Result reaches the AI_Reader_Provider, THE AI Distillation Card SHALL show the message "Could not read. Try Deep Verify" with an icon in place of the distilled text, and THE PulseNav_App SHALL announce that message to assistive technology through a semantics live region within 500 ms.

### Requirement 3: Offline-First Cloud Firestore and Data Models

**User Story:** As a user, I want preferences, decks and learning logs stored locally and synced when online, so that the app works in Airplane Mode.

#### Acceptance Criteria

1. THE Firestore_Service SHALL enable offline persistence with persistenceEnabled true and a cache size of at least 100 MB or unlimited, so that preferences, starter decks and learning logs can be read and written in Airplane Mode. (REQ-02.1)
2. WHEN connectivity returns after offline writes, THE Firestore_Service SHALL sync all pending local writes within 30 seconds. (REQ-02.1)
3. THE PulseNav_App SHALL implement every Datamodel in `lib/datamodels/` as an immutable class with `Map<String, dynamic> toJson()`, `factory fromJson(Map<String, dynamic> json)` and `copyWith(...)`. (REQ-02.2)
4. WHEN a Datamodel is parsed from JSON with missing fields, legacy fields, null values or values of the wrong type, THE Datamodel SHALL use the default value for each affected field and SHALL NOT throw. (REQ-02.2)
5. FOR ALL valid Datamodel instances, fromJson(toJson(instance)) SHALL produce an instance equal to the original (round-trip property). (REQ-02.2)
6. THE Document_Paths in `lib/services/document_paths.dart` SHALL be the only source of Firestore collection and document paths used by the PulseNav_App. (REQ-02.3)
7. THE Document_Paths SHALL resolve user(uid) to `users/$uid`, tactilePrefs(uid) to `users/$uid/settings/tactile_prefs`, learningProfile(uid) to `users/$uid/learning/morse_profile`, scanSessions(uid) and scanSession(uid,id) to `users/$uid/scan_sessions` and `users/$uid/scan_sessions/$id`, drillAttempts(uid) and drillAttempt(uid,id) to `users/$uid/drill_attempts` and `users/$uid/drill_attempts/$id`, practiceDecks(uid) and practiceDeck(uid,id) to `users/$uid/practice_decks` and `users/$uid/practice_decks/$id`, weeklySummaries(uid) to `users/$uid/weekly_summaries`, sharedDecks() to `shared_decks`, and sharedDeck(code) to `shared_decks/$code`. (REQ-02.3)
8. THE PulseNav_App SHALL define UserProfile with uid, optional displayName (max 100 characters), isAnonymous, visionHearingProfile (deafblindTotal, deafblindResidualVision, caregiverHelper, hackathonJudge), optional pairedCaregiverUid, onboardingDrillCompleted, createdAt and lastActiveAt.
9. THE PulseNav_App SHALL define TactilePreferences with morseUnitMs (default 80, range 60..250), intraCharGapMultiplier (default 1.0), interLetterGapMultiplier (default 3.0, range 3.0..6.0), wordGapMultiplier (default 7.0, range 7.0..10.0), dotAmplitude (default 220, range 100..255), dashAmplitude (default 255, range 120..255), wordBoundaryThudEnabled (default true), alignmentHapticsEnabled (default true), categoryPrefixEnabled (default true) and themeMode (light, dark, highContrast).
10. WHEN a TactilePreferences numeric value is parsed outside its range, THE Datamodel SHALL clamp it to the nearest range bound.
11. THE PulseNav_App SHALL define TactileReadResult and ScanSessionRecord with id, readingMode (spell, smartGlance), rawOcrSnippet (max 500 characters), distilledText (uppercase, 1 to 3 words), morsePreview (for example ".-. --- --- -- / ....- ----- ..---"), category (label, price, dosage, room, hazard, general), confidence (0.0 to 1.0), inferenceSource (onDevice, inCloud, deepVerifyCloud, deterministicFallback), modelId (String: the cloud model name when inference ran in the cloud (for example "gemini-3.8-flash" or "gemini-4-hydrogen"), "on-device" when the On_Device_Model ran, empty for deterministicFallback), inferenceMode (the Inference_Mode used), onDeviceStatus (AVAILABLE, DOWNLOADABLE, DOWNLOADING or UNAVAILABLE at request time), escalationReason (none, lowConfidence, handwriting, deepVerify, onDeviceError, quotaExceeded, offline), latencyMs (0 or greater), wasOffline, replayCount (0 or greater) and createdAt.
12. THE PulseNav_App SHALL define MorseLearningProfile with curriculumOrder (default A,F,K,M,O,T,I,S,B,C,D,E,G,H,J,L,N,P,Q,R,U,V,W,X,Y,Z), currentBlockIndex (0..8, 3 letters per block), currentPhase (introduce, practice, blockTest, repetitionPhase), unlockedLetters, letterStats as Map<String, LetterMastery>, confusionMatrix, completedSentences, adaptiveFocusLetters and totalPracticeSeconds (0 or greater).
13. THE PulseNav_App SHALL define LetterMastery with attempts, correct (0 to attempts), totalResponseMs and lastPracticedAt.
14. THE PulseNav_App SHALL store the Confusion_Matrix as Map<String, Map<String, int>> mapping expected letter to responded letter and count (1 or greater), for example {'L': {'F': 4}}.
15. THE PulseNav_App SHALL define DrillAttempt with id, deckId, drillType (quickstart, blockLetter, repetition, wordRecognition, sentenceExercise, touchPlayback), expectedText, respondedText, isExactMatch, normalizedLevenshtein (0.0 to 1.0), wordLength, responseDurationMs (0 or greater), playbackReplays (0 or greater), unitMsUsed and timestamp.
16. THE PulseNav_App SHALL define PracticeDeck with id, title (max 100 characters), description (max 500 characters), prompts (1 to 50 prompts, each 1 to 3 words), targetLetters, sourceType (builtIn, caregiverCurated, aiAdaptive, touchRecorded), optional shareCode and updatedAt.
17. THE PulseNav_App SHALL define TelemetryFrame and AppRemoteConfig with full fromJson and toJson.
18. THE Firestore_Service SHALL provide typed generic methods watchDocument, setDocument, updateDocument, watchCollection and queryCollection.
19. WHEN commitDrillAttempt(uid, attempt, updatedProfile) is called, THE Firestore_Service SHALL write the DrillAttempt and the updated MorseLearningProfile in one batched write.
20. IF the commitDrillAttempt batched write fails, THEN THE Firestore_Service SHALL write neither document, SHALL leave the stored profile unchanged, and SHALL return an error to the caller.
21. WHEN recordScanSession(uid, record) is called, THE Firestore_Service SHALL write the ScanSessionRecord to Document_Paths.scanSession(uid, record.id).
22. WHEN importCaregiverDeckByCode(uid, shareCode) is called and `shared_decks/{shareCode}` exists, THE Firestore_Service SHALL copy that deck into the practice_decks collection of that uid.
23. IF importCaregiverDeckByCode is called with a shareCode that has no shared deck, THEN THE Firestore_Service SHALL create no document and SHALL return a not-found error.

### Requirement 4: Zero-Friction Firebase Auth and App Check

**User Story:** As a Deafblind user, I want to start reading with no sign-in step, so that I am never blocked by email forms or CAPTCHAs.

#### Acceptance Criteria

1. WHEN Auth_Service.ensureSignedIn() runs at startup and currentUser is null, THE Auth_Service SHALL call signInAnonymously() without showing any sign-in screen, form or CAPTCHA and without requiring user input. (REQ-03.1)
2. IF the device has no connectivity on the first-ever launch, THEN THE Auth_Service SHALL enter a local guest state in which reading features remain usable, and SHALL retry signInAnonymously() within 10 seconds after connectivity is restored. (REQ-03.1)
3. IF signInAnonymously() fails while online, THEN THE Auth_Service SHALL keep the local guest state, retry up to 3 times at least 5 seconds apart, and SHALL NOT display a blocking error dialog. (REQ-03.1)
4. WHEN a caregiver or multi-device user links an EmailAuthProvider or GoogleAuthProvider credential, THE Auth_Service SHALL call user.linkWithCredential(credential) so that the uid and all Firestore subcollections are preserved. (REQ-03.2)
5. IF linkWithCredential fails, THEN THE Auth_Service SHALL keep the user signed in with the existing anonymous uid, leave Firestore data unchanged, and show a message that linking failed. (REQ-03.2)
6. THE PulseNav_App SHALL show account-linking controls only in the Settings screen and the Caregiver Decks screen.
7. WHEN PulseNavApplication.onCreate() runs in a debug build, THE Application_Class SHALL call Firebase.initialize and install DebugAppCheckProviderFactory.getInstance() before any Firebase AI Logic request. (REQ-03.3)
8. WHEN PulseNavApplication.onCreate() runs in a release build, THE Application_Class SHALL install PlayIntegrityAppCheckProviderFactory before any Firebase AI Logic request. (REQ-03.3)
9. WHEN App_Check_Service.initialize() runs in Flutter, THE App_Check_Service SHALL activate App Check with the debug provider in debug builds and the Play Integrity provider in release builds. (REQ-03.3)
10. THE PulseNav_App SHALL add `firebase-appcheck-debug` only to the debug build variant, so that release builds contain no debug provider.
11. THE PulseNav_App SHALL contain no App Check debug tokens, production tokens or other secrets in any file tracked by Git. (REQ-03.3)
12. THE PulseNav_App SHALL rely on App Check being enforced for Firebase AI Logic, Cloud Firestore and Remote Config, and IF an App Check token cannot be obtained, THEN THE Hybrid_Extractor SHALL treat cloud inference as unavailable and use the on-device or deterministic path.
13. WHILE the app runs a debug build, THE PulseNav_App SHALL work with Firebase AI Logic under App Check enforcement using a debug token registered in the Firebase console, so that judges can run the debug build.

### Requirement 5: Firebase Remote Config

**User Story:** As a user in Airplane Mode, I want the app to start instantly with sensible defaults, so that reading is never delayed by the network.

#### Acceptance Criteria

1. WHEN Remote_Config_Service.initialize() runs, THE Remote_Config_Service SHALL call setDefaults(...) with all compiled defaults from criterion 4 before exposing any config state, and SHALL then start fetchAndActivate() asynchronously without blocking startup. (REQ-04.1)
2. WHEN initialize() runs while the device is offline, THE Remote_Config_Service SHALL expose the compiled defaults within 100 ms without waiting for any network response.
3. IF fetchAndActivate() fails or takes longer than 10 seconds, THEN THE Remote_Config_Service SHALL keep serving the compiled defaults or the last activated values, and SHALL NOT throw to the caller or delay startup.
4. THE AppRemoteConfig SHALL define the keys morse_unit_ms (int, default 80), morse_min_perceptible_ms (int, default 60), enable_cloud_fallback (bool, default true), max_distilled_words (int, default 2, valid 1 to 3), alignment_tick_interval_ms (int, default 400), learning_block_pass_rate (double, default 1.0), cloud_fallback_model (string, default "gemini-3.8-flash"), deep_verify_model (string, default "gemini-4-hydrogen") and ai_inference_mode (string, default "PREFER_ON_DEVICE").
5. WHEN a fetched cloud_fallback_model, deep_verify_model or ai_inference_mode value is activated, THE PulseNav_App SHALL use it for the next inference request without an app update.
6. IF a fetched cloud_fallback_model value is not one of gemini-3.8-flash or gemini-3.5-flash-lite, or a fetched deep_verify_model value is not one of gemini-4-hydrogen or gemini-3.8-flash, or a fetched ai_inference_mode value is not one of PREFER_ON_DEVICE, ONLY_ON_DEVICE or PREFER_IN_CLOUD, THEN THE AppRemoteConfig SHALL use that key's compiled default.
7. THE AppRemoteConfig SHALL NOT accept any deprecated Gemini 2.x model name as a value for cloud_fallback_model or deep_verify_model.
8. WHERE enable_cloud_fallback is false, THE PulseNav_App SHALL use Inference_Mode ONLY_ON_DEVICE for Smart Glance regardless of ai_inference_mode.
9. WHERE a TactilePreferences value exists for morseUnitMs or interLetterGapMultiplier, THE PulseNav_App SHALL use the TactilePreferences value instead of the Remote Config value. (REQ-04.2)
10. THE PulseNav_App SHALL clamp every effective morseUnitMs value to at least morse_min_perceptible_ms.
11. IF a fetched max_distilled_words value is outside 1 to 3, THEN THE AppRemoteConfig SHALL use the default 2.
12. WHERE no stored TactilePreferences exist for the user (a guest without a uid, or before seeding), THE PulseNav_App SHALL use the effective Remote Config morse_unit_ms, clamped to 60..250 and to at least morse_min_perceptible_ms, as the morse unit, and a saved user value SHALL always win.
13. WHEN TactilePreferences are seeded for the first time, THE PulseNav_App SHALL set morseUnitMs to the effective Remote Config morse_unit_ms, clamped to 60..250 and to at least morse_min_perceptible_ms.
14. THE PulseNav_App repository SHALL contain a Remote Config template file `remoteconfig.template.json` at the workspace root that defines all 9 keys of criterion 4, each with its compiled default, except cloud_fallback_model, which SHALL be `gemini-3.5-flash-lite` (a value on the allow-list of criterion 6).
15. THE PulseNav_App repository SHALL contain a `remoteconfig` entry in `firebase.json` that points to `remoteconfig.template.json`, so that `firebase deploy --only remoteconfig` publishes the template.
16. THE PulseNav_App SHALL keep `gemini-3.8-flash` as the compiled default of cloud_fallback_model, so that the published template value applies only after a successful fetch.

### Requirement 6: Firebase AI Logic Hybrid Inference

**User Story:** As a Deafblind user, I want dense labels distilled into 1-2 short words, so that a single motor delivers the key information fast.

#### Acceptance Criteria

1. THE PulseNav_App SHALL depend on `com.google.firebase:firebase-ai:18.2.0` and `com.google.firebase:firebase-ai-ondevice:16.0.0-beta08`, and SHALL set minSdk to at least 26.
2. THE Hybrid_Extractor SHALL send every Smart Glance and cloud-escalation-eligible request, other than Deep_Verify requests, through one GenerativeModel created with Firebase.ai(backend = GenerativeBackend.googleAI()).generativeModel(modelName = cloud_fallback_model, onDeviceConfig = OnDeviceConfig(mode = Inference_Mode)), with Inference_Mode PREFER_ON_DEVICE by default, so that the SDK runs the request on the On_Device_Model when it is available and on the Cloud_Fallback_Model otherwise.
3. THE Hybrid_Extractor SHALL NOT bypass the SDK's routing by choosing on-device or cloud from its own checkStatus() result; checkStatus() SHALL be used only to start the model download, warm up the model, and report status.
4. WHEN the app starts in the foreground, THE Hybrid_Extractor SHALL call FirebaseAIOnDevice.checkStatus(), and IF the status is DOWNLOADABLE, THEN THE Hybrid_Extractor SHALL start FirebaseAIOnDevice.download() immediately and report DownloadStarted, DownloadInProgress, DownloadCompleted and DownloadFailed states to Flutter over the telemetry EventChannel.
5. WHEN the status is AVAILABLE, THE Hybrid_Extractor SHALL call warmUp() on the on-device extension before the first Smart Glance request.
6. IF FirebaseAIOnDevice.checkStatus() returns UNAVAILABLE or DOWNLOADING (for example on a device without AICore support such as the Redmi Note 14), THEN THE Hybrid_Extractor SHALL still send the request through the PREFER_ON_DEVICE GenerativeModel, the request SHALL complete in the cloud without an exception reaching Flutter, and the result SHALL record inferenceSource inCloud.
7. IF the device is offline AND the On_Device_Model is not available, THEN THE Hybrid_Extractor SHALL skip the network request and return the deterministic fallback.
8. WHEN Inference_Mode is ONLY_ON_DEVICE and the On_Device_Model is not available, THE Hybrid_Extractor SHALL catch the SDK exception, return the deterministic fallback, and report the failure reason to Flutter.
9. WHEN any inference request completes, THE Hybrid_Extractor SHALL emit a route event on the telemetry EventChannel containing: requested Inference_Mode, on-device status at request time, actual route reported by the response (onDevice, inCloud, deepVerifyCloud or deterministicFallback), cloud model name, escalation reason (none, lowConfidence, handwriting, deepVerify, onDeviceError, quotaExceeded, offline), latency in ms, and App Check provider (debug or playIntegrity).
10. WHEN any inference request completes, THE Hybrid_Extractor SHALL write one Logcat line with tag PulseNavHybrid containing the same route fields.
11. WHERE the build is a debug build, THE Calibration_Screen SHALL provide a local Inference_Mode override with the values PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD and ONLY_IN_CLOUD for demonstrating routing; the override SHALL apply to the next request, SHALL not be written to Remote Config or Firestore, and SHALL reset on app restart.
12. THE Live_Reader_Screen SHALL show the on-device model state.
13. WHEN the user performs a two-finger double-tap in Smart_Glance_Mode, or Spell_Mode detects noisy OCR tokens, THE Hybrid_Extractor SHALL send one single-turn generateContent request containing a text prompt plus at most one Bitmap (the Context_Crop for Smart_Glance_Mode, the ROI Bitmap for noisy OCR tokens in Spell_Mode, and the full-frame Bitmap for Deep_Verify requests), with temperature 0.1 and a response schema for structured JSON output. (REQ-05.1)
14. WHILE the device is offline and the On_Device_Model is AVAILABLE, THE Hybrid_Extractor SHALL complete Smart Glance distillation and OCR cleanup on-device.
15. WHEN extraction succeeds, THE Hybrid_Extractor SHALL return JSON matching the schema {"distilledText": string, "category": enum label|price|dosage|room|hazard|general, "confidence": number 0.0 to 1.0}, for example {"distilledText": "TAKE 2 PILLS", "category": "dosage", "confidence": 0.94}. (REQ-05.2)
16. THE Hybrid_Extractor SHALL prompt the model to return 1 to 2 uppercase Morse-friendly words, never more than max_distilled_words (max 3), and to expand ambiguous symbols, for example "mg" to "MG", "$" to "USD" and "1/2" to "HALF".
17. THE Hybrid_Extractor SHALL keep each request under 4000 tokens and SHALL cap output at 256 tokens.
18. THE Hybrid_Extractor SHALL send prompts in English.
19. WHEN a response is returned, THE Hybrid_Extractor SHALL read from the response whether on-device or in-cloud inference was used, and SHALL set inferenceSource to onDevice or inCloud (deepVerifyCloud for a Deep_Verify cloud request) and modelId accordingly.
20. WHERE enable_cloud_fallback is true, WHILE the device is online, WHEN on-device confidence is below 0.65 or handwriting is detected, THE Hybrid_Extractor SHALL resend the request with Inference_Mode ONLY_IN_CLOUD to the Cloud_Fallback_Model (default `gemini-3.8-flash`) with the same Bitmap and OCR text as the first request.
21. WHEN the user triggers Deep_Verify (a long press of 800 ms with two fingers in Smart_Glance_Mode, or the edge-anchored Deep Verify button) on a dense multi-column document, prescription or receipt, THE AI_Reader_Provider SHALL call runSmartGlance with deepVerify true.
22. WHEN runSmartGlance is called with deepVerify true, THE Hybrid_Extractor SHALL send one single-turn request with the full-frame Bitmap and the full OCR text through a GenerativeModel created with modelName = deep_verify_model (default `gemini-4-hydrogen`) and Inference_Mode PREFER_IN_CLOUD, and SHALL return the same JSON schema with distilledText of at most 3 words.
23. WHEN a Deep_Verify request runs in the cloud, THE Hybrid_Extractor SHALL record inferenceSource deepVerifyCloud, modelId deep_verify_model and escalationReason deepVerify.
24. WHILE the device is offline, WHEN Deep_Verify is triggered and the On_Device_Model is AVAILABLE, THE Hybrid_Extractor SHALL let the SDK run the request on-device (PREFER_IN_CLOUD fallback), truncating the OCR text so the request stays under 4000 tokens, and SHALL record inferenceSource onDevice and escalationReason deepVerify.
25. IF Deep_Verify is triggered while offline and the On_Device_Model is not available, THEN THE Hybrid_Extractor SHALL skip the network request and return the deterministic fallback with escalationReason offline.
26. IF a Deep_Verify cloud request fails or takes longer than 15000 ms, THEN THE Hybrid_Extractor SHALL return the deterministic fallback.
27. IF a cloud request fails or takes longer than 10000 ms (15000 ms for Deep_Verify), THEN THE Hybrid_Extractor SHALL return the on-device result, or the deterministic fallback if no on-device result exists.
28. IF AICore returns ErrorCode.BUSY, THEN THE Hybrid_Extractor SHALL retry with exponential backoff (starting at 200 ms, at most 3 retries) within the 1500 ms on-device budget, and then fall back.
29. IF AICore returns ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED, THEN THE Hybrid_Extractor SHALL stop on-device requests until the next app start and use the cloud or deterministic path.
30. IF on-device inference fails, takes longer than 1500 ms, or is unsupported, AND cloud inference is disabled, offline or unavailable, THEN THE Hybrid_Extractor SHALL return within 10 ms a deterministic fallback: the highest-confidence cleaned ML Kit OCR token (uppercase, alphanumeric only), category "general", inferenceSource deterministicFallback. (REQ-05.4)
31. WHILE the app is in the background, THE Hybrid_Extractor SHALL NOT start on-device inference requests.
32. THE Hybrid_Extractor SHALL NOT use multi-turn chat, tools or function calling, the Live API, server prompt templates or countTokens.
33. WHEN a TactileReadResult that is not a Low_Confidence_Result reaches Flutter, THE AI_Reader_Provider SHALL play the matching Category_Prefix if categoryPrefixEnabled is true, then pulse distilledText in Morse, then record a ScanSessionRecord including inferenceSource and modelId through Firestore_Service. (REQ-05.3)
34. THE Hybrid_Extractor SHALL NOT call any deprecated Gemini 2.x model.
35. THE PulseNav_App SHALL define a Gradle property `aiBackend` with the values `googleAI` (default) and `vertexAI`, and SHALL expose the effective value to Kotlin as the string `BuildConfig.AI_BACKEND`.
36. WHEN `BuildConfig.AI_BACKEND` is `googleAI`, THE Hybrid_Extractor SHALL create its GenerativeModel instances with `GenerativeBackend.googleAI()` (Gemini Developer API); WHEN `BuildConfig.AI_BACKEND` is `vertexAI`, THE Hybrid_Extractor SHALL create them with `GenerativeBackend.agentPlatform()` (the Agent Platform Gemini API, formerly Vertex AI, which requires the Blaze plan). The value name `vertexAI` is kept as the property and wire value and means the Agent Platform backend.
37. IF `aiBackend` is set to a value other than `googleAI` or `vertexAI`, THEN THE PulseNav_App SHALL use `googleAI` and SHALL write one debug-level Logcat line naming the rejected value.
38. THE Hybrid_Extractor SHALL use the same OnDeviceConfig(mode), model names, routing, Deep_Verify behavior and App Check handling for both AI backends, so that the backend is the only difference between the two builds.
39. THE Hybrid_Extractor SHALL include the field `aiBackend` (googleAI or vertexAI) in every route event and in every PulseNavHybrid Logcat line.
40. THE PulseNav_App SHALL ship with `aiBackend` set to `googleAI`, and the `vertexAI` option SHALL exist only to run the app on a temporary short-lived Google Cloud lab project that uses Agent Platform credits.
41. WHEN the Firebase project is switched (for example from a lab project to a personal project), THE PulseNav_App SHALL require only these steps and no code change beyond the `aiBackend` property: replace `android/app/google-services.json`, regenerate `lib/firebase_options.dart` with `flutterfire configure`, register the App Check debug token in the new project, and enable Firebase AI Logic (Gemini Developer API) in the new project.
42. THE `pulsenav/README.md` SHALL document the `aiBackend` property and the Firebase project switching steps from criterion 41.
43. WHEN a hybrid request fails or exceeds its time limit, THE Hybrid_Extractor SHALL write one additional `PulseNavHybrid` Logcat line at WARN level that names the failure kind (timeout, busy, quotaExceeded, other), the exception class name, the first 120 characters of the exception message with no OCR text, prompt text, tokens or API keys, and the elapsed time and phase (first call or resend), and this line SHALL NOT replace the single route line per request.
44. THE Hybrid_Extractor SHALL send Smart Glance requests (cloud_fallback_model) with the model's thinking disabled or minimal (thinking budget 0, or the thinking level of criterion 56) so that the full 256 output tokens are available for the JSON answer and the 10000 ms cloud limit can be met, and SHALL send Deep Verify requests (deep_verify_model) with a low thinking level or a bounded thinking budget that fits the 15000 ms limit and leaves the output budget for the JSON answer. THE Hybrid_Extractor SHALL set maxOutputTokens to the answer budget plus the thinking budget: 256 for Smart Glance (thinking budget 0), and 1280 for Deep Verify (1024 thinking budget plus 256 answer budget), because thinking tokens count against maxOutputTokens.
45. WHEN a Smart_Glance_Mode request that is not a Deep_Verify request is made and Landmark_8 is tracked, THE Finger_OCR_Analyzer SHALL provide a Context_Crop anchored above Landmark_8 with a width of about 60 percent of the upright frame width and a height of about 35 percent of the upright frame height, clamped to the frame.
46. WHEN a Smart_Glance_Mode request that is not a Deep_Verify request is made and Landmark_8 is not tracked, THE Finger_OCR_Analyzer SHALL provide the full upright frame as the Context_Crop.
47. WHEN a Smart_Glance_Mode request that is not a Deep_Verify request is made, THE Finger_OCR_Analyzer SHALL run ML Kit Text Recognition over the same region as the Context_Crop at request time, and THE Hybrid_Extractor SHALL send the full recognized text, truncated by PromptBuilder to its character budget, together with the Context_Crop Bitmap.
48. THE ScanSessionRecord rawOcrSnippet of a Smart_Glance_Mode request SHALL hold the request-time OCR text of criterion 47, truncated to at most 500 characters.
49. WHEN a Low_Confidence_Result reaches the AI_Reader_Provider, THE AI_Reader_Provider SHALL play the Try_Deep_Verify_Hint instead of the Category_Prefix and instead of pulsing the distilled text in Morse.
50. WHEN a Low_Confidence_Result reaches the AI_Reader_Provider, THE AI_Reader_Provider SHALL still record the ScanSessionRecord through Firestore_Service.
51. WHEN a Deep_Verify result reaches the AI_Reader_Provider, THE AI_Reader_Provider SHALL handle it under criterion 33 regardless of its confidence or distilled text.
52. WHILE the application process lifecycle state, as reported by ProcessLifecycleOwner, is STARTED or RESUMED, THE Hybrid_Extractor SHALL treat the app as foreground, so that a visible app is never treated as background under criterion 31.
53. WHEN the Hybrid_Extractor calls the model gateway, THE Hybrid_Extractor SHALL pass an explicit purpose, Smart Glance or Deep Verify, instead of letting the gateway infer the purpose from the Inference_Mode.
54. WHEN the model gateway builds or selects a GenerativeModel, THE model gateway SHALL take the thinking configuration, maxOutputTokens and model cache key from the explicit purpose of criterion 53 and the model name.
55. IF a cloud request fails or takes longer than its time limit while no on-device run happened (the on-device status is not AVAILABLE, or the Inference_Mode is ONLY_IN_CLOUD), THEN THE Hybrid_Extractor SHALL record escalationReason none instead of onDeviceError.
56. THE Hybrid_Extractor SHALL choose the thinking configuration and maxOutputTokens of every cloud request through the pure function `ThinkingPolicy.forRequest(purpose, modelName)`, and for a Smart Glance request SHALL use thinking level MINIMAL when the model name contains `flash-lite`, thinking budget 0 for every other model name, and maxOutputTokens 256; this refines the Smart Glance thinking budget of criterion 44, because `gemini-3.5-flash-lite` rejects thinking budget 0 with HTTP 400 and `gemini-3.8-flash` rejects thinking level MINIMAL.
57. THE Hybrid_Extractor SHALL send every Deep Verify request with thinking budget 1024 and maxOutputTokens 1280, whatever the model name.
58. WHERE the firebase-ai 18.2.0 `thinkingConfig` builder has no thinking-level setter, THE Hybrid_Extractor SHALL send a Smart Glance request for a model name containing `flash-lite` with no thinking config.
59. IF a cloud request that carried a thinking config fails with an invalid-argument error (a ServerException for HTTP 400 INVALID_ARGUMENT), THEN THE Hybrid_Extractor SHALL retry that request once with no thinking config within the same cloud time limit as the first call (10000 ms for Smart Glance, 15000 ms for Deep Verify) and SHALL write one `PulseNavHybrid` Logcat line `thinkingRetry model=<name> reason=invalidArgument`.
60. THE Hybrid_Extractor SHALL make at most one thinking retry per request, and THE model gateway SHALL include the thinking variant (configured or none) in its model cache key so that a retry model is never shared with the normal model.

### Requirement 7: Point-to-Read Finger Alignment, ML Kit OCR and Morse Haptic Engine

**User Story:** As a Deafblind user, I want to point at printed text and feel it as Morse, so that I can read labels independently.

#### Acceptance Criteria

1. WHILE the camera pipeline is active, THE Finger_OCR_Analyzer SHALL process the CameraX stream at 15 to 30 FPS, track Landmark_8 with MediaPipe Hand Landmarker, and place the ROI 15 to 40 px above Landmark_8, measured at the Reference_Height and scaled under criterion 24.
2. WHEN a frame has an ROI, THE Finger_OCR_Analyzer SHALL extract the word or line inside it with ML Kit Text Recognition v2 on-device.
3. WHILE no text is detected within the ROI or within 40 px of it, THE Haptics_Engine SHALL emit no alignment pulses.
4. WHILE text is detected above or below the finger and the finger is not locked, THE Haptics_Engine SHALL emit a 20 ms tick at amplitude 60 every alignment_tick_interval_ms (default 400 ms).
5. WHEN the finger locks directly beneath text, THE Haptics_Engine SHALL emit a 50 ms snap at amplitude 160 and start Morse playback of that text within 100 ms after the snap.
6. WHERE alignmentHapticsEnabled is false, THE Haptics_Engine SHALL emit no alignment ticks or lock snaps.
7. IF Landmark_8 is lost for more than 500 ms or OCR returns no result, THEN THE Haptics_Engine SHALL stop alignment ticks and THE Live_Reader_Screen SHALL show a visible tracking-unavailable indicator until tracking resumes.
8. THE Morse_Codec and THE Haptics_Engine SHALL encode ITU International Morse for A to Z, 0 to 9 and the punctuation . , ? / -.
9. IF text contains a character outside the supported set, THEN THE Morse_Codec SHALL skip it, treat it as a word boundary, and still encode all supported characters.
10. THE Haptics_Engine SHALL render a dot as 1T on at dotAmplitude (default 220), a dash as 3T on at dashAmplitude (default 255), the gap between symbols of a letter as 1T off, and the gap between letters as interLetterGapMultiplier times T off (default 3T, up to 6T).
11. WHERE wordBoundaryThudEnabled is true, WHEN a word boundary is reached, THE Haptics_Engine SHALL emit a 30 ms soft thud at amplitude 70 followed by wordGapMultiplier times T off (default 7T).
12. FOR ALL strings of 1 to 200 supported characters, THE Morse_Codec SHALL produce the same timing and amplitude sequence as THE Haptics_Engine for identical parameters.
13. WHEN Live_Reader_Screen is shown, THE Live_Reader_Screen SHALL render the Judge Visual Telemetry Overlay: live camera preview, a highlighted Landmark_8 fingertip reticle and the OCR ROI box, updated every analyzed frame. (REQ-06.1)
14. WHILE Live_Reader_Screen is shown, THE Live_Reader_Screen SHALL show status pills for OFFLINE / AIRPLANE MODE (updated within 1 second of a connectivity_plus change), ON-DEVICE vs CLOUD FALLBACK vs DEEP VERIFY (with on-device model state: AVAILABLE, DOWNLOADING, DOWNLOADABLE or UNAVAILABLE), and SPELL vs SMART GLANCE. (REQ-06.1)
15. WHILE Morse playback is active, THE Oscilloscope SHALL animate the dot/dash timeline within 20 ms of each EventChannel pulse start and end, and SHALL display the raw OCR text and the Morse string (for example • — •). (REQ-06.1)
16. WHILE Spell_Mode is active, WHEN the user single-taps the screen or holds the finger locked on a word with under 10 px movement for 800 ms, THE PulseNav_App SHALL pulse that word in Morse. (REQ-06.2)
17. WHEN the user taps during Morse playback, THE PulseNav_App SHALL call stopHaptics() within 50 ms, emit no further pulses, and allow playback to be triggered again. (REQ-06.2)
18. WHILE Live_Reader_Screen is shown, THE Live_Reader_Screen SHALL show a Hybrid Routing Inspector panel (in the right pane of Tablet_Split_Layout, and as an expandable panel in Mobile_Reader_Layout) that displays the on-device model status, the configured Inference_Mode, the cloud model name, and, for the last request, the actual route, escalation reason and latency in ms, and that shows Deep_Verify requests together with their route.
19. WHEN a route event arrives, THE Live_Reader_Screen SHALL update the Hybrid Routing Inspector within 200 ms and SHALL keep a scrollable history of the last 20 route events.
20. THE Hybrid Routing Inspector SHALL show route and status as text labels with icons, not color alone, and SHALL expose them through Semantics.
21. WHEN the physical device orientation changes, THE Finger_OCR_Analyzer SHALL update the target rotation of the CameraX Preview and ImageAnalysis use cases within 500 ms, derived from the physical device orientation and not only from the display rotation so that it also works while the system orientation lock is on, WITHOUT stopping or rebinding the camera pipeline, so that landmark tracking and OCR keep receiving upright frames and the telemetry coordinates stay normalized to the upright frame.
22. THE Finger_OCR_Analyzer SHALL define the ROI direction in the upright frame, so that the ROI lies above the fingertip as the user sees the screen in every orientation.
23. THE Finger_OCR_Analyzer SHALL request an ImageAnalysis target resolution of about 1280x720, so that CameraX picks the closest supported resolution, while keeping the 15 to 30 FPS of criterion 1 and the 5 ms analysis-thread limit of requirement 1.3.
24. THE Finger_OCR_Analyzer SHALL define the ROI offsets (15 to 40 px above Landmark_8) and the ROI width (160 px) for the Reference_Height of 720 px, and SHALL scale them linearly by the ratio of the actual upright frame height to the Reference_Height, so that the ROI covers the same physical area at any analysis resolution.

### Requirement 8: Research-Backed Adaptive Morse Learning and Drill Mode

**User Story:** As a Deafblind learner, I want an eyes-free, research-based Morse course that adapts to my mistakes, so that I can learn vibration Morse quickly.

#### Acceptance Criteria

1. WHEN the user first completes onboarding, THE Learn_Morse_Screen SHALL offer a Quickstart lasting no more than 2 minutes that teaches E, T and A, then the words AT and EAT.
2. THE Learn_Morse_Screen SHALL progress through the Plaisier (2020) 3-letter blocks in order: A,F,K; M,O,T; I,S,B; C,D,E; G,H,J; L,N,P; Q,R,U; V,W,X; Y,Z.
3. THE Learn_Morse_Screen SHALL run each block as Introduce (vibrate and label each letter), then Practice (each letter twice in random order with corrective haptic feedback within 200 ms of a wrong answer), then Block Test.
4. WHEN the Block Test accuracy is at least learning_block_pass_rate (default 1.0), THE Learn_Morse_Screen SHALL unlock the next block and update unlockedLetters and currentBlockIndex.
5. IF the user answers incorrectly in a Practice Drill or Block Test, THEN THE Learn_Morse_Screen SHALL emit the 1200 ms error buzz, replay the correct letter's Morse pattern once, and keep the current block active. (REQ-07.2)
6. WHEN a Block Test ends below learning_block_pass_rate, THE Learn_Morse_Screen SHALL restart the Block Test in a new random order and SHALL NOT unlock the next block. (REQ-07.2)
7. WHEN every second block is completed, THE Learn_Morse_Screen SHALL run a cumulative repetition phase presenting each unlocked letter at least once in semi-random order.
8. THE Learn_Morse_Screen SHALL provide a progressive sentence drill that advances from single letters to the words THE, CAT and EATS, then to the sentence "THE CAT EATS THE CAKE".
9. THE Three_Zone_Keypad SHALL occupy the bottom 50% of the screen as three full-height edge-anchored zones with no gaps: Left DOT, Center SUBMIT/SPACE, Right DASH.
10. WHEN the user presses the Left zone, THE Three_Zone_Keypad SHALL emit a 1T dot vibration and append a dot; WHEN the user presses the Right zone, THE Three_Zone_Keypad SHALL emit a 3T dash vibration and append a dash.
11. WHEN the user taps the Center zone, THE Three_Zone_Keypad SHALL emit a 100 ms neutral tick, submit the current letter on a single tap, and insert a word space on a double tap within 300 ms.
12. WHEN the user swipes right-to-left on the Three_Zone_Keypad, THE Three_Zone_Keypad SHALL clear the current letter input, keep submitted letters, and emit a 1200 ms sustained buzz at amplitude 230.
13. WHEN the user taps the top half of the Learn_Morse_Screen, THE Learn_Morse_Screen SHALL replay the target prompt in Morse within 200 ms.
14. WHERE Play Suffix Only is enabled, WHEN the user requests a replay, THE Learn_Morse_Screen SHALL replay only the letters not yet entered.
15. WHEN a drill prompt is completed, THE Learning_Metrics SHALL compute Normalized_Levenshtein_Distance as levenshtein(expected, responded) / expected.length clamped to 0..1, and SHALL increment the Confusion_Matrix cell for each substituted character, including the high-risk pairs L/F and G/J. (REQ-07.1)
16. WHEN a drill answer is submitted, THE PulseNav_App SHALL save the DrillAttempt and updated MorseLearningProfile through Firestore_Service.commitDrillAttempt.
17. THE Learn_Morse_Screen SHALL provide a Playback / Familiar-Text Mode in which each tap advances to and pulses the next phrase from a familiar-text or caregiver deck without typing. (REQ-07.3)
18. THE Learn_Morse_Screen SHALL provide Touch Recording that captures press-and-hold timing at 10 ms resolution for up to 60 seconds and replays the user's own rhythm as vibration. (REQ-07.3)
19. WHEN the user adjusts morseUnitMs (60 to 250 ms) or interLetterGapMultiplier (3.0x to 6.0x) on the Calibration_Screen, THE Calibration_Screen SHALL save the value to TactilePreferences and apply it to the next playback. (REQ-06.3)
20. WHEN the user taps the edge-anchored "Test Sample Word (EAT)" button on the Calibration_Screen, THE Calibration_Screen SHALL pulse EAT in Morse with the current settings within 100 ms. (REQ-06.3)

### Requirement 9: On-Device Learning Services and Caregiver Deck Sharing

**User Story:** As a learner or caregiver, I want starter content, adaptive decks, shared decks and weekly summaries to work from the app itself, so that everything works offline with no custom backend.

#### Acceptance Criteria

1. WHEN Auth_Service first obtains a uid and `users/{uid}/learning/morse_profile` does not exist, THE PulseNav_App SHALL seed default tactile_prefs, a morse_profile with Block 0 unlocked letters ["A","F","K"], and two starter practice_decks titled "2-Min Quickstart: A, T, E" and "MIO Sentence: THE CAT EATS THE CAKE" in one batched write that also succeeds offline. (REQ-08.2)
2. IF the seeding batch fails, THEN THE PulseNav_App SHALL write none of the seed documents and SHALL retry seeding on the next app start.
3. WHEN the user requests an adaptive deck or completes a Block Test, THE Adaptive_Deck_Generator SHALL read the local MorseLearningProfile and select the top 3 highest-error letters and the top 3 confused pairs from the Confusion_Matrix (for example L<->F, G<->J). (REQ-08.3)
4. THE Adaptive_Deck_Generator SHALL generate deckSize prompts (default 10, integer 1 to 20) of 2-letter and 3-letter words, up to maxWordLength (default 3, integer 2 to 3), using only unlocked letters and weighted toward the confused pairs. (REQ-08.3)
5. IF the profile has fewer than 3 error letters or no confused pairs, THEN THE Adaptive_Deck_Generator SHALL build the deck from available data and unlocked letters and return shorter focus lists without error.
6. FOR ALL generated decks, every prompt SHALL contain only unlocked letters and SHALL be 2 to maxWordLength letters long.
7. WHEN an adaptive deck is generated, THE PulseNav_App SHALL write it to `users/{uid}/practice_decks/adaptive_current` with sourceType aiAdaptive and update adaptiveFocusLetters in the same batched write. (REQ-08.3)
8. WHEN a caregiver publishes a deck or a user imports a deck by shareCode, THE PulseNav_App SHALL validate that the deck has 1 to 20 prompts and each prompt has 1 to 3 words of uppercase A-Z and 0-9 characters. (REQ-08.4)
9. IF deck validation fails, THEN THE PulseNav_App SHALL identify the first invalid prompt to the user and write nothing.
10. WHEN validation passes, THE PulseNav_App SHALL copy the deck between `shared_decks/{code}` and `users/{uid}/practice_decks/` through Firestore_Service. (REQ-08.4)
11. THE Security_Rules SHALL allow a user to read and write only documents under `users/{uid}` where uid equals request.auth.uid.
12. THE Security_Rules SHALL allow any signed-in user to read `shared_decks/{code}`, allow creation only when the creator uid is stored in the document and prompts satisfy the criterion 8 limits, and allow update or delete only by the creator.
13. WHEN the Caregiver Decks screen opens or a new 7-day week begins, THE Weekly_Summary_Calculator SHALL compute, from local drill_attempts of the past 7 days, the average response latency, 2-letter vs 3-letter word accuracy and Levenshtein improvement trend, and write them to `users/{uid}/weekly_summaries/{weekId}`. (REQ-08.6)
14. FOR ALL sets of drill attempts, THE Weekly_Summary_Calculator SHALL produce accuracies from 0 to 100 and SHALL produce the same summary for the same inputs.
15. THE PulseNav_App SHALL contain no Cloud Functions or other custom server code.
