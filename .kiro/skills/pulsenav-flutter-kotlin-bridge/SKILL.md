---
name: pulsenav-flutter-kotlin-bridge
description: Rules for building or changing PulseNav's Flutter to Kotlin bridge (MethodChannel commands, EventChannel telemetry, haptics, CameraX/MediaPipe/ML Kit, hybrid Firebase AI Logic calls). Covers channel contract, threading, lifecycle cleanup, errors and tests. Use for any edit to native_bridge_service.dart, PulseNavBridge.kt, ArgValidator, MainActivity lifecycle or telemetry/route events.
---

# PulseNav Flutter <-> Kotlin Bridge

Source of truth: `.kiro/specs/pulsenav-tactile-reader/design.md` (Bridge, Threading, Error Handling, Testing) and requirements 1.x. If this skill and the spec disagree, the spec wins. This skill does not change Deep Verify or hybrid routing. Those stay as designed (SDK owns the on-device versus cloud choice, `deepVerify` selects the Deep Verify path).

## 1. Architecture

- Two channels only. MethodChannel `com.pulsenav.app/commands` for commands. EventChannel `com.pulsenav.app/telemetry` for streaming.
- No Pigeon, no `dart:ffi`, no ffigen. The design fixes the channel API as plain MethodChannel/EventChannel with `Map<String, dynamic>` and primitives.
- The command set is exactly: `startCameraPipeline`, `stopCameraPipeline`, `pulseMorse`, `pulseRawWaveform`, `pulseAlignmentTick`, `stopHaptics`, `runSmartGlance`, `setReadingMode`, `setVolumeKeysActive`, `setKeepScreenOn`, `formatMessage`, `setGestureExclusionRects`, plus the message commands of the incoming-message-reader spec (requirement 14): `getNotificationAccessState`, `openNotificationAccessSettings`, `openAppInfoSettings`, `rebindListener`, `getAllowedApps`, `setAllowedApps`, `listMessages`, `getMessageText`, `markRead`, `clearMessages`, `summarizeMessage`, `sendReply`, `launchSmsCompose`, `shareText`, `pickContact`, `getContactPermissionState`, `requestContactPermission`, `listContactPage`, `clearContactList`. Do not add commands without updating requirements 1.7 to 1.11 and the design first.
- The EventChannel carries events distinguished by a `type` key: `"frame"`, `"model"`, `"route"`, `"volumeKey"`, `"messagePosted"`, `"messageRemoved"`, `"listenerState"` (message events carry no body, number or name). `"volumeKey"` events (direction, repeatCount, otherKeyDown) also go out on this channel (req 1.5); Dart decides what a press does.
- Only `services/native_bridge_service.dart` touches `MethodChannel` or `EventChannel`. Screens and providers call its typed methods and streams.
- Firebase AI Logic is called from Kotlin only. Morse only: no Braille parameters, enums or vibration methods anywhere.

## 2. Contract rules

- Define channel names once: a `const` in `lib/core/app_constants.dart` and a `const val` in `bridge/PulseNavBridge.kt`. No inline channel strings. Both must match exactly.
- Both sides validate arguments. Kotlin validates with `ArgValidator` before any side effect and replies `result.error("invalid_arguments", reason, null)` on a bad call.
- Standard codec only over channels: bool, int, long, double, String, List, Map. Convert before sending: timestamps to epoch ms or ISO-8601 UTC string (as the datamodel specifies), enums to `.name` strings, rectangles to the field layout defined by `RoiRect`/`TelemetryFrame`.
- Optional `runSmartGlance` arguments (`deepVerify`, `cloudModel`, `inferenceMode`, `inferenceModeOverride`) are omitted or null when unset. Kotlin applies its documented defaults. Release builds ignore `inferenceModeOverride`.
- Dart parsing of events is strict and non-throwing: `TelemetryFrame.tryParse`, `RouteEvent.tryParse` and the model-event parser return `null` for malformed or wrong-type events. The stream drops them.

## 3. Threading

- Never run camera, landmark, OCR or AI work on the Android main thread.
- `ImageAnalysis` uses `STRATEGY_KEEP_ONLY_LATEST` at 15 to 30 FPS. Its executor runs only landmark and OCR calls, then hands results to the single-threaded `pipelineDispatcher`. Drop frames instead of queueing.
- Keep the analysis thread blocked for no more than 5 ms per frame. JSON encoding and event emission happen off that thread.
- Hybrid AI requests run in a coroutine scope off the main thread, with the timeouts from the design (cloud 5000 ms, Deep Verify 15000 ms). Do not change these values here.
- Send `result.success`, `result.error` and `eventSink.success` on the main thread. Platform channel replies must come from the platform thread.
- Every MethodCall gets exactly one reply: `success`, `error` or `notImplemented`. `startCameraPipeline` completes with `false` within 5 s (watchdog) when permission is denied or the camera is unavailable.
- Intentional fire-and-forget calls (for example `pulseAlignmentTick`) must still handle errors. Use `unawaited(...)` with an internal try/catch, or `.catchError`.

## 4. Lifecycle and leaks

- `MainActivity.onPause()` and `onDestroy()` call `bridge.shutdownHardware()`: `vibrator.cancel()`, unbind all CameraX use cases, cancel in-flight inference coroutines, all within 200 ms (req 1.4).
- `EventChannel.StreamHandler.onCancel` sets the sink to null and stops emission. Also clear it on engine detach.
- After any async ML Kit, MediaPipe or AI callback, check the sink is non-null and the job is active before emitting.
- Volume keys are consumed only while `volumeKeysActive` is true. Flutter sets it with `setVolumeKeysActive(true/false)` only from Live Reader, MessageReaderScreen and TactileKeyboardScreen (including Destination_Mode and Contact_Page_Mode) with its ShowScreen (never Calibration), together with `setKeepScreenOn`. Only the Reader starts Smart Glance or Deep Verify from a volume key.

## 5. Errors

- Kotlin to Dart: `invalid_arguments` for bad arguments. Camera failures are `false` from `startCameraPipeline`. Inference failures and timeouts return the deterministic fallback result with the proper `escalationReason`, not a channel error. Do not invent new error codes without adding them to the design's Error Handling table.
- Dart: `NativeBridgeService` catches `PlatformException` and `MissingPluginException` and throws typed exceptions from `core/app_exceptions.dart` (for example `NativeBridgeUnavailableException` from `bindChannels()`). Raw `PlatformException` never reaches providers or widgets.
- If `bindChannels()` fails, the app stays on the initialization screen with an on-screen message and a Flutter `HapticFeedback` error pattern. It never opens the camera screen.

## 6. Verification

Before marking a bridge task done:

1. `cd pulsenav; flutter analyze; flutter test`
2. `cd pulsenav/android; ./gradlew :app:testDebugUnitTest` (use `gradlew.bat` in PowerShell)
3. Dart tests use `TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger` with `setMockMethodCallHandler` and mock stream handlers for `NativeBridgeService`. Provider and widget tests use `FakeNativeBridgeService`. Cover success payloads, `PlatformException` mapping and malformed events.
4. Kotlin unit tests cover `ArgValidator`, `PulseNavBridge` with fake channel results (`invalid_arguments` paths, `startCameraPipeline` false within 5 s) and the pure modules. Hardware and lifecycle timing go in `androidTest`.
5. Sanity check: channel names identical in Dart and Kotlin, no heavy work on the main thread, `onCancel`, `onPause` and detach cancel vibrator, camera and coroutines, no Braille symbols, no Gemini 2.x names.
