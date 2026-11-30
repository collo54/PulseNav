# Implementation Plan: PulseNav Tactile Reader

## Overview

The plan follows the build sequence in the requirements. Phase 1 (tasks 1 to 2) covers the scaffold, package migration, theme, layouts, channels and volume keys. Phase 2 (tasks 3 to 4) adds datamodels, document paths, Firestore, Auth, App Check and Remote Config. Phase 3 (tasks 5 to 6) adds the Kotlin haptics, OCR analyzer, hybrid extractor with SDK-owned routing, the Oscilloscope and the Hybrid Routing Inspector. Phase 4 (tasks 7 to 8) adds learning mode, adaptive decks, weekly summaries, caregiver decks, Security Rules and the README.

Implementation languages are fixed by the design: Dart (Flutter, Riverpod) and Kotlin (Android). Property-based tests use `kiri_check` with `flutter_test` for Dart and Kotest property testing for Kotlin. Pure logic modules are built early in each phase, and each design property is its own optional test sub-task. Every property test runs at least 100 iterations (200 for Properties 8 and 14), set through the kiri_check `maxExamples` option of `property(...)`, and carries the tag comment `// Feature: pulsenav-tactile-reader, Property N: <title>`.

Requirement references use the form `N.M` for Requirement N, acceptance criterion M.

## Tasks

- [x] 1. Phase 1: Scaffold, package migration, theme, layouts, channels and volume keys
  - [x] 1.1 Migrate the Android package from com.pulsenav.pulsenav to com.pulsenav.app
    - In `android/app/build.gradle.kts` set `namespace` and `applicationId` to `com.pulsenav.app` and `minSdk = 26`
    - Move `MainActivity.kt` to `android/app/src/main/kotlin/com/pulsenav/app/` and update its `package` line; delete the old `com/pulsenav/pulsenav` directory
    - Update the main, debug and profile `AndroidManifest.xml` files: remove old package references, register `android:name=".PulseNavApplication"`, add `CAMERA` and `VIBRATE` permissions (the optional `READ_CONTACTS` of the incoming-message-reader spec is the only later exception)
    - Create empty `bridge/`, `haptics/`, `vision/`, `ai/` packages and a minimal `PulseNavApplication.kt` that calls `FirebaseApp.initializeApp`
    - Document in a code comment or checklist that the new Firebase app registration, `google-services.json` and `flutterfire configure` output are done by hand and not committed with secrets
    - _Requirements: 1.1, 1.15, 6.1_

  - [x] 1.2 Add dependencies, Apache-2.0 license and test tooling
    - Gradle (`android/app/build.gradle.kts`): Firebase BoM 35.2.0 (matches firebase_core 5.2.0), `com.google.firebase:firebase-ai:18.2.0` and `com.google.firebase:firebase-ai-ondevice:16.0.0-beta08`; `firebase-appcheck-debug` as `debugImplementation` only and `firebase-appcheck-playintegrity` as `releaseImplementation`
    - Gradle: CameraX 1.7.0 (core, camera2, lifecycle), MediaPipe `tasks-vision:1.2.3`, ML Kit `text-recognition:16.0.1`, `kotlinx-coroutines-android` 1.11.0
    - Gradle: Kotest `kotest-property` and `kotest-runner-junit5` 6.2.7 with `useJUnitPlatform()`, and the `copyMorseParityGolden` Gradle copy task that copies `test/golden/morse_parity.json` into `src/test/resources` (skipped until the golden file exists)
    - In `pubspec.yaml` add Riverpod, firebase_core, firebase_auth, cloud_firestore, firebase_remote_config, firebase_app_check, connectivity_plus; add `kiri_check` as a dev dependency pinned exactly to 1.4.0 (SDK ^3.4.0); add no audio plugins
    - Create `pulsenav/LICENSE` with the Apache-2.0 text and `test/support/generators.dart` as an empty shared generators file
    - Firebase project configuration: use the lab project `fbailogic26vrt-3039` (Android app `com.pulsenav.app`), logged in with the lab account; place `google-services.json` in `android/app/`; run `flutterfire configure --project=fbailogic26vrt-3039 --platforms=android --android-package-name=com.pulsenav.app --yes` to generate `lib/firebase_options.dart` (both files are git-ignored); apply the `com.google.gms.google-services` Gradle plugin
    - After a Flutter SDK upgrade, re-activate the CLI with `dart pub global activate flutterfire_cli`; do not run `firebase init` in `pulsenav/` (rules and Remote Config files are created at the workspace root in later tasks)
    - Note: the Firebase MCP server is configured in `.kiro/settings/mcp.json` with command `firebase` and args `mcp` (global Firebase CLI); until the lab credits expire, development uses the lab project with `aiBackend=vertexAI` (the value selects `GenerativeBackend.agentPlatform()`, the Agent Platform Gemini API formerly called Vertex AI)
    - _Requirements: 1.16, 2.18, 4.10, 6.1, 6.35, 6.40_

  - [x] 1.3 Create json helpers and the strict channel event models
    - Create `datamodels/json_helpers.dart` with `readInt`, `readDouble` (NaN and infinity give the fallback), `readBool`, `readString`, `readEnum`, `readList`, `readTime`
    - Create `datamodels/telemetry_frame.dart` (`TelemetryFrame`, `RoiRect`, `AlignmentState`, `MorseSymbol`) with strict `tryParse`, tolerant `fromJson`, `toJson` and `copyWith`
    - Create `datamodels/route_event.dart` with `RouteEvent`, `RouteKind`, `EscalationReason`, `InferenceModeName`, `OnDeviceStatus`, `AppCheckProviderName`, strict `tryParse` and `toJson`
    - Create the `OnDeviceModelEvent` model for `"model"` events
    - _Requirements: 1.13, 1.14, 3.3, 3.17, 6.9_

  - [ ]* 1.4 Write property test for telemetry frame validation
    - **Property 5: Telemetry frame validation discards invalid events**
    - In `test/services/telemetry_parse_test.dart`; also assert a mixed stream yields exactly the valid sub-sequence in order
    - **Validates: Requirements 1.13, 1.14**

  - [ ]* 1.5 Write property test for route event parsing
    - **Property 27: Route event round trip and strict parsing**
    - In `test/datamodels/route_event_test.dart`
    - **Validates: Requirements 6.9**

  - [x] 1.6 Implement the Design_System tokens, theme and Theme_Provider
    - Create `ui/app_colors.dart` (`AppColorPalette` ThemeExtension with all 17 non-null fields and the Light, Dark and High-Contrast palettes), `ui/app_typography.dart` (tabular figures helper), `ui/app_spacing.dart` (spacing, `touchMin` 56, `edgeActionHeight` 72, radii)
    - Create `ui/app_theme.dart` with `static ThemeData build(AppThemeMode mode)` that injects the palette extension and styles FilledButton, OutlinedButton, Slider, Card and NavigationBar; High-Contrast uses 2dp borders
    - Create `providers/theme_provider.dart` supporting light, dark and highContrast
    - _Requirements: 2.1, 2.2, 2.3, 2.8, 2.9, 2.10, 2.11, 2.12, 2.13, 2.14_

  - [ ]* 1.7 Write unit tests for design tokens
    - Palette hex values, all fields non-null in every palette, contrast ratio of `#FFD600` on `#000000` at least 14.8:1, spacing tokens, tabular figures on timing text
    - _Requirements: 2.3, 2.8, 2.9, 2.10, 2.11, 2.12, 2.13_

  - [x] 1.8 Implement Haptic_Signatures pure builders
    - Create `ui/morse_haptic_signatures.dart` with `activityStart(int index)` (throws `ArgumentError` outside 1..4), `resetSwipeBuzz()` (1200 ms at 230) and `categoryPrefix(TactileCategory)` with the dosage, hazard, price and room patterns
    - _Requirements: 2.4, 2.15, 2.16, 2.17_

  - [ ]* 1.9 Write property test for haptic signature builders
    - **Property 9: Haptic signature builders**
    - In `test/ui/haptic_signatures_test.dart`
    - **Validates: Requirements 2.4, 2.15, 2.16, 2.17**

  - [x] 1.10 Implement Kotlin ArgValidator and MorseUnit (pure)
    - Create `bridge/ArgValidator.kt` with `Ok`/`Invalid` results for `pulseMorse`, `pulseRawWaveform` (equal list lengths, non-negative timings, amplitudes 0..255), `setReadingMode`, `runSmartGlance` (including optional `deepVerify`, `cloudModel`, `inferenceMode`, `inferenceModeOverride`) and `setVolumeKeysActive`
    - Create `bridge/MorseUnit.kt` with `step(current, delta)` that stays within 60..250
    - No Android imports in either file
    - _Requirements: 1.5, 1.6, 1.9, 1.10, 1.11, 1.12_

  - [ ]* 1.11 Write property test for command argument validation
    - **Property 24: Command argument validation**
    - `bridge/ArgValidatorPropertyTest.kt` (Kotest)
    - **Validates: Requirements 1.12**

  - [x] 1.12 Retired: property test for volume key unit stepping
    - Property 23 is retired and this test is never written: volume keys no longer change `morseUnitMs` (requirements 1.5 and 1.6 were rewritten), and task 9.18 deletes `MorseUnit.kt`. Property 37 (volume key press decision) replaces it
    - _Requirements: 1.5, 1.6_

  - [x] 1.13 Implement Native_Bridge_Service (Dart)
    - Create `services/native_bridge_service.dart` with `bindChannels()` (throws `NativeBridgeUnavailableException`), `startCameraPipeline()` (false within 5 s on failure), `stopCameraPipeline()`, `pulseMorse`, `pulseRawWaveform`, `pulseAlignmentTick`, `stopHaptics`, `runSmartGlance` (with `deepVerify`, `cloudModel`, `inferenceMode`, `inferenceModeOverride`), `setReadingMode`, `setVolumeKeysActive`
    - Expose `telemetry` (valid frames only), `modelEvents` and `routeEvents` streams that drop malformed events without throwing
    - Create `core/app_exceptions.dart` with all exception types in the design
    - _Requirements: 1.1, 1.2, 1.7, 1.8, 1.9, 1.10, 1.11, 1.12, 1.13, 1.14, 1.15_

  - [x] 1.14 Implement the Kotlin bridge, MainActivity lifecycle and volume keys
    - Create `bridge/PulseNavBridge.kt` binding MethodChannel `com.pulsenav.app/commands` and EventChannel `com.pulsenav.app/telemetry`; validate every call with `ArgValidator` and return `invalid_arguments` with no side effect
    - Implement `volumeKeysActive`, `setVolumeKeysActive`, `handleVolumeKey` (adjust by 10 ms through `MorseUnit.step`, emit a channel event, suppress the volume popup, one haptic tick at a bound) and `shutdownHardware()`
    - Update `MainActivity.kt` to host the bridge, intercept `onKeyDown`, and call `shutdownHardware()` from `onPause()` and `onDestroy()` (vibrator cancel and CameraX unbind within 200 ms)
    - Camera, haptics and AI delegates are interfaces here and are wired in phase 3; `startCameraPipeline` completes false within 5 s when no camera is available
    - _Requirements: 1.1, 1.3, 1.4, 1.5, 1.6, 1.8, 1.11, 1.12_

  - [x] 1.15 Implement Adaptive_Shell and layouts
    - Create `layouts/adaptive_shell.dart` (below 600dp renders `MobileReaderLayout`, 600dp and above renders `TabletSplitLayout`), `layouts/mobile_reader_layout.dart` and `layouts/tablet_split_layout.dart` with left pane (camera and ROI overlay) and right pane (Oscilloscope, AI Distillation Card, Quick Controls, inspector slot) placeholders
    - Create a shared accessible control wrapper with 56x56dp hit area, 72dp edge actions, a `Semantics` label and a non-color state indicator
    - _Requirements: 2.5, 2.6, 2.7_

  - [x] 1.16 Implement main.dart startup, tactile confirmation and navigation haptics
    - Create `main.dart` and `providers/app_startup_provider.dart` that bind channels first; on failure stay on the initialization screen with an on-screen message and a Flutter `HapticFeedback` error pattern, and never open the camera screen
    - Add a press helper that emits tactile confirmation within 50 ms and shows a visible state change within 100 ms when haptic hardware is unavailable
    - Emit the Activity-Start Haptic Signature on navigation to each primary destination; add no audio output anywhere
    - _Requirements: 1.1, 1.2, 2.4, 2.7, 2.18, 2.19, 2.20_

  - [ ]* 1.17 Write widget tests for the shell and startup
    - `AdaptiveShell` at 599dp and 600dp, 56x56dp hit targets and semantics labels, startup stays on the initialization screen when `bindChannels` throws, no audio packages in `pubspec.lock`
    - _Requirements: 1.2, 2.5, 2.6, 2.7, 2.18_

- [x] 2. Checkpoint - Phase 1
  - Run `flutter test` and `./gradlew :app:testDebugUnitTest` and ensure all tests pass, ask the user if questions arise.

- [x] 3. Phase 2: Datamodels, paths, Firestore, Auth, App Check and Remote Config
  - [x] 3.1 Implement the remaining immutable datamodels
    - Create `user_profile.dart`, `tactile_preferences.dart` (with clamping), `tactile_read_result.dart`, `scan_session_record.dart`, `morse_learning_profile.dart` (with `LetterMastery`), `drill_attempt.dart`, `practice_deck.dart`, `app_remote_config.dart`
    - Each has `const` constructors, value equality, `toJson()`, tolerant `fromJson` using the json helpers, and `copyWith`; timestamps are ISO-8601 UTC strings in `toJson`
    - Create `core/app_constants.dart` with `kBlocks` (AFK, MOT, ISB, CDE, GHJ, LNP, QRU, VWX, YZ), the default curriculum order and compiled Remote Config defaults
    - Enforce invariants: string length limits, distilledText upper-case 1 to 3 words, confidence 0..1, `correct` in 0..attempts, confusion counts at least 1, prompts 1 to 50
    - _Requirements: 3.3, 3.4, 3.8, 3.9, 3.10, 3.11, 3.12, 3.13, 3.14, 3.15, 3.16, 3.17_

  - [ ]* 3.2 Write property test for datamodel JSON round trip
    - **Property 1: Datamodel JSON round trip**
    - `test/datamodels/roundtrip_test.dart` with generators in `test/support/generators.dart`
    - **Validates: Requirements 3.3, 3.5, 3.17**

  - [ ]* 3.3 Write property test for tolerant parsing
    - **Property 2: Tolerant parse never throws and restores invariants**
    - `test/datamodels/tolerant_parse_test.dart`
    - **Validates: Requirements 3.4, 3.8, 3.11, 3.12, 3.13, 3.14, 3.15, 3.16**

  - [ ]* 3.4 Write property test for TactilePreferences clamping
    - **Property 3: TactilePreferences numeric clamping**
    - `test/datamodels/tactile_preferences_clamp_test.dart` including NaN and infinity
    - **Validates: Requirements 3.9, 3.10, 8.19**

  - [x] 3.5 Implement Document_Paths
    - Create `services/document_paths.dart` with every path function in the design, including `weeklySummary`
    - _Requirements: 3.6, 3.7_

  - [ ]* 3.6 Write property test for document paths
    - **Property 4: Document paths match their templates**
    - `test/services/document_paths_test.dart`
    - **Validates: Requirements 3.7**

  - [x] 3.7 Implement AppRemoteConfig parsing and RemoteConfigResolver (pure)
    - Add `AppRemoteConfig.fromRemote` with exact, case-sensitive allow-lists and ranges per key (including `deep_verify_model` and `ai_inference_mode`; no Gemini 2.x names)
    - Create `core/ai_orchestrator.dart` with `RemoteConfigResolver` (`effectiveInferenceMode`, `resolveInferenceMode(rc, override)`, `effectiveMorseUnitMs`, `effectiveInterLetterGap`); `enable_cloud_fallback == false` forces `ONLY_ON_DEVICE`
    - _Requirements: 5.4, 5.5, 5.6, 5.7, 5.8, 5.9, 5.10, 5.11, 6.11_

  - [ ]* 3.8 Write property test for Remote Config allow-list fallback
    - **Property 17: Remote Config allow-list fallback**
    - `test/services/remote_config_parse_test.dart`
    - **Validates: Requirements 5.4, 5.6, 5.7, 5.11**

  - [ ]* 3.9 Write property test for effective configuration resolution
    - **Property 18: Effective configuration resolution**
    - `test/core/effective_config_test.dart`
    - **Validates: Requirements 5.8, 5.9, 5.10**

  - [ ]* 3.10 Write property test for debug override resolution
    - **Property 30: Debug override resolution is never persisted**
    - `test/core/inference_override_resolver_test.dart`; also assert a fresh `inferenceModeOverrideProvider` starts `null` once task 5.26 adds it
    - **Validates: Requirements 6.11**

  - [x] 3.11 Implement Remote_Config_Service and provider
    - Create `services/remote_config_service.dart` and `providers/remote_config_provider.dart`: `setDefaults` first, expose defaults within 100 ms offline, run `fetchAndActivate()` unawaited with a 10 s timeout, keep defaults or last activated values on failure, publish changes so the next request uses new values
    - _Requirements: 5.1, 5.2, 5.3, 5.5_

  - [x] 3.12 Implement Firestore_Service
    - Create `services/firestore_service.dart` with offline settings (`persistenceEnabled: true`, unlimited cache), typed `watchDocument`, `setDocument`, `updateDocument`, `watchCollection`, `queryCollection`
    - Implement `commitDrillAttempt` (one batch, neither document on failure, error returned), `recordScanSession`, `seedIfNeeded` (one batch with prefs, profile with A, F, K and the two starter decks), `writeAdaptiveDeck` (one batch updating `adaptiveFocusLetters`), `publishSharedDeck`, `importCaregiverDeckByCode` (throws `DeckNotFoundException`, creates nothing when missing)
    - _Requirements: 3.1, 3.2, 3.18, 3.19, 3.20, 3.21, 3.22, 3.23, 9.1, 9.2, 9.7, 9.10_

  - [x] 3.13 Implement Auth_Service and provider
    - Create `services/firebase_auth_service.dart` and `providers/auth_provider.dart`: anonymous sign-in with no UI, local guest state offline, retry within 10 s of reconnect, up to 3 online retries at least 5 s apart with no blocking dialog, `linkEmail` and `linkGoogle` through `linkWithCredential` that keep the uid on failure and surface a failure message
    - _Requirements: 4.1, 4.2, 4.3, 4.4, 4.5_

  - [x] 3.14 Implement App Check in Dart and Kotlin
    - Create `services/app_check_service.dart` (debug provider in debug, Play Integrity in release)
    - Complete `PulseNavApplication.kt` to call `Firebase.initialize` and install the factory from `AppCheckFactoryProvider` before any AI request; add `src/debug/kotlin/.../AppCheckFactoryProvider.kt` (debug provider) and `src/release/kotlin/.../AppCheckFactoryProvider.kt` (Play Integrity)
    - Add `.gitignore` entries for `*.token` and debug token files; no tokens or secrets in tracked files
    - _Requirements: 4.7, 4.8, 4.9, 4.10, 4.11, 4.12, 4.13_

  - [x] 3.15 Wire preferences, startup order and seeding
    - Create `providers/preferences_provider.dart` (watch `tactile_prefs`, clamp, write) and extend `appStartupProvider` to run: bind channels, App Check, Remote Config defaults, Auth, then seeding when `morse_profile` is missing; a failed seed retries on the next start
    - Show account-linking controls only in the Caregiver Decks screen (the Tune tab Account card is removed; hook the linking entry point here; the screen is built in task 7.17)
    - _Requirements: 4.6, 5.9, 9.1, 9.2_

  - [ ]* 3.16 Write service tests with fakes and the emulator
    - Auth: anonymous sign-in at start, 3 retries, guest state, linking failure keeps uid; Remote Config: defaults before fetch completes, timeout path, change stream
    - Firestore (Emulator Suite): `commitDrillAttempt` atomicity with an injected failure, seeding writes exactly four documents, `importCaregiverDeckByCode` copy and not-found, offline writes sync after reconnect
    - _Requirements: 3.2, 3.19, 3.20, 3.22, 3.23, 4.1, 4.2, 4.3, 4.5, 5.1, 5.2, 5.3, 9.1, 9.2_

- [x] 4. Checkpoint - Phase 2
  - Run `flutter test` and `./gradlew :app:testDebugUnitTest` and ensure all tests pass, ask the user if questions arise.

- [x] 5. Phase 3: Haptics, OCR analyzer, hybrid extractor, Oscilloscope and Routing Inspector
  - [x] 5.1 Implement the Dart Morse_Codec (pure)
    - Create `core/morse_codec.dart` with `MorseSegment`, `MorseTiming` (including `fromPreferences`), `MorseCodec` table for A to Z, 0 to 9 and `. , ? / -`, `normalizeToWords` (unsupported characters become word boundaries), `toMorseString`, `buildSegments`, `toWaveform` (leading 0, merged off segments, half-away-from-zero rounding) and `decode`
    - _Requirements: 7.8, 7.9, 7.10, 7.11, 7.12_

  - [ ]* 5.2 Write property test for Morse encode/decode round trip
    - **Property 6: Morse encode/decode round trip with unsupported characters**
    - `test/core/morse_codec_roundtrip_test.dart`
    - **Validates: Requirements 7.8, 7.9**

  - [ ]* 5.3 Write property test for Dart waveform timing formulas
    - **Property 7: Waveform timing formulas**
    - `test/core/morse_codec_timing_test.dart`
    - **Validates: Requirements 7.10, 7.11**

  - [x] 5.4 Implement Kotlin MorseWaveform (pure)
    - Create `haptics/MorseWaveform.kt` with `MorseParams`, `Waveform`, `normalizeToWords` and `build`, using the same rules and rounding as the Dart codec; no Android imports
    - _Requirements: 7.8, 7.9, 7.10, 7.11, 7.12_

  - [ ]* 5.5 Write property test for Kotlin waveform timing formulas
    - **Property 7: Waveform timing formulas**
    - `haptics/MorseWaveformPropertyTest.kt` (Kotest)
    - **Validates: Requirements 7.10, 7.11**

  - [ ]* 5.6 Write parity tests for Dart and Kotlin waveforms
    - **Property 8: Dart and Kotlin waveform parity**
    - Dart test generates at least 500 cases plus hand-written edge cases into `test/golden/morse_parity.json` only with `--update-goldens`; a Dart test asserts the codec reproduces every entry; `haptics/MorseParityTest.kt` asserts `MorseWaveform.build` matches every entry; 200 iterations for the generated part
    - **Validates: Requirements 7.12**

  - [x] 5.7 Implement ResponseParser, PromptBuilder and ExtractionSchema (pure Kotlin)
    - Create `ai/ResponseParser.kt` (returns null on any violation; upper-case 1 to `maxWords` words with `maxWords <= 3`; category and confidence normalized; never throws), `ai/PromptBuilder.kt` (English, 1 to 2 uppercase Morse-friendly words, symbol expansion, 6000-character budget with OCR text truncated first) and `ai/ExtractionSchema.kt` (JSON schema for distilledText, category, confidence)
    - _Requirements: 6.15, 6.16, 6.17, 6.18, 6.24_

  - [ ]* 5.8 Write property test for extraction response normalization
    - **Property 19: Extraction response normalization**
    - `ai/ResponseParserPropertyTest.kt` (Kotest)
    - **Validates: Requirements 6.15, 6.16**

  - [x] 5.9 Implement route types, RoutePolicy, EscalationPolicy and RouteLogFormatter (pure Kotlin)
    - Create `ai/RouteTypes.kt` (`InferenceModeName`, `OnDeviceStatus`, `Route`, `EscalationReason`, `Preflight`, `ModeClamp`, `RouteEvent`)
    - Create `ai/RoutePolicy.kt` with `preflight` (skip with `Offline` when offline and status is not AVAILABLE or mode is ONLY_IN_CLOUD) and `clampMode` (quota and background clamp to ONLY_IN_CLOUD, ONLY_ON_DEVICE unchanged); `ai/EscalationPolicy.kt` with `decide` (never for Deep Verify or non-onDevice routes; Handwriting wins over LowConfidence); `ai/RouteLogFormatter.kt` producing the `PulseNavHybrid` line with all seven route fields and no OCR or prompt text
    - Neither policy reads `checkStatus()` to pick a route
    - _Requirements: 6.3, 6.7, 6.9, 6.10, 6.20, 6.25, 6.29, 6.31, 4.12_

  - [ ]* 5.10 Write property test for cloud escalation decision
    - **Property 20: Cloud escalation decision**
    - `ai/EscalationPolicyPropertyTest.kt` (Kotest)
    - **Validates: Requirements 6.20, 6.21, 6.22, 4.12**

  - [x] 5.11 Implement BackoffSchedule and DeterministicFallback (pure Kotlin)
    - Create `ai/BackoffSchedule.kt` (`delaysMs(maxRetries, startMs)`, default 200, 400, 800, stops within the 1500 ms budget) and `ai/DeterministicFallback.kt` (highest-confidence cleaned token, upper-case alphanumeric, category general, source deterministicFallback, empty modelId, empty text when no usable token)
    - Define `OcrToken`, `ExtractorOptions` and `ExtractionResult` as in the design
    - _Requirements: 6.28, 6.30_

  - [ ]* 5.12 Write property test for BUSY backoff schedule
    - **Property 22: BUSY backoff schedule**
    - `ai/BackoffSchedulePropertyTest.kt` (Kotest)
    - **Validates: Requirements 6.28**

  - [ ]* 5.13 Write property test for deterministic fallback
    - **Property 21: Deterministic fallback**
    - `ai/DeterministicFallbackPropertyTest.kt` (Kotest)
    - **Validates: Requirements 6.30**

  - [x] 5.14 Implement the AlignmentStateMachine (pure Kotlin)
    - Create `vision/AlignmentStateMachine.kt` emitting `Tick`, `Snap` and `TrackingLost`: no events when `alignmentHapticsEnabled` is false or no text within 40 px, ticks spaced by at least `alignment_tick_interval_ms`, tracking lost after 500 ms without Landmark_8
    - _Requirements: 7.3, 7.4, 7.5, 7.6, 7.7_

  - [ ]* 5.15 Write property test for alignment haptics gating
    - **Property 25: Alignment haptics gating**
    - `vision/AlignmentStateMachinePropertyTest.kt` (Kotest)
    - **Validates: Requirements 7.3, 7.4, 7.6, 7.7**

  - [x] 5.16 Implement RouteRingBuffer (pure Dart)
    - Create `core/route_ring_buffer.dart`: immutable, capacity 20, `add`, `oldestFirst`, `last`
    - _Requirements: 7.19_

  - [ ]* 5.17 Write property test for the routing inspector buffer
    - **Property 28: Routing inspector buffer is bounded and ordered**
    - `test/core/route_ring_buffer_test.dart`
    - **Validates: Requirements 7.19**

  - [x] 5.18 Implement TactileReaderHaptics
    - Create `haptics/TactileReaderHaptics.kt`: `playMorse` (category prefix then waveform, thud and gap rules), `playRaw`, `alignmentTick` (20 ms at 60; 50 ms snap at 160), `cancel`; no-op when `hasVibrator()` is false
    - Morse playback starts within 100 ms after the lock snap
    - _Requirements: 7.4, 7.5, 7.6, 7.10, 7.11, 2.16, 2.20_

  - [x] 5.19 Implement FingerOcrAnalyzer
    - Create `vision/FingerOcrAnalyzer.kt`: CameraX `ImageAnalysis` with `STRATEGY_KEEP_ONLY_LATEST` at 15 to 30 FPS, MediaPipe Hand Landmarker for Landmark_8, ROI 15 to 40 px above it, ML Kit Text Recognition v2 inside the ROI, feeding `AlignmentStateMachine`
    - Offload JSON encoding and event emission so the analysis thread is blocked for no more than 5 ms per frame; emit `TelemetryFrame` payloads within 100 ms of the triggering event; expose the full-frame Bitmap for Deep Verify
    - _Requirements: 1.3, 7.1, 7.2, 7.3, 7.7, 6.13, 6.22_

  - [x] 5.20 Implement the real HybridModelGateway, OnDeviceAdmin and probes
    - Create `ai/HybridModelGateway.kt` (interface plus the real implementation that builds `Firebase.ai(backend = GenerativeBackend.googleAI()).generativeModel(modelName, generationConfig, onDeviceConfig = OnDeviceConfig(mode))` with temperature 0.1, 256 output tokens, JSON response schema), caches models by `(modelName, mode)`, drops old entries when a configured name changes, and reads the route from the SDK response
    - Create `ai/OnDeviceAdmin.kt` (`checkStatus`, `download`, `warmUp(modelName: String)`, status reporting only, download states to the EventChannel) and the `ConnectivityProbe`, `ForegroundProbe` and `AppCheckProbe` (`val providerName: String`, `suspend fun tokenOk(): Boolean`) interfaces with Android implementations
    - Use `@OptIn(PublicPreviewAPI::class)`; no chat, tools, Live API, templates or `countTokens`; no Gemini 2.x names
    - Add pure `ai/AiBackendSelector.kt` with `resolve(String)` (exact match `googleAI` or `vertexAI`, anything else gives `googleAI`) and `wireName`; log one debug-level `PulseNavHybrid` line naming a rejected value
    - In `build.gradle.kts` add the Gradle property `aiBackend` (default `googleAI`) mapped to `buildConfigField("String", "AI_BACKEND", ...)`; fall back to `googleAI` for unknown values
    - In the gateway select `GenerativeBackend.googleAI()` or `GenerativeBackend.agentPlatform()` (the Agent Platform Gemini API, formerly Vertex AI; needs the Blaze plan; the `vertexAI` value name is kept as the property and wire value) from `AiBackendSelector.resolve(BuildConfig.AI_BACKEND)`; keep everything else identical for both backends
    - Add `aiBackend` to `RouteEvent` (Dart `route_event.dart`, optional on parse with default `googleAI`, and Kotlin `RouteTypes.kt`), to the route event JSON and to the `RouteLogFormatter` line (`aiBackend=<value>`)
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.13, 6.17, 6.19, 6.32, 6.34, 6.35, 6.36, 6.37, 6.38, 6.39, 6.40, 6.41_

  - [x] 5.21 Implement HybridTactileExtractor
    - Create `ai/HybridTactileExtractor.kt` following the design order: read status for reporting, apply the debug override only when `BuildConfig.DEBUG` (ignored for Deep Verify), `clampMode`, `preflight`, `gateway.generate` with BUSY retries and the 10000, 15000 and 1500 ms limits, `ResponseParser`, set source and `modelId` from the reported route, `EscalationPolicy.decide` with an `ONLY_IN_CLOUD` resend, fallbacks, and exactly one route event and one Logcat line (tag `PulseNavHybrid`) per request
    - Deep Verify path: `deep_verify_model`, `PREFER_IN_CLOUD`, full-frame Bitmap and full OCR text (truncated), records `deepVerifyCloud` or `onDevice` with reason `deepVerify`, never resent, fallback on failure or timeout over 15000 ms
    - Offline with no available on-device model skips the SDK and returns the fallback with reason `offline`; PER_APP_BATTERY_USE_QUOTA_EXCEEDED sets a process-wide flag; no on-device runs in the background; `ONLY_ON_DEVICE` exceptions return the fallback with `onDeviceError`; an unobtainable App Check token disables cloud use
    - _Requirements: 6.2, 6.3, 6.6, 6.7, 6.8, 6.9, 6.10, 6.14, 6.15, 6.16, 6.19, 6.20, 6.22, 6.23, 6.24, 6.25, 6.26, 6.27, 6.28, 6.29, 6.30, 6.31, 4.12_

  - [x] 5.22 Wire hardware, analyzer and extractor into the bridge
    - In `PulseNavBridge.kt` connect `startCameraPipeline` and `stopCameraPipeline`, `pulseMorse`, `pulseRawWaveform`, `pulseAlignmentTick`, `stopHaptics`, `setReadingMode` and `runSmartGlance` (returns the result map including route fields) to the real components
    - Stream `"frame"`, `"model"` and `"route"` events over the EventChannel at 15 to 30 FPS; call `OnDeviceAdmin` at foreground start (download when DOWNLOADABLE, warm up when AVAILABLE); release builds ignore `inferenceModeOverride`
    - Trigger a Smart Glance or noisy-OCR extraction with at most one ROI Bitmap per request
    - _Requirements: 1.3, 1.9, 1.10, 1.11, 6.4, 6.5, 6.9, 6.10, 6.13, 7.5_

  - [ ]* 5.23 Write fakes and JVM tests for the extractor with a fake gateway
    - Create `fakes/FakeHybridModelGateway` (scripted per mode and call number, `sdkLike(status, online)` helper, call counter), `FakeRouteReporter`, `FakeOnDeviceAdmin`, `FakeConnectivityProbe`, `FakeForegroundProbe`, `FakeAppCheckProbe`
    - `ai/HybridTactileExtractorTest.kt`: one example per row of the routing decision table, including on-device routes (AVAILABLE returns `onDevice` with modelId "on-device", offline AVAILABLE stays on-device, low confidence and handwriting resend with `ONLY_IN_CLOUD`, failed resend keeps the on-device result), status-to-action table of `OnDeviceAdmin`, BUSY retry loop, quota and background clamps, `ONLY_ON_DEVICE` exception, Deep Verify cases (online `deepVerifyCloud`, offline AVAILABLE on-device with truncated OCR, offline unavailable with zero gateway calls, 15000 ms timeout, never resent), and exactly one route event and one log line per request
    - `RouteLogFormatter` example test: line shape and no OCR or prompt text
    - _Requirements: 6.2, 6.3, 6.6, 6.7, 6.8, 6.9, 6.10, 6.14, 6.19, 6.20, 6.22, 6.23, 6.24, 6.25, 6.26, 6.27, 6.28, 6.29, 6.31_

  - [ ]* 5.32 Write AiBackendSelectorTest and the aiBackend log assertion
    - `ai/AiBackendSelectorTest.kt`: `resolve("googleAI")` is GoogleAI, `resolve("vertexAI")` is VertexAI, unknown values (for example "VERTEXAI", "other") and the empty string give GoogleAI; `wireName` returns the matching string
    - Extend the `RouteLogFormatter` example test to assert the line contains `aiBackend=googleAI` and `aiBackend=vertexAI` for the matching events
    - _Requirements: 6.35, 6.36, 6.37, 6.39_

  - [ ]* 5.24 Write property test for the pre-flight skip
    - **Property 29: Pre-flight skip when offline without an on-device model**
    - `ai/RoutePolicyPropertyTest.kt` (Kotest): `preflight` for every mode including `PREFER_IN_CLOUD`; the extractor with `FakeHybridModelGateway` returns `deterministicFallback` with reason `offline` and zero gateway calls
    - **Validates: Requirements 6.7, 6.25**

  - [ ]* 5.25 Write the Redmi Note 14 hybrid routing smoke test
    - Create `androidTest/.../ai/HybridRoutingSmokeTest.kt` that builds the real gateway with `PREFER_ON_DEVICE`, sends one request with a bundled sample ROI image, and asserts `requestedMode == PREFER_ON_DEVICE`, `onDeviceStatus` in `{UNAVAILABLE, DOWNLOADING}`, `actualRoute == inCloud`, `cloudModel == gemini-3.8-flash`, `escalationReason == none`, `appCheckProvider == debug`
    - When `checkStatus()` reports AVAILABLE, skip with `Assume` and run a second variant asserting `actualRoute == onDevice`
    - Document the run command (`./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.pulsenav.app.ai.HybridRoutingSmokeTest`), the need for network and a registered App Check debug token, and that it is excluded from CI (steps are added to the README in task 7.20)
    - _Requirements: 6.2, 6.6, 6.9, 4.13_

  - [x] 5.26 Implement AI_Reader_Provider and routing providers
    - Create `providers/ai_reader_provider.dart`: Spell tap or 800 ms hold under 10 px movement pulses the word, tap during playback calls `stopHaptics()` within 50 ms and allows replay, Smart Glance trigger, `triggerDeepVerify()` calling `runSmartGlance(deepVerify: true, cloudModel: deep_verify_model)` with a busy guard, resolved config and the debug override passed on each call
    - On a result: Category_Prefix when `categoryPrefixEnabled`, then `pulseMorse`, then `recordScanSession` with inferenceSource, modelId, inferenceMode, onDeviceStatus and escalationReason
    - Create `inferenceModeOverrideProvider` (in-memory, starts null, never persisted) and `providers/telemetry_provider.dart` (frames, connectivity, model state), and `routingInspectorProvider` holding a `RouteRingBuffer`, the last event and on-device model state, updated synchronously
    - _Requirements: 6.11, 6.21, 6.33, 7.14, 7.16, 7.17, 7.19, 5.5_

  - [x] 5.27 Implement the Oscilloscope, status pills and Live_Reader_Screen
    - Create `ui/widgets/morse_oscilloscope.dart` (animates dot and dash within 20 ms of each pulse start and end, shows raw OCR text and the Morse string), `ui/widgets/telemetry_badges.dart` (OFFLINE / AIRPLANE MODE within 1 s of a connectivity change, ON-DEVICE vs CLOUD FALLBACK vs DEEP VERIFY with model state, SPELL vs SMART GLANCE; icon plus text), `screens/live_reader_screen.dart` (camera preview, fingertip reticle, ROI box per frame, tracking-unavailable indicator, on-device model state)
    - (Live Reader is the only screen where a volume key starts Smart Glance or Deep Verify; `TactileKeyboardScreen` and its `ShowScreen` also set `volumeKeysActive` under the tactile-keyboard spec, as does `MessageReaderScreen` under the incoming-message-reader spec, and `CalibrationScreen` never does.)
    - Call `setVolumeKeysActive(true)` when the screen becomes active and `false` when inactive; place the Oscilloscope in both layouts
    - _Requirements: 1.11, 6.12, 7.7, 7.13, 7.14, 7.15, 2.7_

  - [x] 5.28 Implement the Hybrid Routing Inspector
    - Create `ui/widgets/hybrid_routing_inspector.dart` (`compact` flag): on-device status, configured Inference_Mode (with a debug-override label), cloud model name, last route, reason, latency and App Check provider; a scrollable history of 20 events newest first; icon plus text for each route (ON-DEVICE, CLOUD, DEEP VERIFY, OFFLINE FALLBACK) with full-sentence `Semantics` labels
    - Place it in the right pane of `TabletSplitLayout` and as a collapsed-by-default expandable panel in `MobileReaderLayout`
    - _Requirements: 7.18, 7.19, 7.20, 6.12_

  - [x] 5.29 Implement Deep Verify controls
    - Add an edge-anchored Deep Verify button (at least 72dp high, icon plus text, `Semantics` label, busy state) and a two-finger 800 ms long press on the reader surface in Smart_Glance_Mode; both call `AIReaderProvider.triggerDeepVerify()` with tactile confirmation within 50 ms
    - Show DEEP VERIFY in the status pill and inspector while running and for the result route
    - _Requirements: 6.21, 7.14, 7.18, 2.19_

  - [x] 5.30 Implement Calibration_Screen
    - Create `screens/calibration_screen.dart`: `morseUnitMs` (60 to 250) and `interLetterGapMultiplier` (3.0 to 6.0) controls saved to `TactilePreferences` and applied to the next playback, an edge-anchored "Test Sample Word (EAT)" button that pulses EAT within 100 ms, `setVolumeKeysActive` on active and inactive
    - Add the debug-only Inference_Mode override selector (four modes plus "Use Remote Config value"), built only when `kDebugMode` is true, writing only to `inferenceModeOverrideProvider`
    - _Requirements: 8.19, 8.20, 6.11, 1.11_

  - [ ]* 5.31 Write widget and provider tests for the live reader
    - `HybridRoutingInspector` icon plus text, `Semantics`, update within 200 ms of a fake route event, at most 20 rows, expandable on mobile; override selector only in debug and passed to a fake `NativeBridgeService`; Deep Verify button height, button and long press call `runSmartGlance(deepVerify: true)`, DEEP VERIFY pill; `AiReaderProvider` call order (prefix, Morse, `recordScanSession`) and tap calls `stopHaptics`; Oscilloscope timing
    - _Requirements: 6.11, 6.21, 6.33, 7.14, 7.15, 7.17, 7.18, 7.19, 7.20_

- [x] 6. Checkpoint - Phase 3
  - Run `flutter test` and `./gradlew :app:testDebugUnitTest` and ensure all tests pass, ask the user if questions arise.

- [ ] 7. Phase 4: Learning mode, adaptive decks, caregiver sharing, Security Rules and README
  - [x] 7.1 Implement Learning_Metrics (pure)
    - Create `core/learning_metrics.dart`: `levenshtein`, `normalizedLevenshtein` (clamped 0..1), `updateConfusion` (position-wise substitutions over the shorter length, non-mutating, includes L/F and G/J), `applyAttempt`, `blockPassed`, block unlock that unions blocks `0..i+1`, `suffixToReplay`
    - _Requirements: 8.2, 8.4, 8.14, 8.15, 3.14_

  - [ ]* 7.2 Write property test for Normalized Levenshtein bounds
    - **Property 10: Normalized Levenshtein bounds**
    - `test/core/levenshtein_test.dart`
    - **Validates: Requirements 8.15**

  - [ ]* 7.3 Write property test for confusion matrix increments
    - **Property 11: Confusion matrix increments**
    - `test/core/confusion_matrix_test.dart`
    - **Validates: Requirements 8.15, 3.14**

  - [ ]* 7.4 Write property test for the block unlock rule
    - **Property 12: Block unlock rule**
    - `test/core/block_unlock_test.dart`
    - **Validates: Requirements 8.2, 8.4, 8.6**

  - [ ]* 7.5 Write property test for Play Suffix Only
    - **Property 13: Play Suffix Only**
    - `test/core/suffix_replay_test.dart`
    - **Validates: Requirements 8.14**

  - [x] 7.6 Implement DeckValidator and TouchRecorder (pure)
    - In `core/ai_orchestrator.dart` add `DeckValidator.validate` (1 to 20 prompts, each 1 to 3 words of `[A-Z0-9]`, names the lowest invalid index) and `TouchRecorder.quantize` (10 ms resolution, total at most 60000 ms, order preserved)
    - _Requirements: 8.18, 9.8, 9.9_

  - [ ]* 7.7 Write property test for deck validation
    - **Property 15: Deck validation reports the first invalid prompt**
    - `test/core/deck_validator_test.dart`
    - **Validates: Requirements 9.8, 9.9**

  - [ ]* 7.8 Write property test for touch recording quantization
    - **Property 26: Touch recording quantization**
    - `test/core/touch_recorder_test.dart`
    - **Validates: Requirements 8.18**

  - [x] 7.9 Implement Adaptive_Deck_Generator (pure)
    - Create `core/adaptive_deck_generator.dart`: top 3 error letters and top 3 confused pairs (unlocked only), `deckSize` 1 to 20 (default 10) prompts of 2 to `maxWordLength` letters from unlocked letters weighted toward confused pairs, static word list plus pseudo-words, shorter focus lists without error, `AdaptiveDeckException` below 2 unlocked letters, deck id `adaptive_current` with sourceType aiAdaptive
    - _Requirements: 9.3, 9.4, 9.5, 9.6, 9.7_

  - [ ]* 7.10 Write property test for adaptive deck prompts
    - **Property 14: Adaptive deck prompts use only unlocked letters**
    - `test/core/adaptive_deck_generator_test.dart` (200 iterations)
    - **Validates: Requirements 9.3, 9.4, 9.5, 9.6, 9.7**

  - [x] 7.11 Implement Weekly_Summary_Calculator (pure)
    - Create `core/weekly_summary_calculator.dart` with `WeeklySummary` (toJson, fromJson), `compute` (attempts from the past 7 days, sorted by `(timestamp, id)`, accuracies 0..100, average latency, Levenshtein trend as second-half minus first-half mean, zeros when empty) and `weekId`
    - _Requirements: 9.13, 9.14_

  - [ ]* 7.12 Write property test for weekly summary determinism
    - **Property 16: Weekly summary determinism and bounds**
    - `test/core/weekly_summary_calculator_test.dart`
    - **Validates: Requirements 9.13, 9.14**

  - [x] 7.13 Implement Three_Zone_Keypad
    - Create `ui/widgets/three_zone_morse_keypad.dart`: bottom 50% of the screen, three full-height edge-anchored zones with no gaps (DOT, SUBMIT/SPACE, DASH), 1T dot and 3T dash vibration, 100 ms neutral tick, single tap submits a letter, double tap within 300 ms inserts a word space, right-to-left swipe clears the current letter with a 1200 ms buzz at 230, `Semantics` labels and non-color state
    - _Requirements: 8.9, 8.10, 8.11, 8.12, 2.7_

  - [x] 7.14 Implement the learning session provider
    - Create `providers/learning_session_provider.dart`: Quickstart (E, T, A, then AT and EAT, at most 2 minutes), Plaisier blocks in order, Introduce, Practice (each letter twice in random order, corrective haptic within 200 ms), Block Test, pass or restart in a new random order, 1200 ms error buzz plus one replay of the correct letter on a wrong answer, cumulative repetition after every second block, progressive sentence drill ending at "THE CAT EATS THE CAKE", Play Suffix Only, familiar-text Playback Mode, Touch Recording and replay
    - On each answer build the `DrillAttempt`, update the profile through `LearningMetrics` and call `commitDrillAttempt`; on failure keep the in-memory profile unchanged and show a non-blocking message
    - Use `learning_block_pass_rate` from Remote Config
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.7, 8.8, 8.13, 8.14, 8.15, 8.16, 8.17, 8.18_

  - [x] 7.15 Implement Learn_Morse_Screen and onboarding Quickstart
    - Create `screens/learn_morse_screen.dart` (top half tap replays the prompt within 200 ms, bottom half hosts the keypad, Playback and Touch Recording modes, `Semantics` and activity-start haptics) and `screens/onboarding_screen.dart` that offers the Quickstart after first completion and sets `onboardingDrillCompleted`
    - _Requirements: 8.1, 8.9, 8.13, 8.17, 8.18, 2.4_

  - [x] 7.16 Wire adaptive deck generation into learning
    - On an adaptive deck request or Block Test completion, read the local profile, call `AdaptiveDeckGenerator`, and persist the deck to `users/{uid}/practice_decks/adaptive_current` with `adaptiveFocusLetters` in one batched write through `writeAdaptiveDeck`; keep the previous deck and show a message on `AdaptiveDeckException`
    - _Requirements: 9.3, 9.7_

  - [x] 7.17 Implement Caregiver_Decks_Screen
    - Create `screens/caregiver_decks_screen.dart`: publish a deck (validated by `DeckValidator`, first invalid prompt shown, nothing written on failure), import by shareCode (6-character code from `ABCDEFGHJKMNPQRSTUVWXYZ23456789`, not-found message), account-linking controls, and on open or a new 7-day week compute the weekly summary from local `drill_attempts` and write it with a new `FirestoreService.writeWeeklySummary`
    - _Requirements: 4.4, 4.5, 4.6, 9.8, 9.9, 9.10, 9.13_

  - [x] 7.18 Write Firestore Security Rules
    - Create `firestore.rules` at the workspace root: owner-only read and write under `users/{uid}/{document=**}`; `shared_decks/{code}` readable by any signed-in user, creation only with `creatorUid == request.auth.uid`, 1 to 20 prompts and an unrolled `okAt(p, i)` check for indexes 0 to 19, update and delete only by the creator with `creatorUid` immutable and the same prompt validation on update
    - _Requirements: 9.11, 9.12, 9.15_

  - [ ]* 7.19 Write Security Rules tests
    - `firestore-rules-test/rules.test.ts` with `@firebase/rules-unit-testing` on the Emulator Suite: owner access, other users denied, unauthenticated denied, signed-in read of shared decks, creation with 0, 1, 20 and 21 prompts, bad characters, 4 words, creator-only update and delete, `creatorUid` immutable
    - _Requirements: 9.11, 9.12_

  - [x] 7.20 Write README.md
    - Create `pulsenav/README.md` with: hybrid routing design and diagram, the routing decision table, step-by-step App Check debug token registration, how to read the Hybrid Routing Inspector and `adb logcat -s PulseNavHybrid`, the debug Inference_Mode override, the expected-behavior table for a device without AICore (cloud fallback) and a supported device (on-device), and the Redmi Note 14 smoke test steps
    - Document the `aiBackend` Gradle property (`googleAI` default, `vertexAI` only for a temporary lab project) and the Firebase project switch steps: replace `android/app/google-services.json`, run `flutterfire configure`, register the App Check debug token, enable Firebase AI Logic with the Gemini Developer API
    - _Requirements: 1.17, 4.13, 6.9, 6.10, 6.11, 6.41, 6.42_

  - [ ]* 7.21 Write build and repository smoke tests
    - Assert `minSdk >= 26`, dependency versions `firebase-ai:18.2.0` and `firebase-ai-ondevice:16.0.0-beta08`, `firebase-appcheck-debug` only on the debug classpath, Apache-2.0 `LICENSE`, README sections present, no `functions/` directory, no secrets or tokens in tracked files, no `gemini-2` string in sources, no audio plugins
    - _Requirements: 1.16, 1.17, 4.10, 4.11, 6.1, 6.34, 9.15, 2.18_

  - [ ]* 7.22 Write widget tests for learning screens
    - `ThreeZoneMorseKeypad` zone layout, single tap, double tap within 300 ms and swipe; Introduce, Practice and Block Test flow; error buzz plus one replay; failed Block Test restarts and does not unlock; cumulative repetition after every second block; top-half replay; Play Suffix Only
    - _Requirements: 8.3, 8.5, 8.6, 8.7, 8.9, 8.10, 8.11, 8.12, 8.13, 8.14_

  - [x] 7.23 Move PulseNav from the expired lab project to the personal Firebase project `pulse-nav` (Gemini Developer API)
    - Target: project name and ID `pulse-nav`, project number 129808231940, owned by the account logged in to the Firebase CLI. Checked state today: no Firebase apps registered; enabled APIs are only firebase, firebasehosting, firebaseinstallations, firebaseremoteconfig (and realtime), firebaserules and identitytoolkit; the Cloud Firestore API is not enabled and there is no database; Firebase Auth is not initialized (admin config returns 404 CONFIGURATION_NOT_FOUND); the Cloud Billing API is not enabled (plan unknown, assume Spark); Firebase AI Logic is not enabled. Each sub-step below is marked Agent or User. The app has always used `aiBackend=googleAI`, so this is a project switch, not a backend change
    - (a) Agent: record in the task notes that the lab project `fbailogic26vrt-3039` credits ended (Nov 2026) and that `pulse-nav` is the target. Leave the text of task 1.2 unchanged (history)
    - (b) Agent: set the `default` project in `.firebaserc` to `pulse-nav`. Keep an alias `lab` for `fbailogic26vrt-3039` only as a read-only reference for comparing old data; no README command uses the alias
    - (c) Agent: with `gcloud services enable` or the Service Usage API, enable `firestore.googleapis.com`, `firebaseappcheck.googleapis.com`, `firebasevertexai.googleapis.com` (Firebase AI Logic) and `generativelanguage.googleapis.com`. Initialize Firebase Auth through the Identity Toolkit admin API and enable Anonymous sign-in. Enable Email/Password only if the account linking flow of task 4.4 needs it. Enable Google sign-in only if `linkGoogle` needs it; Google sign-in needs the SHA fingerprints from (e) and a project support email, so mark it User (console) if the API cannot set it. Report each API that fails to enable and stop
    - (d) Agent, after the user confirms the Firestore location (permanent, the user chooses; ask before creating): create the `(default)` Firestore database in Native mode, then run `firebase deploy --only firestore --project pulse-nav` to deploy `firestore.rules` and `firestore.indexes.json`
    - (e) Agent: register the Android app with `firebase apps:create android --package-name com.pulsenav.app --project pulse-nav`. Read the debug SHA-1 and SHA-256 with `.\gradlew.bat :app:signingReport` from `pulsenav/android` (the debug SHA-1 is expected to be 33BB7CD3B12624D0ACD8BC415EB6488C3C910295). Add both with `firebase apps:android:sha:create`. Release builds currently sign with the debug key unless a release keystore exists: record which is true, and add release fingerprints only if they differ. Download `google-services.json` into `pulsenav/android/app/`, then run `flutterfire configure --project=pulse-nav --platforms=android --android-package-name=com.pulsenav.app --yes` from `pulsenav` to regenerate `lib/firebase_options.dart`
    - (f) User, in the console: Firebase AI Logic, Get started, choose the Gemini Developer API and accept the terms (the agent cannot accept them). Then Agent: verify each configured model with a direct `generateContent` REST call to the Gemini Developer API using the new API key from `google-services.json` and the `X-Android-Package` and `X-Android-Cert` headers: `gemini-3.5-flash-lite` with `thinkingLevel` MINIMAL, `gemini-3.8-flash` and `gemini-4-hydrogen`. Do not print the API key. If any model is unavailable for this project, stop and report before changing any model name; a model change needs a spec update
    - (g) Agent: run `firebase deploy --only remoteconfig --project pulse-nav` from `remoteconfig.template.json` (task 9.15). The template has 9 keys: `morse_unit_ms` 250, `cloud_fallback_model` gemini-3.5-flash-lite, `deep_verify_model` gemini-4-hydrogen, and the others at the compiled defaults. Do not seed values with the Firebase MCP server
    - (h) App Check. Agent: register the Play Integrity provider for the app if the API allows it (it needs the SHA-256 from (e) linked); otherwise mark it User (console). Agent: read the debug token from Logcat, where the app logs "Debug token was rejected by server ... firebase appcheck:debugtokens:create <token> --project ... --app <appId>", and register it with `firebase appcheck:debugtokens:create <token> --project pulse-nav --app <new appId>`. A reinstall creates a new token, so register again after any uninstall. User: approve before enforcement. Turn on App Check enforcement for Firebase AI Logic only after a debug build succeeds with the registered token and the user approves. Enforcement for Cloud Firestore is optional and the user decides
    - (i) Agent: confirm no `aiBackend=vertexAI` override exists in `pulsenav/android/gradle.properties`, `~/.gradle/gradle.properties` or the environment (a check, not a change). Run `flutter build apk --debug` and install with `adb install -r` so the App Check debug token is kept. Run Smart Glance and Deep Verify on the device, and confirm in `adb logcat -s PulseNavHybrid` the lines `aiBackend=googleAI`, `appCheck=debug`, and the routes `inCloud` and `deepVerifyCloud`. Confirm that a scan session document is written under `users/{uid}/scan_sessions` in the `pulse-nav` Firestore database. Run `HybridRoutingSmokeTest` if it exists; it is optional, and if it is absent say so in the task notes
    - (j) Agent: update the project-specific commands and notes in `pulsenav/README.md` to `pulse-nav`: the deploy commands that use `--project fbailogic26vrt-3039`, the Firebase config notes and the switch-project section. Keep the general instructions. Do not write secrets, API keys or debug tokens
    - (k) Agent: keep `google-services.json`, `lib/firebase_options.dart` and debug tokens out of git. Both files are already ignored; verify with `git check-ignore -v pulsenav/android/app/google-services.json pulsenav/lib/firebase_options.dart` and confirm `git status` lists neither
    - (l) Agent: generate the release keystore `pulsenav/android/pulsenav-release.jks` (alias `pulsenav`, RSA 2048, validity 10000 days, strong random password) with the JDK keytool (Android Studio's is at `C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe`). Write `pulsenav/android/key.properties` with `storePassword`, `keyPassword`, `keyAlias` and `storeFile`. In `android/app/build.gradle.kts` replace `signingConfig = signingConfigs.getByName("debug")` for the release build type with a release `signingConfig` read from `key.properties`; when `key.properties` is absent (fresh clone, CI), fall back to the debug signing config with a Gradle warning, so `flutter build apk --release` still works for contributors. Verify both files are ignored with `git check-ignore -v pulsenav/android/pulsenav-release.jks pulsenav/android/key.properties` and absent from `git status`. Never print the password in logs, chat or committed files. Read the release SHA-1 and SHA-256 with keytool, and tell the user to back up the keystore and `key.properties` outside the repo (password manager): losing them means a new signing identity
    - (m) Agent: add the release SHA-1 and SHA-256 to the Firebase Android app with `firebase apps:android:sha:create`, and download `google-services.json` again if it changes
    - (n) User, in Play Console: create the app entry for `com.pulsenav.app` (no store listing, no release, no review) and link the `pulse-nav` Cloud project under Release, App integrity, Play Integrity API
    - (o) Agent: register the app in App Check with the Play Integrity provider: REST `PATCH https://firebaseappcheck.googleapis.com/v1/projects/pulse-nav/apps/<appId>/playIntegrityConfig` with the default token TTL. Set the off-Play verdict settings (PLAY_RECOGNIZED not required, LICENSED not required, minimum MEETS_DEVICE_INTEGRITY) through the API if it exposes them; otherwise mark them a User console step and list the exact clicks (Firebase console, App Check, Apps, the Android app, Play Integrity, verdict settings)
    - (p) Agent: run `flutter build apk --release --split-per-abi` and install the arm64-v8a APK on the phone. It replaces the debug install only after the debug install is uninstalled, because the signing key differs: tell the user, and note that the debug token must be registered again if they reinstall the debug build later. Run Smart Glance and Deep Verify, and confirm in `adb logcat -s PulseNavHybrid` the lines `appCheck=playIntegrity` and the routes `inCloud` and `deepVerifyCloud`, and that a scan session document is written under `users/{uid}/scan_sessions`. If App Check rejects the Play Integrity token, ask the user, then try the internal testing fallback (upload the build to the internal testing track for the owner only, no publishing)
    - (q) Agent: add the README section "Distributing the APK outside Google Play" to `pulsenav/README.md`: which APK to publish (arm64-v8a, plus armeabi-v7a for older phones), how judges install it (allow unknown sources, uninstall any previous build signed with another key), the device integrity requirement, and no secrets
    - (r) Decision: Cloud Firestore App Check enforcement stays OFF for now, because the rules already restrict each user to their own data; revisit after the release path works. Firebase AI Logic enforcement stays ON. Debug builds keep the debug key and debug provider, and the `redmi-note-14` debug token is for development only and is revoked after judging. Record this in the task notes
    - Progress: done (a) the lab project `fbailogic26vrt-3039` credits ended (Nov 2026) and `pulse-nav` is the target; (b) `.firebaserc` default `pulse-nav`, alias `lab`; (c) firestore, firebaseappcheck, firebasevertexai and generativelanguage APIs enabled, Auth initialized (project subtype reports IDENTITY_PLATFORM, no paid feature turned on), Anonymous and Email/Password sign-in enabled (`linkEmail` exists); Google sign-in not enabled and `linkGoogle` is a User console step (needs support email); (e) Android app registered, app ID `1:129808231940:android:c822bafc2f419f57878f51`, debug SHA-1 and SHA-256 added (taken from `debug.keystore` with keytool because `gradlew signingReport` fails here; release builds also sign with the debug key, so no extra fingerprints), `google-services.json` and `lib/firebase_options.dart` regenerated for `pulse-nav`, `flutter analyze` clean; (g) Remote Config template deployed to `pulse-nav`; (j) `pulsenav/README.md` updated; (k) both files git-ignored and not in `git status`. Remaining: (d) Firestore database (waiting for the user's location choice), (f) console step for AI Logic then model checks, (h) App Check, (i) device run (d), (f), (h), (i) done, see below.
    - Progress (l), (m), (o): (l) done: keystore `pulsenav/android/pulsenav-release.jks` (alias `pulsenav`, RSA 2048, 10000 days) and `pulsenav/android/key.properties` created, both gitignored and absent from `git status`; `app/build.gradle.kts` signs release with it (debug fallback plus a Gradle warning when `key.properties` is missing); `:app:validateSigningRelease` passes. Release SHA-1 `CC:E5:3E:D1:CB:F9:41:BB:E4:92:2E:CB:1D:EF:C4:8C:6D:12:87:6F`, SHA-256 `17:9C:43:AE:B6:E9:E3:E5:88:45:A6:5E:21:A1:74:7E:4E:20:CD:1C:7C:D6:46:B1:45:F4:95:F4:01:AF:3E:3C`. (m) done: both added to app `1:129808231940:android:c822bafc2f419f57878f51`, `sha:list` shows 4 hashes; `google-services.json` re-downloaded (3 oauth clients instead of 2, gitignored). (o) done through REST: Play Integrity config registered (`tokenTtl` 3600s), `allowUnrecognizedVersion` true, `deviceIntegrity.minDeviceRecognitionLevel` MEETS_DEVICE_INTEGRITY, `requireLicensed` false (default, shown as empty `accountDetails`). Remaining: (n) user in Play Console (done, see below), (p) release build on device, (q) README section, (r) decision. Back up the keystore and its password outside the repo; losing them blocks updates.
    - Progress (p), (q), (r): (p) done: release arm64 APK (release key, SHA-256 179c43ae...) installed on the phone; Smart Glance logged `actualRoute=inCloud cloudModel=gemini-3.5-flash-lite appCheck=playIntegrity aiBackend=googleAI` and wrote a scan session (AGYCIN, label, 0.95) to Firestore `pulse-nav`; Deep Verify logged `actualRoute=deepVerifyCloud cloudModel=gemini-4-hydrogen escalationReason=deepVerify appCheck=playIntegrity aiBackend=googleAI` (latencyMs=5110). The release-only "Camera unavailable" was caused by R8 stripping classes; fixed with keep rules in `android/app/proguard-rules.pro` (MediaPipe, protobuf, Flogger, dontwarn autovalue and javax.lang.model), and `PulseNavVision` warning logs were added in `FingerOcrAnalyzer.kt`. (q) done: README section "Distributing the APK outside Google Play" added and listed in Contents. (r) decision recorded: Cloud Firestore and Remote Config App Check enforcement stay OFF (the rules restrict each user to their own data; revisit later); Firebase AI Logic enforcement stays ON; debug builds keep the debug key and provider; the debug token `redmi-note-14` is for development only and must be revoked after judging. Checks: `:app:testDebugUnitTest` BUILD SUCCESSFUL, `flutter analyze` no issues. `HybridRoutingSmokeTest` was not run in this pass. Still open (earlier notes list them as remaining and this pass could not confirm them): (d) Firestore location and database creation, (f) AI Logic console step and model checks, (h) App Check debug token and enforcement approval, (i) debug-build device run, (n) Play Console link (all five done, see below).
    - Progress (d), (f), (h), (i), (n): done (verified Nov 25-26 2026). (d) The user approved the location; the `(default)` Firestore database was created in `nam5` (Native mode) and `firebase deploy --only firestore --project pulse-nav` released `firestore.rules`. (f) The user enabled Firebase AI Logic with the Gemini Developer API in the console. The first model checks returned 429 "prepayment credits are depleted" because a billing account was linked (Tier 1, prepay required); the user disabled billing so the project uses the free tier, where the console lists gemini-4-hydrogen, gemini-3.8-flash and gemini-3.5-flash-lite as "billing not required". After that, direct generateContent calls with an App Check token succeeded for gemini-3.5-flash-lite (MINIMAL) and gemini-4-hydrogen (budget 1024); gemini-3.8-flash returned 500 "high demand" once (transient; it is only the compiled fallback). No model names changed. (h) The debug token was registered with `firebase appcheck:debugtokens:create` and renamed "redmi-note-14" (development only; revoke after judging). App Check enforcement for Firebase AI Logic was already ON (turned on by the console AI Logic setup; Firebase requires it). The Play Integrity provider was registered by API with tokenTtl 3600s, allowUnrecognizedVersion true, requireLicensed false, minDeviceRecognitionLevel MEETS_DEVICE_INTEGRITY. (i) No `aiBackend=vertexAI` override is used. The debug build was installed with `adb install -r`; Volume Up (Smart Glance, inCloud, gemini-3.5-flash-lite) and Volume Down (Deep Verify, deepVerifyCloud, gemini-4-hydrogen) both succeeded and wrote scan sessions to Firestore `pulse-nav` under `users/{uid}/scan_sessions` (results BLANK / NO TEXT because the camera faced a blank surface). The Logcat route lines were not captured on that run; the release run in (p) captured them with `appCheck=playIntegrity`. `HybridRoutingSmokeTest` does not exist in the repo (optional), so it was not run. (n) The user created the Play Console app entry (no listing, no release) and linked the `pulse-nav` Cloud project under App integrity > Play Integrity API.
    - _Requirements: 4.11, 4.13, 4.14, 4.15, 4.16, 4.17, 5.4, 5.6, 6.35, 6.36, 6.37, 6.38, 6.39, 6.40, 6.41, 6.42_

- [x] 8. Final checkpoint - Ensure all tests pass
  - Run `flutter test`, `./gradlew :app:testDebugUnitTest` and the Emulator Suite rules tests, and ensure all tests pass, ask the user if questions arise.

- [x] 9. Accessibility and gap fixes
  - Numbered 9 so that existing task numbers stay unchanged. It belongs logically between Phase 3 (task 6) and Phase 4 (task 7), but sub-tasks 9.5 and 9.6 depend on tasks 7.15 and 7.17, so do 9.1 to 9.4 after task 6 and 9.5 and 9.6 after task 7.
  - [x] 9.1 Add the telemetry `tracking` flag end to end
    - Kotlin `FingerOcrAnalyzer`: when `AlignmentStateMachine` reports `TrackingLost`, emit a frame with `"tracking":false`, finger and ROI zeroed and alignment `none`; keep emitting at the telemetry rate while no finger is found instead of staying silent
    - Dart `TelemetryFrame`: add `tracking` (absent means true) to strict `tryParse` (reject a non-bool), `fromJson`, `toJson` and `copyWith`
    - `LiveReaderScreen`: show TRACKING UNAVAILABLE from the flag, not from frame silence, and announce the change with a semantics live region or `SemanticsService.announce`
    - Add unit tests for absent, true, false and non-bool `tracking`, and a widget test for the indicator and announcement
    - _Requirements: 1.13, 1.18, 1.19, 1.20, 2.21, 7.7_

  - [x] 9.2 Apply Remote Config precedence for the morse unit
    - Seed `TactilePreferences.morseUnitMs` with the effective Remote Config `morse_unit_ms` (clamped to 60..250 and to `morse_min_perceptible_ms`) when the prefs document is first seeded in `seedIfNeeded`
    - Guests with no uid and no stored prefs use the Remote Config value through `RemoteConfigResolver`; a saved user value always wins
    - Add unit tests for seeding, the guest path, the clamp and the saved-value-wins case
    - _Requirements: 5.8, 5.9, 5.10, 5.12, 5.13, 9.1_

  - [x] 9.3 Implement the AI Distillation Card
    - Create `ui/widgets/ai_distillation_card.dart`: large distilled text, category as icon plus text, Morse preview with tabular figures, route label (on-device or cloud) as icon plus text, confidence, and a 72dp Replay `AccessibleControl`
    - Replay calls `AIReaderProvider` to replay the last result and increments `replayCount` in the recorded ScanSessionRecord
    - Expose text and category as a semantics live region for TalkBack and Braille displays
    - Place the card in the right pane of `TabletSplitLayout` and in `MobileReaderLayout`; add widget tests for content, live region and replay count
    - _Requirements: 2.6, 2.7, 2.21, 2.23, 6.33_

  - [x] 9.4 Show the camera preview through a Flutter Texture
    - Kotlin: bind a CameraX `Preview` use case to a `TextureRegistry` SurfaceProducer surface and return the texture id from `startCameraPipeline` or a result event; release it in `shutdownHardware()`
    - Dart: render a `Texture` in the left pane, excluded from the accessibility tree and replaced by a text description such as "Camera active, finger tracked"; draw the ROI box and fingertip reticle on top
    - Add a widget test with a fake texture id for the exclusion, description and overlay
    - _Requirements: 2.6, 2.22, 7.1_

  - [x] 9.5 Implement the primary navigation shell (after tasks 7.15 and 7.17)
    - Add a bottom `NavigationBar`, 72dp high, with four destinations: Live Tactile Reader, Learn Morse Drill, Calibration and Sensitivity, Practice Decks and Caregiver Sync
    - Emit the Activity-Start Haptic Signature (1 to 4 pulses) on each switch; give each destination a TalkBack-friendly `Semantics` label and a logical focus order
    - Keep Settings and account linking only under Calibration and Caregiver Decks
    - Add widget tests for destination switching, signature index, labels and the 72dp height
    - _Requirements: 2.4, 2.7, 2.25, 4.6_

  - [x] 9.6 Run the accessibility audit (after 9.5)
    - Unit test the palettes: High-Contrast `#FFD600` on `#000000` at least 14.8:1, and text contrast at least 4.5:1 in Light and Dark
    - Widget tests at font scale 2.0 for every screen with no overflow, 56dp minimum hit areas, `Semantics` labels, live regions and focus order
    - Fix any failing token, layout or label found by the tests
    - _Requirements: 2.3, 2.7, 2.24_

  - [x] 9.7 Support device rotation and orientation changes end to end
    - Kotlin: create the pure helper `vision/OrientationMapper.kt` (no Android imports) mapping device orientation degrees to `Surface.ROTATION_*` values (unknown keeps the previous value) and a transformation rotation to clockwise quarter turns
    - Kotlin: add an `OrientationEventListener` in `FingerOcrAnalyzer` that updates `targetRotation` of the Preview and ImageAnalysis use cases within 500 ms without stopping or rebinding the pipeline, keeps applying `ImageInfo.rotationDegrees` per frame so bitmaps, landmarks, ROI (above the fingertip in the upright frame) and telemetry stay upright and normalized, and emits the `"preview"` event `{type, width, height, rotationDegrees}` from the SurfaceRequest transformation info on every change
    - Kotlin and Dart bridge: `PulseNavBridge` and `ArgValidator` support the `getPreviewInfo` command; `NativeBridgeService` adds the `previewEvents` stream (valid events only) and `getPreviewInfo()`; create the Dart `PreviewGeometry` model with strict `tryParse`, `toJson` and `quarterTurns`
    - `LiveReaderScreen`: replace the fixed 4:3 `AspectRatio` with `RotatedBox(quarterTurns)` in an `AspectRatio` of the upright size from the geometry, letterboxed and not cropped, with the ROI box and fingertip reticle in the same box; `AdaptiveShell` re-evaluates its width breakpoint on every orientation change with state preserved
    - Confirm the manifest keeps `configChanges` with `orientation|screenSize|density` and has no `screenOrientation` lock
    - Unit tests: `OrientationMapperTest` (plain Kotlin or Kotest) for degrees to Surface rotation, boundaries, unknown and quarter turns; Dart tests for `PreviewGeometry` parse and the rotated letterboxed texture box with overlay alignment, and `AdaptiveShell` at 599dp and 600dp or wider after a size change
    - Manual device check in portrait, reverse portrait, landscape and reverse landscape, with and without the system orientation lock (not an automated task)
    - _Requirements: 1.21, 2.26, 2.27, 2.28, 7.21, 7.22_

  - [x] 9.8 Request the camera permission at runtime and declare INTERNET
    - Kotlin: add the `requestCameraPermission` and `openAppSettings` commands to `PulseNavBridge` (no arguments, `ArgValidator` accepts a null or empty map, exactly one reply on the main thread); `requestCameraPermission` replies the status string `granted`, `denied` or `permanentlyDenied` (`permanentlyDenied` when, after a denied request, `shouldShowRequestPermissionRationale(CAMERA)` is false) and replies `granted` at once when CAMERA is already granted; `openAppSettings` replies a bool
    - Kotlin: in `MainActivity` register an `ActivityResultContracts.RequestPermission` launcher in `onCreate` with a pending-result holder so concurrent calls share one dialog; drain the holder with `denied` in `onDestroy`; `openAppSettings` starts `ACTION_APPLICATION_DETAILS_SETTINGS` for the package
    - Dart: add `NativeBridgeService.requestCameraPermission()` and `openAppSettings()` (`requestCameraPermission` returns a `CameraPermissionStatus` enum, errors and unknown replies give denied; `openAppSettings` errors complete with false) and `cameraPermissionProvider` with the states unknown, granted, denied and permanentlyDenied taken from that status
    - `LiveReaderScreen`: when active, check and request the permission, then call `startCameraPipeline()` (the 5 s limit starts after the grant); show the "Camera permission needed" state with icon plus text, a live-region announcement and a haptic error pattern, an "Allow camera" control (asks again), an "Open app settings" control in the permanently denied state, no spinner; re-check on `AppLifecycleState.resumed`
    - Add `android.permission.INTERNET` and `android.permission.CAMERA` to `android/app/src/main/AndroidManifest.xml`
    - Tests: unit/widget tests with a fake `NativeBridgeService` for granted (pipeline starts after the grant), denied (state, announcement, Ask again) and permanently denied (Open app settings calls `openAppSettings`); a Kotlin test for the pending-result holder (two concurrent calls, one dialog, both replied once)
    - _Requirements: 1.8, 1.22, 1.23, 1.24_

  - [x] 9.9 Log AI request failures and timeouts
    - Extend `RouteLogFormatter` with a pure `formatFailure(kind, className, message, elapsedMs, phase)` that truncates the message to its first 120 characters and strips anything resembling an API key or token (`AIza...` keys, `Bearer` values, `key=` or `token=` parameters, long base64-like strings) before building the line
    - Extend `HybridTactileExtractor` to write that line at WARN level with tag `PulseNavHybrid` from the `attempt()` catch blocks, including `TimeoutCancellationException`, with kind `timeout`, `busy`, `quotaExceeded` or `other`, the exception class name, elapsed ms and phase `firstCall` or `resend`; pass no OCR or prompt text; keep the single route line per request unchanged
    - JVM unit test for `formatFailure`: truncation at 120 characters, redaction of key and token patterns, and no OCR or prompt text in the line
    - _Requirements: 6.43, 6.14, 6.27_

  - [x] 9.10 Disable model thinking for Smart Glance and bound it for Deep Verify
    - In `RealHybridModelGateway`, set the thinking config per purpose: Smart Glance with thinking budget 0, Deep Verify with a low thinking level or a bounded budget (for example 1024) that fits the 15000 ms limit; confirm the firebase-ai 18.2.0 Kotlin builder names with javap
    - Keep temperature 0.1, 256 output tokens and the JSON response schema; do not change the timeouts or the Deep Verify routing rules
    - JVM unit test the per-purpose config choice if it is a pure function
    - Rebuild and verify on the phone that a Smart Glance returns `actualRoute=inCloud`
    - Note: budget 0 applies to Smart Glance models other than `flash-lite`; `gemini-3.5-flash-lite` rejects it with HTTP 400, so task 9.16 chooses the config per model name and retries once without it
    - _Requirements: 6.44, 6.2, 6.24, 6.27_

  - [x] 9.11 Raise the Smart Glance cloud limit and size the Deep Verify output budget
    - Set `HybridTactileExtractor.CLOUD_LIMIT_MS = 10000` (the `ONLY_IN_CLOUD` resend uses the same limit); keep `DEEP_VERIFY_LIMIT_MS = 15000` and `ON_DEVICE_LIMIT_MS = 1500`
    - Add a per-purpose `maxOutputTokens` to `ThinkingPolicy` (256 for Smart Glance, 1280 for Deep Verify: 1024 thinking plus 256 answer) and use it in `RealHybridModelGateway` instead of the fixed 256
    - Add the thinking budget and `maxOutputTokens` to the existing `gateway model path used` log line (no OCR text, prompt text or keys)
    - Update `ThinkingPolicyTest` for the 256 and 1280 values
    - Rebuild, install over the existing app and verify on the phone that Smart Glance returns `actualRoute=inCloud` and Deep Verify returns `deepVerifyCloud`, both with real text
    - _Requirements: 6.27, 6.44_

  - [x] 9.12 Send a label-sized crop and request-time OCR for Smart Glance, scale the ROI
    - Shared Kotlin AI and vision files: this task edits `vision/FingerOcrAnalyzer.kt` and `ai/HybridAiDelegate.kt`; task 9.13 edits `ai/HybridTactileExtractor.kt`, `ai/HybridModelGateway.kt` and `ai/ThinkingPolicy.kt`, so 9.13 runs in a later wave and must not touch the two files named here
    - Create the pure `vision/CropGeometry.kt` (no Android imports) with `CropRect`, `RoiSpec`, `contextCrop(frameW, frameH, fingerX, fingerY)` (about 60 percent of the upright width and 35 percent of the upright height, anchored above the fingertip, shifted into the frame, full frame when the fingertip is null) and `scaleRoi(frameH)` (15, 40 and 160 px at the 720 px reference height, linear in the frame height)
    - `FingerOcrAnalyzer`: request an `ImageAnalysis` target resolution of about 1280x720 through a `ResolutionSelector` (CameraX picks the closest supported size); use `CropGeometry.scaleRoi` for the ROI offsets and width so the ROI covers the same physical area at any resolution; add `captureContextCrop()` that builds one Bitmap for the Context_Crop from the latest upright frame; keep 15 to 30 FPS, `STRATEGY_KEEP_ONLY_LATEST` and no more than 5 ms of work on the analysis thread
    - `HybridAiDelegate`: for Smart Glance (not Deep Verify) take the Context_Crop from `captureContextCrop()`, run ML Kit Text Recognition v2 over that same Bitmap at request time off the analysis thread, pass the full recognized text and tokens to `HybridTactileExtractor.extract` (`PromptBuilder` truncates it), and use the text cut to 500 characters as `rawOcrSnippet`; keep the Spell ROI for Spell mode and the full-frame path for Deep Verify; hold at most one Bitmap per request
    - JVM `CropGeometryTest` (Kotest property test for Property 31): crop size, always inside the frame for fingertips inside and outside the frame, null fingertip gives the full frame, `scaleRoi` linearity and the 15, 40, 160 values at 720
    - Rebuild and verify on the phone that a Smart Glance on a handwritten prescription returns real text and a non-empty `rawOcrSnippet`
    - **Property 31: Context crop stays inside the frame and ROI scaling is linear**
    - **Validates: Requirements 6.45, 6.46, 7.24**
    - _Requirements: 6.13, 6.20, 6.45, 6.46, 6.47, 6.48, 7.1, 7.23, 7.24_

  - [x] 9.13 Fix the foreground probe, pass the Deep Verify purpose explicitly, and correct the timeout reason
    - Shared Kotlin AI files: this task edits `ai/HybridTactileExtractor.kt`, `ai/HybridModelGateway.kt` and `ai/ThinkingPolicy.kt` and runs after 9.12, which edits `ai/HybridAiDelegate.kt`; update the `HybridAiDelegate` call sites only if the `extract` or `generate` signature changes, in a minimal edit
    - Replace the started-activity-counter `ForegroundProbe` with a `ProcessLifecycleOwner`-based one (a `DefaultLifecycleObserver` updating a thread-safe flag, foreground while the process lifecycle is at least STARTED); add `androidx.lifecycle:lifecycle-process` to `app/build.gradle.kts` if it is not already a dependency
    - Add `RequestPurpose { SmartGlance, DeepVerify }` and a `purpose` parameter to `HybridModelGateway.generate(modelName, mode, purpose, prompt, image)`; `HybridTactileExtractor` passes `DeepVerify` when `opts.deepVerify` and `SmartGlance` otherwise (also for the `ONLY_IN_CLOUD` resend); `RealHybridModelGateway` takes the thinking config and `maxOutputTokens` from `ThinkingPolicy.forPurpose(purpose)` and keys its model cache by `(modelName, mode, purpose)`, with no inference of the purpose from the mode
    - Add the pure `FailureReason.forCloudFailure(mode, status, clampReason)` and use it in the extractor so that a cloud failure or timeout with no on-device run (status not `AVAILABLE`, or mode `ONLY_IN_CLOUD`) records `escalationReason none` instead of `onDeviceError`, while `ONLY_ON_DEVICE` exceptions still record `onDeviceError` and a quota clamp keeps `quotaExceeded`
    - Do not change the Deep Verify routing rules or the 10000, 15000 and 1500 ms limits
    - JVM tests: `FailureReasonTest` (Property 33), `ThinkingPolicyTest` and a gateway cache-key test for the purpose, an extractor test with a `FakeForegroundProbe` and the `FakeHybridModelGateway` for the purpose argument, and the timeout reason for status `UNAVAILABLE` and for `ONLY_IN_CLOUD`
    - Rebuild and verify on the phone that Deep Verify with the app in the foreground is requested as `PREFER_IN_CLOUD` and returns `deepVerifyCloud`
    - **Property 33: Failure reason mapping**
    - **Validates: Requirements 6.55**
    - _Requirements: 6.31, 6.44, 6.52, 6.53, 6.54, 6.55_

  - [x] 9.14 Add the low-confidence 'try Deep Verify' hint
    - `core/low_confidence.dart` (pure): `LowConfidence.isLowConfidence(distilledText, confidence)` true when confidence is below 0.3 or the trimmed, uppercased text is empty, `UNKNOWN`, `BLANK` or `NO TEXT`
    - `ui/morse_haptic_signatures.dart`: add the pure builder `tryDeepVerifyHint()` returning two pulses of 300 ms at amplitude 200 with one 150 ms gap, distinct from every `activityStart` pattern, `resetSwipeBuzz()` and the error pattern
    - `AiReaderProvider`: for a Smart Glance result (never a Deep Verify result) that is low confidence, skip the Category_Prefix and the Morse pulses, play the hint through `pulseRawWaveform`, set `lowConfidence` in `ReaderState`, and still call `recordScanSession`
    - `AiDistillationCard`: when `lowConfidence` is set, show "Could not read. Try Deep Verify" with a warning icon in place of the distilled text, expose it through the semantics live region within 500 ms, and make Replay play the hint again
    - Dart tests: `LowConfidence` boundaries (0.29, 0.3, the three placeholders in any case, empty and whitespace), `tryDeepVerifyHint` values and distinctness (Property 9), `AiReaderProvider` with a fake `NativeBridgeService` for the skip, the hint, the recorded session and Deep Verify not affected (Property 32), and a widget test for the card message, icon and live region
    - **Property 32: Low-confidence classification**
    - **Validates: Requirements 6.49, 6.50, 6.51**
    - _Requirements: 2.15, 2.29, 2.30, 6.33, 6.49, 6.50, 6.51_

  - [x] 9.15 Publish the Remote Config template with gemini-3.5-flash-lite for Smart Glance
    - Create `remoteconfig.template.json` at the workspace root in the Remote Config template format with all 9 keys at their compiled defaults (`morse_unit_ms` 80, `morse_min_perceptible_ms` 60, `enable_cloud_fallback` true, `max_distilled_words` 2, `alignment_tick_interval_ms` 400, `learning_block_pass_rate` 1.0, `deep_verify_model` gemini-4-hydrogen, `ai_inference_mode` PREFER_ON_DEVICE) except `cloud_fallback_model` = `gemini-3.5-flash-lite`; keep the compiled default `gemini-3.8-flash` in `AppRemoteConfig` unchanged
    - Add the `remoteconfig` entry (`"template": "remoteconfig.template.json"`) to `firebase.json` and deploy with `firebase deploy --only remoteconfig` (needs the Firebase CLI logged in to the project; if the CLI is unavailable, leave the exact command in the README)
    - Add `test/services/remote_config_template_test.dart`: the file parses, has exactly the 9 keys, every value except `cloud_fallback_model` equals `AppRemoteConfig.defaults`, and `gemini-3.5-flash-lite` passes the allow-list in `AppRemoteConfig.fromRemote`
    - README note in `pulsenav/README.md`: the template file, the deploy command, why `cloud_fallback_model` differs from the compiled default, and how to revert; do not edit sections that task 9.12 does not touch
    - Do not touch task 7.23 or the Remote Config seeding it describes
    - _Requirements: 5.4, 5.6, 5.14, 5.15, 5.16_

  - [x] 9.16 Choose the Smart Glance thinking config per model and retry once without it on invalid argument
    - Shared Kotlin AI files: this task edits `ai/ThinkingPolicy.kt`, `ai/HybridModelGateway.kt` and `ai/HybridTactileExtractor.kt`, and `ai/RouteLogFormatter.kt` if a pure `thinkingRetry` line helper is needed; it runs after 9.13, which edits the same files; update `HybridAiDelegate` call sites only if a signature changes, in a minimal edit
    - Check firebase-ai 18.2.0 with javap for a thinking-level setter on the `thinkingConfig` builder (class `ThinkingConfig.Builder`) and record in the task notes and in the design's ThinkingPolicy section which was used: thinking level MINIMAL for `flash-lite`, or no thinking config when the setter is missing
    - `ThinkingPolicy.forRequest(purpose, modelName)` (pure): Deep Verify gives budget 1024 and 1280 tokens for any model; Smart Glance gives MINIMAL (or no config, per the SDK check) when the name contains `flash-lite`, budget 0 otherwise, and 256 tokens; keep `forPurpose` only if other code still uses it
    - `RealHybridModelGateway`: build the model from `forRequest`; add the thinking variant (`configured` or `none`) to the cache key `(modelName, mode, purpose, thinkingVariant)`; add a way to request the `none` variant; include the thinking config in the `gateway model path used` log line
    - `HybridTactileExtractor`: when a cloud call that carried a thinking config fails with an invalid-argument error (ServerException for HTTP 400 INVALID_ARGUMENT), retry once with no thinking config inside the same cloud limit (do not change 10000, 15000 or 1500 ms), log one line `thinkingRetry model=<name> reason=invalidArgument`, and never retry a second time for the same request
    - JVM tests (Kotest FunSpec with `check()`): the Property 34 test for `forRequest` over arbitrary model names and both purposes; a gateway cache-key test that the thinking variant is part of the key and the retry model is not mixed with the normal one; an extractor test where a `FakeHybridModelGateway` throws an invalid-argument error once, the retry succeeds with no thinking config and the `thinkingRetry` line is written once; an extractor test that only one retry happens when the retry also fails
    - Do not change the Deep Verify routing rules or the Deep Verify thinking values
    - Rebuild and verify on the phone that Smart Glance with gemini-3.5-flash-lite returns route inCloud
    - **Property 34: Thinking policy mapping**
    - **Validates: Requirements 6.56, 6.57, 6.58**
    - _Requirements: 6.44, 6.56, 6.57, 6.58, 6.59, 6.60_

  - [ ] 9.17 Gate Smart Glance results on OCR evidence and escalate unverified reads to Deep Verify
    - Note: Not started: pending user research; do not execute until the user approves. Do not touch task 7.23. No "read twice" or self-consistency check is part of this task.
    - First sub-step, the evaluation harness (dev tool, not shipped): `tools/eval/` script plus README. It sends a gitignored folder of 15 to 20 labelled photos (printed packs, handwritten envelopes, poor light; labels in a CSV or JSON of expected text and category) to the Firebase AI Logic REST endpoint used during development, once per model and thinking setting, and reports exact-match accuracy, dose correctness and latency per configuration, plus OCR evidence stats (word count, mean confidence) to choose `MIN_WORDS` and `MIN_MEAN_CONF`. Read the API key from `google-services.json` at run time and never write it to output. Add the photo folder and report output to `.gitignore`. Replace the provisional constants with the measured values before step 2 is finalized
    - New Kotlin files: `ai/OcrEvidence.kt` (`classify(tokens)` to STRONG, WEAK or EMPTY; `MIN_WORDS` 3 and `MIN_MEAN_CONF` 0.6 as provisional constants in one place), `ai/Grounding.kt` (`normalize`, `isGrounded`; placeholders UNKNOWN, BLANK, NO TEXT never grounded), `ai/SmartGlanceGate.kt` (`decide(evidence, grounded, deepVerifyAvailable)` returning Deliver, EscalateDeepVerify or Hint)
    - `ai/HybridTactileExtractor.kt`: after the existing escalation resend, gate every non-Deep-Verify, non-deterministic result; on EscalateDeepVerify send the `escalating` progress event, run Deep Verify on the full frame (same model, thinking, rules and 15000 ms limit, no user action) and return it with `verifiedByOcr = false`, route `DeepVerifyCloud`, reason `Unverified`; on Hint or a failed escalation return `UNKNOWN`, 0.0, `general`, reason `Unverified`; add `verifiedByOcr` to `ExtractionResult`; `deepVerifyAvailable` is online and cloud allowed and token ok and not quota blocked. A user-triggered Deep Verify and the deterministic fallback are never gated. Do not change the 10000, 15000 or 1500 ms limits, the Deep Verify model or thinking values, the 9.16 thinking config or the 9 Remote Config keys
    - `ai/PromptBuilder.kt`: add the four rules (only visibly written characters; no names, strengths or doses from medical knowledge; NAME plus FREQUENCY such as 2X3, 1X2, 1X3, TDS, BD, OD with category dosage within `max_distilled_words`; UNKNOWN when nothing is legible) to both the Smart Glance and Deep Verify prompts
    - `ai/HybridAiDelegate.kt`: pass the request-time OCR text and tokens, and the full-frame Bitmap for a Smart Glance call, to the extractor; add `verifiedByOcr` to the result map and the `escalating` progress event to the route EventChannel
    - `ai/RouteTypes.kt` and `ai/RouteLogFormatter.kt`: add `Unverified` to `EscalationReason` and the string `unverified` to the route JSON and the `PulseNavHybrid` route line
    - Dart: `ui/morse_haptic_signatures.dart` add pure `uncertainPrefix()` (timings [0, 60, 80, 60, 80, 60], amplitudes [0, 160, 0, 160, 0, 160]); `datamodels/route_event.dart` parse `unverified` and add `RouteProgress.tryParse` for the `escalating` event; `datamodels/tactile_read_result.dart` add `verifiedByOcr` (default true when absent, not written to Firestore); `providers/ai_reader_provider.dart` set `deepVerifyBusy` on the progress event (reusing the existing busy state and DEEP VERIFY pill), and for a non-low-confidence result with `verifiedByOcr` false play `uncertainPrefix()` through `pulseRawWaveform` before the category prefix and Morse (the hint wins for a low-confidence result); `ui/widgets/ai_distillation_card.dart` show "Handwriting. Please confirm" in the live region
    - JVM tests (Kotest FunSpec with `check()`): the Property 35 test (`OcrEvidenceGroundingPropertyTest.kt`) and the Property 36 test (`SmartGlanceGatePropertyTest.kt`); `HybridTactileExtractorTest` cases with `FakeHybridModelGateway` for a printed pack delivered with `verifiedByOcr` true and one gateway call, an empty-OCR handwriting case escalated to Deep Verify with the full-frame Bitmap and `verifiedByOcr` false, offline, quota-blocked and cloud-disabled cases returning `UNKNOWN` with no second call, a failed escalation, a user-triggered Deep Verify not gated and the deterministic fallback not gated; `PromptBuilderTest` that both prompts contain the four rules; `RouteLogFormatterTest` for `escalationReason=unverified`
    - Dart tests: `uncertainPrefix` values and distinctness from every `activityStart`, `resetSwipeBuzz()`, the error pattern, every `categoryPrefix` and `tryDeepVerifyHint()`; `RouteEvent` round trip with `unverified` and `RouteProgress.tryParse`; `TactileReadResult` default; `AiReaderProvider` order (uncertain prefix, category prefix, Morse), no marker when `verifiedByOcr` is true, hint over marker, busy state during escalation; widget test for the card message and live region
    - Rebuild and verify on the phone: printed pack delivered by Smart Glance with no marker; handwritten prescription auto-escalated with the uncertain marker and a dose
    - **Property 35: OCR evidence and grounding**
    - **Property 36: Smart Glance gate decision**
    - **Validates: Requirements 6.61, 6.62, 6.63, 6.64, 6.65, 6.66, 6.68**
    - _Requirements: 2.31, 2.32, 2.33, 2.34, 6.61, 6.62, 6.63, 6.64, 6.65, 6.66, 6.67, 6.68, 6.69, 6.70, 6.71, 6.72, 6.73, 6.74, 6.75, 6.76_

  - [x] 9.18 Deafblind controls: volume keys run Smart Glance and Deep Verify, slow Morse defaults for new users
    - Note: it sits after 9.17 in the waves only because it edits `ai_reader_provider.dart`, `morse_haptic_signatures.dart` and `live_reader_screen.dart`, which 9.17 also edits; it does not need 9.17's gate. Do not touch task 7.23 or task 9.17. Tasks 9.2 and 9.15 mention `morse_unit_ms` 80; those are done and stay as history, this task supersedes the value
    - Files likely touched. Kotlin: `MainActivity.kt`, `bridge/PulseNavBridge.kt`, `bridge/ArgValidator.kt`, new `bridge/VolumeKeyMapper.kt`, delete `bridge/MorseUnit.kt`. Dart: `datamodels/tactile_preferences.dart`, `datamodels/app_remote_config.dart`, `datamodels/volume_key_event.dart`, `core/ai_orchestrator.dart`, new `core/volume_key_action.dart`, `providers/ai_reader_provider.dart`, `screens/live_reader_screen.dart`, `screens/calibration_screen.dart`, `services/native_bridge_service.dart`, `ui/morse_haptic_signatures.dart`. Root: `remoteconfig.template.json`. Tests: `test/services/remote_config_template_test.dart` plus the new tests below
    - Morse defaults for new users only: `TactilePreferences` defaults `morseUnitMs` 250 (was 80) and `interLetterGapMultiplier` 6.0 (was 3.0); the ranges 60..250 ms and 3.0..6.0 stay. Change the constructor defaults and the tolerant `fromJson` fallbacks in `tactile_preferences.dart` (the `fallback: 80` and `fallback: 3.0` arguments of the clamped readers, so a missing, null or wrong-type field yields 250 and 6.0 while a stored in-range value stays). Change `AppRemoteConfig` `morseUnitMs` default, the `fromJson` fallback and the `fromRemote` `?? 80` fallback to 250. Change the `effectiveInterLetterGap` default and its doc comment in `core/ai_orchestrator.dart` from 3.0 to 6.0. Never rewrite an existing `tactile_prefs` document. Check `MorseTiming` defaults in `core/morse_codec.dart` (80 and 3.0): change them to 250 and 6.0 only if no golden or parity vector depends on the default, otherwise leave them and say so in the task notes. Leave `DrillAttempt.unitMsUsed` fallback 80 (it records a historical value, not a user default) and say so
    - Remote Config: `morse_unit_ms` compiled default 250 in `AppRemoteConfig`; set `morse_unit_ms` to `250` in `remoteconfig.template.json`; update `test/services/remote_config_template_test.dart` (the template still equals `AppRemoteConfig.defaults` except `cloud_fallback_model`); seeding in `seedIfNeeded` and the guest path in `RemoteConfigResolver` use the new effective value; redeploy with `firebase deploy --only remoteconfig --project fbailogic26vrt-3039` (if the CLI is unavailable, leave the exact command in the README). Update the README line that names the template value if there is one. Glossary "T" is 250 ms (done in requirements). Learning mode already reads the effective values, so it uses 250 and 6.0 for new users; add a test that proves it
    - Volume keys, Kotlin: `MainActivity` overrides `onKeyDown` and `onKeyUp` and calls `bridge.handleVolumeKey(keyCode, event)`; it returns false while `volumeKeysActive` is false (system volume), otherwise consumes key-down and key-up for `KEYCODE_VOLUME_UP` and `KEYCODE_VOLUME_DOWN` and on key-down emits `{"type":"volumeKey","direction":"up"|"down","repeatCount":n,"otherKeyDown":b}` with no `morseUnitMs`; the pure `bridge/VolumeKeyMapper.kt` (no Android imports) maps key codes and builds the event map; remove `morseUnitMs`, `DEFAULT_MORSE_UNIT_MS`, the limit tick and `MorseUnit` from the bridge and delete `MorseUnit.kt`; add the `setKeepScreenOn` command (`ArgValidator.setKeepScreenOn` with `on` (bool), `FLAG_KEEP_SCREEN_ON` through `window.addFlags` or `clearFlags` on the main thread, cleared in `onDestroy`)
    - Volume keys, Dart: `VolumeKeyEvent` drops `morseUnitMs`, gains `repeatCount` (default 0) and `otherKeyDown` (default false), keeps strict `tryParse` (requirement 1.26); add `NativeBridgeService.setKeepScreenOn(bool)`; create the pure `core/volume_key_action.dart` with `VolumeKeyAction.decide(direction, repeatCount, otherKeyDown, playing, busy)` returning SmartGlance, DeepVerify, StopPlayback, Busy or Ignore in the order of Property 37; `AiReaderProvider.onVolumeKey` acts on the result: SmartGlance and DeepVerify play the same `pressConfirm()` through `pulseRawWaveform` within 50 ms, record `pressAt` from an injectable clock and then call the existing Smart Glance and `triggerDeepVerify()` paths, StopPlayback calls `stopHaptics()` within 50 ms and starts no request, Busy plays `busyBuzz()` once, Ignore does nothing; StopPlayback, Busy and Ignore set no `pressAt`; no haptic while Deep Verify processes. Before it starts any result playback (Uncertain_Prefix, Category_Prefix, Morse, Try_Deep_Verify_Hint) for a result that follows a volume key press, `AiReaderProvider` waits `PlaybackGate.delayBeforePlayback(pressAt, clock.now())` and then clears `pressAt`; results from on-screen triggers are not delayed (requirement 7.35). `LiveReaderScreen` forwards `volumeKeyEvents` to the provider (remove its `morseUnitMs` saving), is the only screen that calls `setVolumeKeysActive(true)`, calls `setKeepScreenOn(true)` with it and `false` for both when inactive. `CalibrationScreen` removes the `volumeKeyEvents` subscription, the `setVolumeKeysActive` calls, `volumeKeyStepMs` and the help text "Volume up and down change the Morse unit"; sliders only
    - Haptics and start state: add pure builders `pressConfirm()` ([40] at [255], one pattern for both volume keys, no direction parameter), `busyBuzz()` ([150] at [150]) and `readyPattern()` ([60, 80, 250] at [180, 0, 255]) to `ui/morse_haptic_signatures.dart`, and the pure `PlaybackGate.delayBeforePlayback(DateTime pressAt, DateTime resultAt, {int minGapMs = 500}) -> Duration` (zero when `resultAt - pressAt >= minGapMs`) in `lib/core/playback_gate.dart`; if the distinctness test of Property 38 fails for a pair, change the new pattern, never an existing one. `LiveReaderScreen` plays `readyPattern()` once when `startCameraPipeline()` returns true. `ReaderState.mode` defaults to `ReadingMode.smartGlance` (it was `spell`), and the caregiver can still switch to Spell; the two-finger double tap, the 800 ms two-finger press and the 72dp Deep Verify button stay. First launch: the caregiver handles the camera permission dialog and onboarding, later launches open directly on Live Reader (requirements 2.40, 2.41); check that the existing startup flow does this and fix it only if it does not
    - Retire Property 23, optional task 1.12 (already rewritten as retired) and `MorseUnit.step`; nothing else uses `step`
    - Dart tests: new `TactilePreferences()` is 250 and 6.0; `fromJson` of an empty map gives 250 and 6.0; a stored 80 and 3.0 survive `fromJson`, `toJson` and a save; `AppRemoteConfig` defaults and fallbacks give 250; template test; seeding with the new value and the saved-value-wins case; `VolumeKeyEvent` parsing (valid with and without the optional fields, wrong types, missing direction, no `morseUnitMs`); Property 37 test with kiri_check (`maxExamples` at least 100) in `test/core/volume_key_action_test.dart`; Property 38 test in `test/ui/haptic_signatures_test.dart` with exact values of `pressConfirm()`, `busyBuzz()` and `readyPattern()` and the pairwise distinctness rule against every listed pattern (use the real error pattern values; if the error pattern is only a platform `HapticFeedback` call, define its waveform first or exclude it and say so); Property 39 test with kiri_check (`maxExamples` at least 100) and a fake clock in `test/core/playback_gate_test.dart` (delay never negative, zero at 500 ms or more, `minGapMs - elapsed` below it, examples 0 ms gives 500 ms and 200 ms gives 300 ms); provider and widget tests with a fake `NativeBridgeService` and the fake clock: Up calls `runSmartGlance(deepVerify: false)` and Down calls `runSmartGlance(deepVerify: true)` in Spell and Smart Glance mode, Up and Down both play the identical `pressConfirm()` before the request, a fast result (deterministic fallback or offline) starts playback no earlier than 500 ms after the press and a result after 500 ms or more starts without extra delay, a press that stops playback or is ignored or busy opens no gate, a press during playback calls `stopHaptics()` and starts no request, a press while busy plays `busyBuzz()` and starts no request, repeat and both-keys events do nothing, the ready pattern plays once after `startCameraPipeline` returns true, `setKeepScreenOn` and `setVolumeKeysActive` follow the screen, the reader starts in Smart Glance, and `CalibrationScreen` never calls `setVolumeKeysActive(true)` and shows no volume help text
    - Kotlin JVM tests: `VolumeKeyMapperTest` (key code mapping, event map with `repeatCount` and `otherKeyDown`, no `morseUnitMs`), the `setKeepScreenOn` cases in the `ArgValidator` tests (missing, non-bool, valid), and the consume or pass-through decision if it is written as a pure function; remove `MorseUnitPropertyTest.kt` and any `MorseUnit` test
    - Rebuild and verify on the phone with a fresh install (clear app data): the app opens on Live Reader in Smart Glance mode, the ready pattern plays, Volume Up and Volume Down run Smart Glance and Deep Verify, each with the same single tick, a fast result never merges with the tick, a press during playback stops it, a press while a request runs gives the busy buzz, and the screen stays on. Also check that on Calibration the volume keys change the system volume
    - **Property 37: Volume key press decision**
    - **Property 38: New haptic builders are exact and distinct**
    - **Property 39: Playback gate delay**
    - **Validates: Requirements 7.26, 7.27, 7.28, 7.29, 7.30, 7.35, 2.35, 2.36, 2.37, 2.38, 2.39**
    - _Requirements: 1.5, 1.6, 1.11, 1.12, 1.25, 1.26, 1.27, 1.28, 1.29, 2.35, 2.36, 2.37, 2.38, 2.39, 2.40, 2.41, 3.9, 5.4, 5.17, 5.18, 5.19, 7.10, 7.25, 7.26, 7.27, 7.28, 7.29, 7.30, 7.31, 7.32, 7.33, 7.34, 7.35, 8.21, 8.22_

  - [ ] 9.19 Make Spell mode usable: larger reading strip, hold-to-spell and noisy OCR cleanup
    - Not started: parked; do not start until the user approves. Do not add acceptance criteria for it: the work below is covered by existing criteria 6.13, 7.1 and 7.16
    - Field findings (Nov 23 2026): the Spell ROI is about 160x25 px at a 720 px frame height (`CropGeometry.scaleRoi` gives 15, 40 and 160 px at the reference height) and the OCR text is capped at 64 characters. The user saw words on screen but felt no pulse, and the finger kept leaving the frame
    - Gaps against the spec: requirement 7.16 hold-to-spell (800 ms, under 10 px of movement) has its logic in `AiReaderNotifier.onSpellHold` but nothing calls it; requirement 6.13 noisy-OCR AI cleanup in Spell mode is not implemented, because `readingMode` is passed to Kotlin and not used
    - Candidate work: enlarge the Spell strip (wider and taller, scaled with the frame height); wire hold-to-spell to `onSpellHold`; implement the noisy-OCR cleanup with the ROI Bitmap for Spell mode; investigate why visible words did not pulse (alignment, lock and snap path, the 64 character cap, or the lock condition); add a haptic guidance cue when the finger leaves the frame
    - _Requirements: 6.13, 7.1, 7.16_

  - [x] 9.20 Flat editorial visual redesign with light gamification
    - Presentation only: no new persisted data, no new providers beyond read-only derivations, no sound, no animation over 300 ms, and `MediaQuery.disableAnimations` turns off non-essential animation. Keep every callback, provider, Semantics label and haptic call. Do not touch tasks 7.23, 9.17 or 9.19. Follow `.kiro/skills/ui_redesign.md` and the design section "Flat Editorial Visual Design"
    - Ordering: it must run after 9.18 (wave 38, after 9.19) because it edits `screens/live_reader_screen.dart` and the AI reader card files that 9.17 and 9.18 also edit. It must keep 9.18's volume key wiring (`volumeKeyEvents` forwarding, `setVolumeKeysActive`, `setKeepScreenOn`, `readyPattern()`, the Smart Glance default mode) exactly as it is and only restyle the widgets around it
    - Files. Tokens and theme first: `ui/app_colors.dart` (add the 12 editorial fields to `AppColorPalette`, all non-null in Light, Dark and High-Contrast, Light values from requirement 2.9), `ui/app_typography.dart` (type scale of requirement 10.8), `ui/app_spacing.dart` (radiusTile 16, radiusField 12, radiusSegment 10, keyGap 10), `ui/app_theme.dart` (elevation 0, NavigationBar, slider, card, field and button themes for the three palettes). `pubspec.yaml` `fonts:` for Plus Jakarta Sans, `assets/fonts/` with weights 500, 600, 700, 800 and the SIL OFL file, a README entry for the font and license, and no `google_fonts` runtime fetch
    - Files. Shared widgets second: the shared control widget (`PillButton`, with `TactileControl` delegating to it), the new pure `ui/chip_style.dart`, `ui/plural.dart`, `core/progress_segments.dart`, `core/week_track.dart`, and the chip, progress track, week track and stats row widgets under `ui/widgets/`
    - Files. Screens last: `ui/primary_navigation_shell.dart` (labels Reader, Drill, Tune, Decks on one line, full names as Semantics labels, periwinkle indicator, bar at least 72dp, short app bar titles with the full name as header label), `screens/live_reader_screen.dart` (Spell | Smart Glance segmented pills, full-width Smart Glance and Deep Verify pills of at least 72dp, the volume hint line), `screens/learn_morse_screen.dart` (progress track, block path, Morse tiles, Block complete card), `screens/calibration_screen.dart`, `screens/caregiver_decks_screen.dart` (stats row, week track, colored deck cards, plural, share code ticket with Copy code through `Clipboard.setData`, outlined fields, cream banner), the onboarding and initialization screens, and the widgets `ai_distillation_card.dart`, the telemetry badges and status pills, `three_zone_morse_keypad.dart` (keep three full-height columns, hit areas and semantics; flat pads and a 2dp pressed ring), the Deep Verify button and the Hybrid Routing Inspector
    - `.gitignore`: confirm with `git check-ignore -v "UI UX -20261123T185914Z-1-001/x.jpg"` that the third-party screenshot folder is ignored (the root `.gitignore` already has `/UI UX -20261123T185914Z-1-001`) and that `git status` lists none of its files; never commit them
    - Investigate the duplicate "Deck 01" in the Decks list seen in a screenshot (likely a duplicate import by shareCode or a duplicate document), record the cause in the task notes, and dedupe the display or the import with no other data change
    - Tests (kiri_check with `maxExamples` at least 100, each tagged `// Feature: pulsenav-tactile-reader, Property N: <title>`): the contrast property test in `test/ui/palette_contrast_test.dart` that computes the WCAG ratio for every declared text/fill pair in all three palettes and checks every `AppColorPalette` field is non-null (Property 40), the chip mapping test in `test/ui/chip_style_test.dart` (Property 41), the progress segments test in `test/core/progress_segments_test.dart` (Property 42) and the week track test in `test/core/week_track_test.dart` (Property 43)
    - Widget tests: the four NavigationBar labels each render on one line at 360dp width and at 200 percent font scale, and the Semantics labels are the full destination names; each pill state (enabled, selected, disabled) exposes its state word ("Active", "Off", "Ready", "Playing") in Semantics; the AI card shows the mint, outlined and low-confidence cases with icon plus text; the keypad columns keep full height and a hit area of at least 56dp; "Copy code" writes the share code to a fake clipboard, plays the tactile confirmation and announces "Code copied" in a live region; the plural helper gives "1 prompt" and "8 prompts"; reduced motion disables the animations; no overflow at 200 percent font scale on each redesigned screen. Golden tests for Light, Dark and High-Contrast are optional
    - Rebuild and verify on the phone: screenshots of Reader, Drill, Tune and Decks in Light, Dark and High-Contrast; no overflow at 200 percent font scale; TalkBack reads the full destination names
    - **Property 40: Declared color pairs meet their contrast minimum**
    - **Property 41: Chip style mapping is total and never color-only**
    - **Property 42: Progress segments partition the block**
    - Morse cheat sheet (design "Morse Cheat Sheet"). Files: new `core/morse_cheat_sheet.dart` (`MorseCheatSheet.entries()`, `filter(query)`, `symbolName(char)`, generated from the `MorseCodec` table with no second table), new `screens/morse_cheat_sheet_screen.dart` (pushed route with back control, search field, Letters, Numbers and Symbols sections, 3 columns below 600dp and 6 at 600dp or wider, 2 columns allowed at 200 percent font scale, "No match" state, flat tiles with glyph tiles, text pattern, symbol names and Semantics labels like "A, dot dash"), and edit `screens/learn_morse_screen.dart` (a "Cheat sheet" Pill_Control of at least 56dp, reachable during a drill session, opening does not count as an answer and does not change session state). A tile tap pulses the character through the existing `AI_Reader_Provider` pulse path with the effective `morseUnitMs` and gaps used by drills and plays the tactile confirmation; a tap during playback stops it; leaving the screen stops it; no AI call, no Firestore write, no drill attempt; Activity-Start haptics are not replayed
    - Cheat sheet tests: property test in `test/core/morse_cheat_sheet_test.dart` (kiri_check, `maxExamples` at least 100) for entries equal to the codec table and for `filter` returning exactly the entries whose character or name contains the query (Property 44). Widget tests in `test/screens/morse_cheat_sheet_screen_test.dart` with a fake `NativeBridgeService`: opens from the Drill tab; all codec characters are present; Semantics label format ("A, dot dash", "Question mark, dot dot dash dash dot dot"); a tap calls pulse with the effective timing; a tap during playback stops it; back stops playback; no overflow at 360dp width and at 200 percent font scale
    - Decks labels: label the week track "This week" (Monday to Sunday) and the stats row "Last 7 days", and keep both windows exactly as they are (calendar week for the track, trailing 7 days for the stats). `.kiro/skills/ui_redesign.md` stays gitignored and is not committed
    - **Property 43: Week track equals the distinct local weekdays of the current week**
    - **Property 44: Cheat sheet entries equal the codec table**
    - **Validates: Requirements 2.3, 2.8, 2.9, 2.24, 10.3, 10.4, 10.5, 10.16, 10.17, 10.19, 10.20, 10.25, 10.26, 10.39, 10.40, 10.44, 10.47**
    - _Requirements: 2.3, 2.7, 2.8, 2.9, 2.13, 2.23, 2.24, 2.25, 10.1, 10.2, 10.3, 10.4, 10.5, 10.6, 10.7, 10.8, 10.9, 10.10, 10.11, 10.12, 10.13, 10.14, 10.15, 10.16, 10.17, 10.18, 10.19, 10.20, 10.21, 10.22, 10.23, 10.24, 10.25, 10.26, 10.27, 10.28, 10.29, 10.30, 10.31, 10.32, 10.33, 10.34, 10.35, 10.36, 10.37, 10.38, 10.39, 10.40, 10.41, 10.42, 10.43, 10.44, 10.45, 10.46, 10.47_

  - [x] 9.21 Add the root LICENSE and root README for the public repository
    - Documentation only: no code changes and no build. Do not touch tasks 9.17 or 9.19
    - Copy `pulsenav/LICENSE` to the repository root `LICENSE` unchanged. It must be byte-identical: verify with `Get-FileHash` (SHA-256) on both files. `pulsenav/LICENSE` stays
    - Write the root `README.md` with the sections of criterion 1.31 and the rules of criterion 1.32, following the design subsection "Repository layout and public documentation". Leave a clear placeholder for the release APK download URL. Confirm that every linked path exists (the three Kotlin files under `pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/`, `pulsenav/README.md`, `.kiro/specs/pulsenav-tactile-reader`, `.kiro/skills`, `.kiro/settings/mcp.json`)
    - Keep `pulsenav/README.md` unchanged, except for one line that links back to the root README if useful
    - Run `git check-ignore -v LICENSE README.md .kiro/` and confirm that none of the three is ignored
    - Run a secret scan over the new files (no `AIza` keys, tokens, passwords) and confirm that they contain no third-party logos or brand names
    - Result: root `LICENSE` and `README.md` created. SHA-256 of both LICENSE files is CFC7749B96F63BD31C3C42B5C471BF756814053E847C10F3EB003417BC523D30 (identical). `git check-ignore -v LICENSE README.md .kiro` printed nothing (exit 1), so none is ignored. Secret scan (AIza keys, refresh_token, storePassword, UUID tokens, email addresses, third-party brand names) found no matches. All relative links in the README exist (Test-Path). The APK URL stays a placeholder. The opening paragraph of `pulsenav/README.md` was aligned with the root README (camera first, finger optional); its setup steps are unchanged.
    - _Requirements: 1.16, 1.17, 1.30, 1.31, 1.32_

## Notes

- Tasks marked with `*` are optional and can be skipped for a faster MVP
- Each task references specific requirement criteria for traceability
- Checkpoints ensure incremental validation after each phase
- Property tests validate universal correctness properties from the design (Properties 1 to 44; Property 23 is retired); unit, widget, emulator and device tests validate examples and integration points
- The SDK owns on-device versus cloud routing; the extractor never selects a route from `checkStatus()`
- Instrumented tests (including the Redmi Note 14 smoke test) need a physical device and are excluded from CI

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1"] },
    { "id": 1, "tasks": ["1.2"] },
    { "id": 2, "tasks": ["1.3", "1.6", "1.8", "1.10"] },
    { "id": 3, "tasks": ["1.4", "1.5", "1.7", "1.9", "1.11", "1.12", "1.13", "1.14", "1.15"] },
    { "id": 4, "tasks": ["1.16"] },
    { "id": 5, "tasks": ["1.17"] },
    { "id": 6, "tasks": ["3.1", "3.5", "3.14"] },
    { "id": 7, "tasks": ["3.2", "3.3", "3.4", "3.6", "3.7", "3.12", "3.13"] },
    { "id": 8, "tasks": ["3.8", "3.9", "3.10", "3.11"] },
    { "id": 9, "tasks": ["3.15"] },
    { "id": 10, "tasks": ["3.16"] },
    { "id": 11, "tasks": ["5.1", "5.4", "5.7", "5.9", "5.14", "5.16"] },
    { "id": 12, "tasks": ["5.2", "5.3", "5.5", "5.6", "5.8", "5.10", "5.11", "5.15", "5.17", "5.18", "5.19"] },
    { "id": 13, "tasks": ["5.12", "5.13", "5.20", "5.26"] },
    { "id": 14, "tasks": ["5.21", "5.27"] },
    { "id": 15, "tasks": ["5.22", "5.23", "5.28", "5.30"] },
    { "id": 16, "tasks": ["5.24", "5.25", "5.29", "5.32"] },
    { "id": 17, "tasks": ["5.31"] },
    { "id": 18, "tasks": ["7.1", "7.6", "7.9", "7.11", "7.13", "7.18"] },
    { "id": 19, "tasks": ["7.2", "7.3", "7.4", "7.5", "7.7", "7.8", "7.10", "7.12", "7.14", "7.17", "7.19", "7.20"] },
    { "id": 20, "tasks": ["7.15"] },
    { "id": 21, "tasks": ["7.16"] },
    { "id": 22, "tasks": ["7.21", "7.22"] },
    { "id": 23, "tasks": ["7.23", "9.1", "9.2"] },
    { "id": 24, "tasks": ["9.3"] },
    { "id": 25, "tasks": ["9.4"] },
    { "id": 26, "tasks": ["9.5"] },
    { "id": 27, "tasks": ["9.6"] },
    { "id": 28, "tasks": ["9.7"] },
    { "id": 29, "tasks": ["9.8", "9.9"] },
    { "id": 30, "tasks": ["9.10"] },
    { "id": 31, "tasks": ["9.11"] },
    { "id": 32, "tasks": ["9.12", "9.14", "9.15"] },
    { "id": 33, "tasks": ["9.13"] },
    { "id": 34, "tasks": ["9.16"] },
    { "id": 35, "tasks": ["9.17"] },
    { "id": 36, "tasks": ["9.18"] },
    { "id": 37, "tasks": ["9.19"] },
    { "id": 38, "tasks": ["9.20"] },
    { "id": 39, "tasks": ["9.21"] }
  ]
}
```
