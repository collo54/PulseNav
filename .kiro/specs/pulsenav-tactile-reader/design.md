# Design Document: PulseNav Tactile Reader

## Overview

PulseNav Tactile Reader is an offline-first Point-to-Read app for Deafblind users. The user points a finger at printed text. The app finds the word under the fingertip with on-device OCR, optionally distills a label to one or two words with Firebase AI Logic, and plays the result as vibrotactile International Morse Code. Vibrotactile Morse is the only output. There is no Braille and no audio.

The system has two parts inside `pulsenav-workspace/`:

- A Flutter app in `pulsenav/` for UI, state, theming, Firestore, Auth, App Check and Remote Config.
- A Kotlin Android pipeline for CameraX, MediaPipe Hand Landmarker, ML Kit OCR, vibration and hybrid AI inference. Flutter reaches it only through typed Platform Channels: MethodChannel `com.pulsenav.app/commands` and EventChannel `com.pulsenav.app/telemetry`. ffigen is not used.

There is no custom backend and no Cloud Functions. Adaptive decks, weekly summaries and starter seeding run in Dart on the device. Firestore Security Rules in `firestore.rules` (workspace root) are the only server-side logic.

### Key Design Decisions

| Decision | Rationale |
|---|---|
| Pure logic in small Dart and Kotlin modules with no I/O (codec, metrics, deck generator, summary calculator, config resolver, response parser, route policy, escalation policy, route ring buffer, alignment state machine). | These are the parts that can be tested with property-based tests. I/O sits behind thin interfaces that tests replace with fakes. |
| Morse waveform is computed twice: `morse_codec.dart` (UI preview, oscilloscope, Dart-side playback) and `TactileReaderHaptics.kt` (actual vibration). | The requirement (7.12) demands identical output. Parity is checked with shared generated vectors (Property 8). |
| Flutter passes only primitives and `Map<String, dynamic>` across channels. Both sides validate arguments before acting. | Matches requirement 1.12 and keeps a single failure mode (`PlatformException` with code `invalid_arguments`). |
| Firebase AI Logic is called from Kotlin only. | The hybrid on-device SDK (`firebase-ai-ondevice`) is Android-only and runs next to the camera frames, avoiding Bitmap transfer over channels. |
| The SDK owns the on-device versus cloud decision. The app sends every request through one hybrid `GenerativeModel` and reads the route from the response. | Hybrid routing is the judged feature. An app-side `checkStatus()` branch would replace the SDK's routing and hide it. `checkStatus()` is used only for download, warm-up and status display. |
| `PulseNavBridge` owns a single coroutine scope tied to the Activity lifecycle. | Lets `onPause()`/`onDestroy()` cancel vibration and unbind CameraX within 200 ms from one place. |
| Remote Config values go through an allow-list parser before use. | Any bad or deprecated value falls back to the compiled default (requirement 5.6, 5.7). |
| Learning writes use one Firestore `WriteBatch`. | Gives the atomic behaviour in 3.19, 3.20, 9.1, 9.2 and 9.7, and works offline. |

### Research Summary

- **Firebase AI Logic hybrid inference (Android).** `firebase-ai:18.2.0` with `firebase-ai-ondevice:16.0.0-beta08` lets one `GenerativeModel` run on-device or in the cloud. The on-device model is managed by AICore through the ML Kit Prompt API, so the app never names it. The API is public preview and needs `@OptIn(PublicPreviewAPI::class)`. Limits that shape this design: single-turn only, text plus at most one Bitmap, structured output through a response schema, a request budget under 4000 tokens, 256 output tokens, English, and foreground use only. `FirebaseAIOnDevice.checkStatus()`, `download()` and `warmUp()` manage the model. Docs: [Firebase AI Logic hybrid inference](https://firebase.google.com/docs/ai-logic/hybrid/android/get-started).
- **App Check.** The debug provider needs a debug token registered in the Firebase console, so it is limited to the debug variant. Release uses Play Integrity. Docs: [App Check for Android](https://firebase.google.com/docs/app-check/android/debug-provider).
- **Firestore offline persistence.** On Android, persistence is on by default. The Flutter plugin lets us set `Settings(persistenceEnabled: true, cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED)`. Batched writes work offline and commit when connectivity returns. Docs: [Firestore offline data](https://firebase.google.com/docs/firestore/manage-data/enable-offline).
- **Morse research.** The 3-letter block curriculum follows Plaisier et al. 2020. The sentence "THE CAT EATS THE CAKE" and the Play Suffix Only replay follow Kutner and Hadzidedic (MIO 2022). These are fixed by the requirements and are not re-evaluated here.

> Content on the Firebase AI Logic limits was rephrased from the requirements and official documentation for compliance with licensing restrictions.

### Package Migration (com.pulsenav.pulsenav to com.pulsenav.app)

The existing Flutter project was created with package `com.pulsenav.pulsenav`, and `MainActivity.kt` sits at `android/app/src/main/kotlin/com/pulsenav/pulsenav/`. The target package is `com.pulsenav.app`, so the channel names, Firebase registration and source tree must agree. Steps, in order:

1. In `android/app/build.gradle.kts`, set `namespace = "com.pulsenav.app"` and `applicationId = "com.pulsenav.app"`. Set `minSdk = 26`.
2. Move `MainActivity.kt` to `android/app/src/main/kotlin/com/pulsenav/app/MainActivity.kt` and change its `package` line. Delete the old `com/pulsenav/pulsenav` directory.
3. In `AndroidManifest.xml` (main, debug, profile), replace any hard-coded package references. Register `android:name=".PulseNavApplication"` on `<application>`. Add the `CAMERA` and `VIBRATE` permissions.
4. Register a new Android app `com.pulsenav.app` in the Firebase console, add its debug SHA-256 and release SHA-256, and replace `google-services.json`. Run `flutterfire configure` to regenerate `firebase_options.dart`. The old `com.pulsenav.pulsenav` registration is no longer used.
5. Create the new `bridge/`, `haptics/`, `vision/`, `ai/` folders under the new package.
6. `GeneratedPluginRegistrant.java` is generated by Flutter and is regenerated on the next build, so it needs no manual change.

Because the app has not shipped under the old id, no data migration is required. If it had, the old id would be a different Play Store app and could not be renamed in place.

## Architecture

### Component Layout

```mermaid
flowchart LR
    subgraph Flutter["Flutter (pulsenav/lib)"]
        direction TB
        UI["screens / layouts / widgets"]
        PROV["providers (Riverpod)"]
        CORE["core: morse_codec, learning_metrics,<br/>adaptive_deck_generator,<br/>weekly_summary_calculator, ai_orchestrator"]
        SVC["services: native_bridge_service,<br/>firestore_service, auth, app_check,<br/>remote_config_service"]
        MODELS["datamodels"]
        UI --> PROV --> CORE
        PROV --> SVC
        CORE --> MODELS
        SVC --> MODELS
    end

    subgraph Native["Kotlin (com.pulsenav.app)"]
        direction TB
        APP["PulseNavApplication<br/>(Firebase init, App Check)"]
        MAIN["MainActivity<br/>(lifecycle, volume keys)"]
        BRIDGE["PulseNavBridge<br/>(channels)"]
        VIS["FingerOcrAnalyzer<br/>(CameraX, MediaPipe, ML Kit OCR)"]
        HAP["TactileReaderHaptics"]
        AI["HybridTactileExtractor<br/>(one hybrid GenerativeModel,<br/>SDK picks the route)"]
        MAIN --> BRIDGE
        BRIDGE --> VIS
        BRIDGE --> HAP
        BRIDGE --> AI
        VIS -->|Context_Crop Bitmap, request-time OCR tokens<br/>(full frame for Deep Verify)| AI
        VIS -->|alignment state| HAP
    end

    SVC <-->|"MethodChannel commands<br/>EventChannel telemetry"| BRIDGE
    SVC <-->|offline cache| FS[("Cloud Firestore")]
    SVC --> RC[("Remote Config")]
    SVC --> AUTH[("Firebase Auth")]
    AI -->|cloud inference| GEM[("Gemini via Firebase AI Logic")]
    APP --> AC[("App Check")]
```

Dependency rules:

- `screens` and `layouts` read providers only. They never call services directly.
- `core/` has no Flutter or Firebase imports, so it runs in plain `dart test`.
- `datamodels/` has no dependencies other than `dart:core` and `meta`.
- Kotlin pure logic (`MorseWaveform`, `ResponseParser`, `RoutePolicy`, `EscalationPolicy`, `RouteLogFormatter`, `BackoffSchedule`, `DeterministicFallback`, `AlignmentStateMachine`, `ArgValidator`) has no Android imports. The Android-dependent classes call into it.

### Smart Glance Hybrid Inference Sequence

```mermaid
sequenceDiagram
    autonumber
    participant U as User
    participant F as Flutter (AIReaderProvider)
    participant B as PulseNavBridge
    participant H as HybridTactileExtractor
    participant SDK as Firebase AI Logic SDK (hybrid GenerativeModel)
    participant OD as AICore (on-device)
    participant C as Gemini (cloud, gemini-3.8-flash)
    participant HP as TactileReaderHaptics

    U->>F: two-finger double tap (Smart Glance)
    F->>B: runSmartGlance(useCloudFallback, maxWords, deepVerify = false, cloudModel?, inferenceMode?, inferenceModeOverride?)
    B->>B: validate args
    B->>H: extract(contextCropBitmap, requestTimeOcrText, opts)
    H->>H: RoutePolicy.preflight(onDeviceStatus, online)
    alt offline and on-device status is not AVAILABLE
        H->>H: skip the SDK call, no network (reason: offline)
    else call the SDK
        H->>SDK: generateContent (mode from opts, schema, temp 0.1)
        Note over H,SDK: The app does not branch on checkStatus(). The SDK picks the route.
        alt On-device model AVAILABLE
            SDK->>OD: run prompt
            OD-->>SDK: JSON
            Note over SDK,OD: ErrorCode.BUSY: H retries with 200/400/800 ms backoff within 1500 ms
            SDK-->>H: JSON + route = onDevice
            opt EscalationPolicy: onDevice result with confidence < 0.65 or handwriting, cloud allowed, online
                H->>SDK: resend with ONLY_IN_CLOUD (same Context_Crop Bitmap + OCR text)
                SDK->>C: generateContent
                C-->>SDK: JSON
                SDK-->>H: JSON + route = inCloud (escalationReason lowConfidence or handwriting)
            end
        else UNAVAILABLE or DOWNLOADING (for example Redmi Note 14)
            SDK->>C: fall back to cloud gemini-3.8-flash
            C-->>SDK: JSON
            SDK-->>H: JSON + route = inCloud
        end
    end
    alt no usable result (preflight skip, SDK exception, parse failure, timeout)
        H->>H: DeterministicFallback(ocrTokens) (under 10 ms, reason recorded)
    end
    H->>H: build RouteEvent, log PulseNavHybrid line
    H-->>F: EventChannel "route" event
    H-->>B: ExtractionResult(text, category, confidence, route, modelId, latencyMs, mode, status, reason)
    B-->>F: Map result
    F->>B: pulseMorse(categoryPrefix, text, timing prefs)
    B->>HP: play(prefix, waveform)
    F->>F: recordScanSession (Firestore, offline-capable)
```

The two `alt` branches inside "call the SDK" show what the SDK does, not what the app decides. The app builds the same request in both cases.

When `deepVerify` is true, the flow takes the separate path in the next diagram instead of the Smart Glance model, and the escalation `opt` block never runs.

### Deep Verify Sequence

```mermaid
sequenceDiagram
    autonumber
    participant U as User
    participant F as Flutter (AIReaderProvider)
    participant B as PulseNavBridge
    participant H as HybridTactileExtractor
    participant SDK as Firebase AI Logic SDK (second GenerativeModel, PREFER_IN_CLOUD)
    participant C as Gemini (cloud, gemini-4-hydrogen)
    participant OD as AICore (on-device)

    U->>F: Deep Verify button (72dp) or two-finger 800 ms long press
    F->>B: runSmartGlance(deepVerify = true, ...)
    B->>H: extract(fullFrameBitmap, fullOcrText, opts with deepVerify)
    H->>H: RoutePolicy.preflight(PREFER_IN_CLOUD, onDeviceStatus, online)
    alt offline and on-device status is not AVAILABLE
        H->>H: skip the SDK call (reason: offline), deterministicFallback
    else call the SDK (15000 ms limit)
        H->>SDK: generateContent (deep_verify_model, PREFER_IN_CLOUD)
        alt online
            SDK->>C: full frame + full OCR text
            C-->>SDK: JSON
            SDK-->>H: JSON + route = inCloud
            Note over H: recorded as deepVerifyCloud / deepVerify
        else offline and on-device AVAILABLE
            SDK->>OD: OCR text truncated to stay under 4000 tokens
            OD-->>SDK: JSON
            SDK-->>H: JSON + route = onDevice
            Note over H: recorded as onDevice / deepVerify
        end
    end
    alt cloud failure, timeout over 15000 ms, or parse failure
        H->>H: DeterministicFallback(ocrTokens)
    end
    H-->>F: ExtractionResult + route event (no escalation resend)
```

Timeouts. A cloud-capable request has a 10000 ms limit (raised from 5000 ms after device logs on a Redmi with Android 16 and about 200 ms RTT to Google showed a Smart Glance timeout at 5008 ms, while the same request took about 2.6 s from a desktop). A Deep Verify request has a 15000 ms limit. A request that cannot reach the cloud (`ONLY_ON_DEVICE`, which is also what `enable_cloud_fallback == false` forces) has a 1500 ms on-device limit. On timeout or failure, the extractor returns the on-device result if one exists, or the deterministic fallback.

### Point-to-Read Pipeline

```mermaid
flowchart TD
    CAM["CameraX ImageAnalysis<br/>15-30 FPS"] --> HL["MediaPipe Hand Landmarker<br/>Landmark_8"]
    HL -->|lost > 500 ms| LOST["tracking unavailable<br/>(telemetry flag)"]
    HL --> ROI["ROI 15-40 px above fingertip<br/>(720 px reference height, scaled)"]
    ROI --> OCR["ML Kit Text Recognition v2<br/>word / line in ROI"]
    OCR --> ALIGN["AlignmentStateMachine"]
    ALIGN -->|no text within 40 px| NONE["no pulses"]
    ALIGN -->|text above/below, not locked| TICK["20 ms tick @60 every N ms"]
    ALIGN -->|locked under text| SNAP["50 ms snap @160"]
    SNAP --> MODE{"reading mode"}
    MODE -->|spell| SPELL["encode word"]
    MODE -->|glance| GL["HybridTactileExtractor"]
    GL --> SPELL
    SPELL --> WF["MorseWaveform.build()"]
    WF --> VIB["Vibrator.vibrate(waveform)<br/>starts within 100 ms of snap"]
    CAM --> TEL["TelemetryFrame<br/>at 15-30 FPS"]
    ALIGN --> TEL
    WF --> TEL
    TEL -->|EventChannel| FL["Flutter: oscilloscope, pills, overlay"]
```

Threading: the `ImageAnalysis` executor only runs the landmark and OCR calls and hands results to a single-threaded `pipelineDispatcher`. Frame work that would exceed 5 ms (JSON encoding, event emission) is dispatched off the analysis thread. If OCR is still running when the next frame arrives, the analyzer drops that frame (`STRATEGY_KEEP_ONLY_LATEST`).

### Smart Glance Input and ROI Scaling

This section covers requirements 6.45 to 6.48, 7.23 and 7.24. Device evidence: every Smart Glance request on a handwritten prescription returned `UNKNOWN` or `BLANK` with confidence 0 and an empty `rawOcrSnippet`, while Deep Verify (full frame) returned `PARACET 2X3`, category dosage, confidence 0.85. Smart Glance had been sending the Spell-mode ROI, a strip 15 to 40 px above the fingertip and 160 px wide on a 640x480 analysis frame (about 160x25 px), and ML Kit ran only inside it, so neither the model nor the OCR text got a label. `Smart_Glance_Mode` is defined as distilling a whole label, so the input was a design gap, not a model fault.

| Mode | Image sent | OCR text sent |
|---|---|---|
| Spell | The small ROI (single word under the fingertip), unchanged | The ROI tokens, unchanged |
| Smart Glance, fingertip tracked | `Context_Crop`: about 60 percent of the upright frame width and 35 percent of its height, anchored above `Landmark_8`, clamped to the frame | ML Kit text over the same rectangle, run at request time |
| Smart Glance, no fingertip | The full upright frame | ML Kit text over the full upright frame, run at request time |
| Deep Verify | The full upright frame (unchanged) | Full-frame OCR text (unchanged) |

- **Pure geometry.** `vision/CropGeometry.kt` has no Android imports. `CropGeometry.contextCrop(frameW, frameH, fingerX, fingerY)` takes the upright frame size and the fingertip in upright pixels (or `null`), and returns an integer `CropRect(left, top, width, height)`. With a fingertip, the width is `round(0.60 * frameW)` and the height is `round(0.35 * frameH)`. The rectangle is horizontally centered on the fingertip and its bottom edge sits at the fingertip row minus the scaled 15 px ROI gap, so the label above the finger is inside it. It is then shifted (not shrunk) to lie inside the frame, so the size stays constant. Without a fingertip it returns the full frame. `CropGeometry.scaleRoi(frameH)` returns `RoiSpec(gapNearPx, gapFarPx, widthPx)` as `15 x s`, `40 x s` and `160 x s`, with `s = frameH / 720.0`, each rounded and at least 1.
- **Request-time OCR.** `FingerOcrAnalyzer` keeps the latest upright Bitmap of the analysis thread. When `runSmartGlance` is called, `HybridAiDelegate` asks the analyzer for a `SmartGlanceCapture` (the cropped Bitmap and the `CropRect`) and runs ML Kit Text Recognition v2 over that Bitmap once, off the analysis thread. The recognized text, with its tokens, becomes the `ocr` argument of `HybridTactileExtractor.extract`. `PromptBuilder` truncates it to its character budget, and the same text, cut to 500 characters, becomes `rawOcrSnippet` in the result and the `ScanSessionRecord`. The per-frame OCR that drives alignment still runs only in the small ROI.
- **One Bitmap per request.** `SmartGlanceCapture` is built with one `Bitmap.createBitmap` from the upright frame and handed to the extractor, which passes it to the gateway and to a possible `ONLY_IN_CLOUD` resend. No second copy is made, and the analyzer drops its reference after the request.
- **Analysis resolution.** `ImageAnalysis` is built with a `ResolutionSelector` whose target is 1280x720 (for example `ResolutionStrategy(Size(1280, 720), FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)`; confirm the builder names against the pinned CameraX version), so CameraX picks the closest supported size. The analysis rules do not change: 15 to 30 FPS, `STRATEGY_KEEP_ONLY_LATEST`, and no more than 5 ms of work on the analysis thread. Any extra work caused by the larger frame (bitmap conversion, landmark input resizing) stays off the analysis thread where it would exceed 5 ms.
- **ROI scaling.** The ROI offsets (15 to 40 px above `Landmark_8`) and width (160 px) are defined for a 720 px upright height and scaled by `CropGeometry.scaleRoi(actualUprightHeight)`. At an upright height of 720 px the numbers are unchanged. The reference is the upright frame height, so in portrait (a 1280x720 sensor frame becomes 720 wide and 1280 high) the scale is 1280/720. Telemetry stays normalized to the upright frame, so the Flutter overlay needs no change.
- **Testing.** `CropGeometryTest` (JVM, Property 31): the crop is 60 percent by 35 percent of the frame, always inside the frame for fingertips anywhere (including corners and outside the frame), a null fingertip gives the full frame, and `scaleRoi` is linear in the frame height and returns 15, 40 and 160 px at 720.

### Orientation and Rotation

This section covers requirements 1.21, 2.26 to 2.28, 7.21 and 7.22. Users keep moving the phone, so the app works in portrait, reverse portrait, landscape and reverse landscape and never locks orientation.

- **No recreation.** The `MainActivity` manifest entry already declares `configChanges` with `orientation|screenSize|density` (plus others), and no `screenOrientation` attribute is set. A rotation therefore does not recreate the activity, and the camera pipeline, haptics, `volumeKeysActive` and Flutter state continue.
- **Physical orientation to target rotation.** `FingerOcrAnalyzer` owns an `OrientationEventListener`. It maps the device angle (0..359, or `ORIENTATION_UNKNOWN`) to a `Surface.ROTATION_*` value through the pure function `OrientationMapper.surfaceRotation(degrees, previous)` (quarter-turn buckets with hysteresis; unknown keeps the previous value) and sets `targetRotation` on both the `Preview` and `ImageAnalysis` use cases within 500 ms. It never unbinds or rebinds. Using the physical sensor, not the display rotation, keeps this working when the system orientation lock is on.
- **Upright frames.** `ImageInfo.rotationDegrees` is still applied to every analyzed frame to produce an upright bitmap before MediaPipe and ML Kit. Landmark coordinates, the ROI (above the fingertip in the upright frame) and the telemetry fields are normalized to that upright frame.
- **Preview geometry.** The `Preview` `SurfaceRequest` transformation info (rotation and resolution) is converted by `OrientationMapper.quarterTurns(rotationDegrees)` into the clockwise quarter turns to apply to the Texture. The analyzer emits a new telemetry event `{"type":"preview","width":<upright int>,"height":<upright int>,"rotationDegrees":<0|90|180|270>}` whenever the geometry changes. The simplest way to give Flutter the initial value is a sibling command `getPreviewInfo` returning the same map (the `startCameraPipeline` result stays `bool`, so `getPreviewTextureId` is not extended). `ArgValidator` accepts it with no arguments.
- **Dart side.** `PreviewGeometry` (`datamodels/preview_geometry.dart`) has `width`, `height`, `rotationDegrees`, a strict `tryParse` (positive sizes, rotation in 0, 90, 180, 270, otherwise null), `toJson` and a `quarterTurns` getter. `NativeBridgeService` adds `previewEvents` (valid events only) and `getPreviewInfo()`. `LiveReaderScreen` wraps the `Texture` in `RotatedBox(quarterTurns)` inside an `AspectRatio` of the upright size, letterboxed (`FittedBox`/centered, never cropped). The ROI box and fingertip reticle overlay sits in the same box, so normalized telemetry lines up with the picture. The Texture stays excluded from the accessibility tree.
- **Layouts.** `AdaptiveShell` keeps its width breakpoints (below 600dp mobile, 600dp and above tablet split) and re-evaluates them on every orientation change through `LayoutBuilder`. Providers hold the state, so it survives the layout switch.
- **Testing.** A pure unit test covers `OrientationMapper` (device degrees to `Surface.ROTATION_*`, including boundaries, unknown and hysteresis, and transformation rotation to quarter turns). A Dart widget test covers `PreviewGeometry.tryParse` and the rotated, letterboxed texture box with an overlay alignment check. Manual device checks cover all four orientations, with and without the system orientation lock.

## Hybrid Routing

This section covers requirements 6.2 to 6.12, 6.21 to 6.26 (Deep Verify) and 7.18 to 7.20. The app asks the Firebase AI Logic SDK to route each request. It never picks a route itself.

### Principles

1. One `GenerativeModel` per `(modelName, mode, purpose)` is built with `Firebase.ai(backend = <backend>).generativeModel(modelName = cloud_fallback_model, onDeviceConfig = OnDeviceConfig(mode = <Inference_Mode>))`. `<backend>` is `GenerativeBackend.googleAI()` by default and `GenerativeBackend.agentPlatform()` (the Agent Platform Gemini API, formerly Vertex AI) when the build-time Gradle property `aiBackend` is `vertexAI`; the value name `vertexAI` stays as the property and wire value (requirements 6.35 to 6.38). The property is exposed to Kotlin as `BuildConfig.AI_BACKEND` and resolved by the pure `AiBackendSelector`. The backend is the only difference between the two builds: model names, `OnDeviceConfig`, routing, Deep Verify and App Check handling are identical. `vertexAI` is for a temporary lab project that uses Agent Platform credits (requires the Blaze plan), and the shipped value is `googleAI`. The default mode is `PREFER_ON_DEVICE`. Deep Verify (requirements 6.21 to 6.26) uses a second cached `GenerativeModel` with `modelName = deep_verify_model` (default `gemini-4-hydrogen`) and `InferenceMode.PREFER_IN_CLOUD`. It uses the stronger cloud model online, and the SDK can still run it on-device offline on a supported phone. Smart Glance stays `PREFER_ON_DEVICE` with `cloud_fallback_model`.
2. `checkStatus()` is used for three things only: starting `download()`, calling `warmUp()` and reporting `onDeviceStatus`. Its result is never used to choose between the on-device and cloud model.
3. After the response arrives, the extractor reads the route from the response (on-device or in-cloud) and records it as `actualRoute`.
4. The app makes only two routing decisions of its own: skip the SDK call when it can only fail (offline with no usable on-device model), and resend to the cloud after a weak on-device result. Both live in pure Kotlin objects.

The accessor the SDK exposes for the route on a response is read through the `HybridModelGateway` interface (see Kotlin Interfaces), so only one class depends on the exact SDK property name. It is confirmed against `firebase-ai:18.2.0` when that class is written.

### Routing Decision Table

"Status" is the on-device status at request time. "Not available" means `DOWNLOADABLE`, `DOWNLOADING` or `UNAVAILABLE`. Rows marked "SDK" are decided by the SDK. Rows marked "app" are decided by `RoutePolicy` before or after the SDK call.

| Inference mode | Status | Connectivity | Expected `actualRoute` | `escalationReason` | Decided by |
|---|---|---|---|---|---|
| PREFER_ON_DEVICE | AVAILABLE | online or offline | onDevice | none | SDK |
| PREFER_ON_DEVICE | not available | online | inCloud | none | SDK |
| PREFER_ON_DEVICE | not available | offline | deterministicFallback | offline | app (pre-flight skip) |
| PREFER_ON_DEVICE | AVAILABLE, result confidence < 0.65 or handwriting | online, cloud allowed | inCloud (resend) | lowConfidence or handwriting | app (escalation) |
| PREFER_ON_DEVICE | AVAILABLE, result confidence < 0.65 or handwriting | offline or cloud not allowed | onDevice (result kept) | none | app (escalation not allowed) |
| ONLY_ON_DEVICE | AVAILABLE | online or offline | onDevice | none | SDK |
| ONLY_ON_DEVICE | not available | online | deterministicFallback | onDeviceError | app (SDK exception caught) |
| ONLY_ON_DEVICE | not available | offline | deterministicFallback | offline | app (pre-flight skip) |
| PREFER_IN_CLOUD | any | online | inCloud | none | SDK |
| PREFER_IN_CLOUD | AVAILABLE | offline | onDevice | none | SDK |
| PREFER_IN_CLOUD | not available | offline | deterministicFallback | offline | app (pre-flight skip) |
| ONLY_IN_CLOUD | any | online | inCloud | none | SDK |
| ONLY_IN_CLOUD | any | offline | deterministicFallback | offline | app (pre-flight skip) |
| Deep Verify (PREFER_IN_CLOUD, `deep_verify_model`) | any | online | deepVerifyCloud | deepVerify | SDK |
| Deep Verify (PREFER_IN_CLOUD) | AVAILABLE | offline | onDevice | deepVerify | SDK (fallback) |
| Deep Verify (PREFER_IN_CLOUD) | not available | offline | deterministicFallback | offline | app (pre-flight skip) |
| Deep Verify (PREFER_IN_CLOUD) | any | online, cloud request fails or exceeds 15000 ms | deterministicFallback | none | app (no escalation resend) |
| any mode that allows on-device, on-device quota exceeded | any | online | inCloud (mode clamped to ONLY_IN_CLOUD) | quotaExceeded | app (mode clamp) |
| any mode, on-device error other than BUSY after retries | AVAILABLE | online, cloud allowed | inCloud (resend) | onDeviceError | app (post-failure resend) |

Other fallbacks that apply to every row: a cloud request that fails or times out (10000 ms, or 15000 ms for Deep Verify) returns the on-device result if one exists, otherwise the deterministic fallback. A failed Deep Verify request always returns the deterministic fallback, because Deep Verify has no earlier on-device result. An unparseable response is treated as a failure. An App Check token that cannot be obtained makes the cloud unavailable, so the row behaves as if cloud were not allowed. When the failure happened with no on-device run possible (status not `AVAILABLE`, or mode `ONLY_IN_CLOUD`), the recorded `escalationReason` is `none` and never `onDeviceError` (requirement 6.55). A reason set by the quota clamp (`quotaExceeded`) is kept.

### RoutePolicy and EscalationPolicy (pure Kotlin)

Neither object imports Android or Firebase classes, so JVM property tests cover them.

```kotlin
enum class InferenceModeName { PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD, ONLY_IN_CLOUD }
enum class OnDeviceStatus { AVAILABLE, DOWNLOADABLE, DOWNLOADING, UNAVAILABLE }
enum class Route { OnDevice, InCloud, DeepVerifyCloud, DeterministicFallback }
enum class EscalationReason { None, LowConfidence, Handwriting, DeepVerify, OnDeviceError, QuotaExceeded, Offline }

sealed interface Preflight {
    object Proceed : Preflight
    data class Skip(val reason: EscalationReason) : Preflight   // always Offline today
}
data class ModeClamp(val mode: InferenceModeName, val reason: EscalationReason)

object RoutePolicy {
    /** Skip when the SDK call can only fail: offline and the on-device model is not usable. */
    fun preflight(mode: InferenceModeName, status: OnDeviceStatus, online: Boolean): Preflight =
        if (!online && (status != OnDeviceStatus.AVAILABLE || mode == InferenceModeName.ONLY_IN_CLOUD))
            Preflight.Skip(EscalationReason.Offline) else Preflight.Proceed

    /** Quota or background: never start an on-device run. Does not read checkStatus(). */
    fun clampMode(mode: InferenceModeName, quotaBlocked: Boolean, foreground: Boolean): ModeClamp
}

object EscalationPolicy {
    /** Returns the reason to resend with ONLY_IN_CLOUD, or null when no resend should happen. */
    fun decide(actualRoute: Route, confidence: Double, handwriting: Boolean,
               cloudAllowed: Boolean, online: Boolean, tokenOk: Boolean,
               deepVerify: Boolean = false): EscalationReason?
}
```

`EscalationPolicy.decide` returns `LowConfidence` or `Handwriting` only when `actualRoute == OnDevice`, `!deepVerify`, `cloudAllowed`, `online`, `tokenOk`, and either `confidence < 0.65` or `handwriting`. Handwriting wins when both apply. A result that already came from the cloud is never resent, because a resend to the same cloud model would not change the answer. Deep Verify results (`DeepVerifyCloud`, or an `OnDevice` result produced by a Deep Verify request) are never resent either. The extractor passes `deepVerify` to `decide`, which returns `null` whenever it is true.

`cloudAllowed` is `enable_cloud_fallback && mode != ONLY_ON_DEVICE`. `clampMode` returns the requested mode unchanged unless the quota flag is set or the app is in the background, in which case a mode that could run on-device becomes `ONLY_IN_CLOUD` (reason `QuotaExceeded` for the quota case) and `ONLY_ON_DEVICE` stays as is, so the SDK exception path produces `OnDeviceError`.

### Route Event and Log Line

Every completed request, including skipped and failed ones, produces exactly one route event and one log line.

EventChannel event (type `"route"`, on the same channel as `"frame"` and `"model"`):

```json
{"type":"route","requestedMode":"PREFER_ON_DEVICE","onDeviceStatus":"UNAVAILABLE",
 "actualRoute":"inCloud","cloudModel":"gemini-3.8-flash","escalationReason":"none",
 "latencyMs":812,"appCheckProvider":"debug","aiBackend":"googleAI"}
```

| Field | Type and allowed values |
|---|---|
| `requestedMode` | `PREFER_ON_DEVICE`, `ONLY_ON_DEVICE`, `PREFER_IN_CLOUD`, `ONLY_IN_CLOUD` (the mode after override and clamping) |
| `onDeviceStatus` | `AVAILABLE`, `DOWNLOADABLE`, `DOWNLOADING`, `UNAVAILABLE` at request time |
| `actualRoute` | `onDevice`, `inCloud`, `deepVerifyCloud`, `deterministicFallback` |
| `cloudModel` | String up to 100 characters. The cloud model configured for this request (`deep_verify_model` for Deep Verify). Shown for context even when the route was `onDevice`. |
| `escalationReason` | `none`, `lowConfidence`, `handwriting`, `deepVerify`, `onDeviceError`, `quotaExceeded`, `offline` |
| `latencyMs` | int, 0 or greater |
| `appCheckProvider` | `debug`, `playIntegrity` |
| `aiBackend` | `googleAI`, `vertexAI` (the resolved `BuildConfig.AI_BACKEND`) |

Dart model:

```dart
// datamodels/route_event.dart
class RouteEvent {
  final InferenceModeName requestedMode;
  final OnDeviceStatus onDeviceStatus;
  final RouteKind actualRoute;
  final String cloudModel;
  final EscalationReason escalationReason;
  final int latencyMs;
  final AppCheckProviderName appCheckProvider;
  final String aiBackend; // "googleAI" (default) or "vertexAI"
  const RouteEvent({..., this.aiBackend = 'googleAI'});
  /// Strict: null unless type == "route", every enum string is a known value,
  /// cloudModel is a String of at most 100 characters, and latencyMs is an int >= 0.
  /// aiBackend is optional: absent means "googleAI"; present it must be "googleAI" or "vertexAI", else null.
  static RouteEvent? tryParse(Object? raw);
  Map<String, dynamic> toJson();   // includes "type": "route"
}
```

The Dart enums mirror the Kotlin ones: `RouteKind { onDevice, inCloud, deepVerifyCloud, deterministicFallback }` and `EscalationReason { none, lowConfidence, handwriting, deepVerify, onDeviceError, quotaExceeded, offline }`.

`tryParse` never defaults a field. Unknown enum strings, wrong types, a negative `latencyMs` or a missing key give `null`, and the stream drops the event the same way it drops a bad `TelemetryFrame`. `tryParse(toJson(e)) == e` for every valid event.

Logcat line (tag `PulseNavHybrid`, level INFO), built by the pure `RouteLogFormatter.format(event)`:

```text
route requestedMode=PREFER_ON_DEVICE onDeviceStatus=UNAVAILABLE actualRoute=inCloud cloudModel=gemini-3.8-flash escalationReason=none latencyMs=812 appCheck=debug aiBackend=googleAI
```

The line carries no prompt text, OCR text or tokens.

Failure line (requirement 6.43). When a call fails or times out, `HybridTactileExtractor.attempt()` writes one extra line with tag `PulseNavHybrid` at WARN level before the request continues to its fallback or resend. It is in addition to the single route line, which is still written once per request. It is built by the pure `RouteLogFormatter.formatFailure(kind, className, message, elapsedMs, phase)`:

```text
failure kind=timeout class=TimeoutCancellationException message="Timed out waiting for 10000 ms" elapsedMs=10010 phase=firstCall
```

`kind` is `timeout`, `busy`, `quotaExceeded` or `other`, and `phase` is `firstCall` or `resend`. The `attempt()` catch blocks, including the one for `TimeoutCancellationException`, call it. `formatFailure` cuts the message to its first 120 characters and replaces anything that looks like an API key or token (for example `AIza...` keys, `Bearer` values, `key=` or `token=` parameters and long base64-like strings) with `[redacted]`. OCR text and prompt text are never passed to it.

### Debug Inference_Mode Override

- The override lives in `inferenceModeOverrideProvider` (a `StateProvider<InferenceModeName?>`) in memory only. It is never written to Remote Config, Firestore or `TactilePreferences`, and the provider starts as `null` on every app start.
- `Calibration_Screen` shows a four-option selector (PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD, ONLY_IN_CLOUD) plus a "Use Remote Config value" option. The selector is built only when `kDebugMode` is true.
- `AIReaderProvider` passes the current override as `inferenceModeOverride` on each `runSmartGlance` call. It applies to the next request and nothing else.
- Kotlin honors the argument only when `BuildConfig.DEBUG` is true, so a release build ignores it even if sent.
- `HybridTactileExtractor` caches models in a map keyed by `(modelName, mode, purpose)`. A request with a new mode builds a model once, and later requests with the same pair reuse it. The Smart Glance model and the Deep Verify model (`deep_verify_model`, `PREFER_IN_CLOUD`) are separate entries. When Remote Config changes `cloud_fallback_model` or `deep_verify_model`, the old entries for that name are dropped.
- The override applies to Smart Glance requests only. A Deep Verify request always uses `PREFER_IN_CLOUD` with `deep_verify_model` (requirement 6.22) and ignores `inferenceModeOverride`.

### Expected Behavior by Device

| Situation | Redmi Note 14 (no AICore model) | Supported phone (model AVAILABLE) |
|---|---|---|
| `onDeviceStatus` shown in the inspector | `UNAVAILABLE` (or `DOWNLOADING` if a download is running) | `AVAILABLE` |
| PREFER_ON_DEVICE, online, clear print | `inCloud`, model `gemini-3.8-flash`, reason `none` | `onDevice`, `modelId` "on-device", reason `none` |
| PREFER_ON_DEVICE, online, handwriting | `inCloud`, reason `none` (the SDK already used the cloud, so no resend) | `onDevice` result, then `inCloud` resend, reason `handwriting` |
| PREFER_ON_DEVICE, airplane mode | `deterministicFallback`, reason `offline`, no network call | `onDevice`, reason `none` |
| ONLY_ON_DEVICE, online | `deterministicFallback`, reason `onDeviceError` | `onDevice` |
| PREFER_IN_CLOUD, online | `inCloud` | `inCloud` |
| ONLY_IN_CLOUD, online | `inCloud` | `inCloud` |
| Deep Verify, online | `deepVerifyCloud`, model `gemini-4-hydrogen`, reason `deepVerify` | `deepVerifyCloud`, model `gemini-4-hydrogen`, reason `deepVerify` |
| Deep Verify, airplane mode | `deterministicFallback`, reason `offline`, no network call | `onDevice`, reason `deepVerify` |

A judge can reproduce both rows of the table on one phone by switching the debug override. On the Redmi Note 14, the on-device column is covered by the fake gateway in JVM tests (see Testing Strategy), because the phone cannot run the on-device model.

### App Check and Judge Setup

- Debug builds install `DebugAppCheckProviderFactory`. The first run prints a debug token in Logcat. The token is registered in the Firebase console under App Check, then Apps, then Manage debug tokens. With the token registered, Firebase AI Logic works under App Check enforcement in the debug build, and the route event reports `appCheckProvider: debug`. Release builds use Play Integrity.
- The token is never committed. It is registered by hand, or pasted into the console from Logcat.
- `pulsenav/README.md` (requirement 1.17) has these sections: the hybrid routing design with the diagram above, the routing decision table, how to register an App Check debug token step by step, how to read the Hybrid Routing Inspector and the `PulseNavHybrid` Logcat line (`adb logcat -s PulseNavHybrid`), the debug Inference_Mode override, the expected behavior table for a device without AICore support and a supported device, the `aiBackend` Gradle property (`googleAI` default, `vertexAI` for a temporary lab project), and the Firebase project switch steps (replace `google-services.json`, run `flutterfire configure`, register the App Check debug token, enable Firebase AI Logic with the Gemini Developer API).

## Components and Interfaces

### Dart: Core (pure)

```dart
// core/morse_codec.dart
enum MorseSegmentKind { on, off }

class MorseSegment {
  final MorseSegmentKind kind;
  final int ms;
  final int amplitude; // 0 for off
  const MorseSegment(this.kind, this.ms, this.amplitude);
}

class MorseTiming {
  final int unitMs;                 // T, 60..250
  final double intraCharGapMultiplier; // default 1.0
  final double interLetterGapMultiplier; // 3.0..6.0
  final double wordGapMultiplier;   // 7.0..10.0
  final int dotAmplitude;
  final int dashAmplitude;
  final bool wordBoundaryThudEnabled;
  const MorseTiming({...});
  factory MorseTiming.fromPreferences(TactilePreferences p);
}

class MorseCodec {
  static const Map<String, String> table; // A-Z, 0-9, . , ? / -
  static bool isSupported(String ch);
  /// Uppercases, drops unsupported chars as word boundaries, collapses repeated boundaries.
  /// "ab#cd" -> ["AB", "CD"].
  static List<String> normalizeToWords(String text);
  /// ".-. --- / ...." style preview: letters separated by ' ', words by ' / '.
  static String toMorseString(String text);
  static List<MorseSegment> buildSegments(String text, MorseTiming t);
  /// Flat arrays for VibrationEffect.createWaveform. timings[0] is the initial off (0).
  static ({List<int> timings, List<int> amplitudes}) toWaveform(List<MorseSegment> s);
  static String decode(String morseString); // inverse of toMorseString, used by tests and drills
}
```

Waveform rules, matching requirement 7.10 and 7.11 (all durations are `round(multiplier * T)` in ms; rounding is half away from zero, which equals Kotlin `roundToInt` for the non-negative values used here):

- dot: `on(T, dotAmplitude)`; dash: `on(3T, dashAmplitude)`.
- Between symbols in a letter: `off(intraCharGapMultiplier * T)`.
- Between letters in a word: `off(interLetterGapMultiplier * T)`.
- Between words: if the thud is enabled, `on(30, 70)` then `off(wordGapMultiplier * T)`. If not, only `off(wordGapMultiplier * T)`. No letter gap is added next to a word gap.
- No leading or trailing off segment. Adjacent off segments are merged. `toWaveform` prepends `0` as the first timing because Android waveforms start with an off interval.

```dart
// core/learning_metrics.dart
class LearningMetrics {
  static int levenshtein(String a, String b);
  /// levenshtein(expected, responded) / expected.length, clamped to [0, 1]. Empty expected -> 0 if responded empty else 1.
  static double normalizedLevenshtein(String expected, String responded);
  /// Returns a new matrix. Increments [expected[i]][responded[i]] for each i < min(len) where chars differ.
  static Map<String, Map<String, int>> updateConfusion(
      Map<String, Map<String, int>> matrix, String expected, String responded);
  static MorseLearningProfile applyAttempt(MorseLearningProfile p, DrillAttempt a);
  /// True when accuracy >= passRate (accuracy in 0..1).
  static bool blockPassed(double accuracy, double passRate);
  static String suffixToReplay(String expected, String entered); // Play Suffix Only
}
```

Confusion rule (design choice, since the requirement says "each substituted character"): compare position by position over the shorter length. A position where `expected[i] != responded[i]` is a substitution and increments `matrix[expected[i]][responded[i]]`. Inserted or missing characters (length difference) are not counted as substitutions. Letters are uppercased first.

```dart
// core/adaptive_deck_generator.dart
class AdaptiveDeckOptions {
  final int deckSize;       // 1..20, default 10
  final int maxWordLength;  // 2..3, default 3
  final int topLetters;     // 3
  final int topPairs;       // 3
  const AdaptiveDeckOptions({this.deckSize = 10, this.maxWordLength = 3, ...});
}

class AdaptiveDeckResult {
  final PracticeDeck deck;                // id 'adaptive_current', sourceType aiAdaptive
  final List<String> focusLetters;        // <= 3
  final List<(String, String)> focusPairs; // <= 3
}

class AdaptiveDeckGenerator {
  AdaptiveDeckGenerator({Random? random});
  AdaptiveDeckResult generate(MorseLearningProfile profile, AdaptiveDeckOptions opts, DateTime now);
}
```

Algorithm. Letters are unlocked letters only. Error rate per letter is `1 - correct/attempts` from `letterStats` (letters with 0 attempts have rate 0). Top letters are the 3 highest rates above 0. Top pairs are the 3 largest counts in `confusionMatrix`, ignoring pairs where either letter is locked. Candidate words are built from a static word list filtered to unlocked letters and length 2..maxWordLength. If fewer than `deckSize` words exist, the generator builds pseudo-words by drawing from the unlocked alphabet, weighted toward pair letters and focus letters. Each prompt is a single word, so the PracticeDeck "1 to 3 words" rule holds. When the unlocked alphabet has fewer than 2 letters the generator cannot form a 2-letter prompt. Block 0 has 3 letters and the app never unlocks fewer, so this is guarded by a precondition and reported as `AdaptiveDeckException` (see Error Handling).

```dart
// core/weekly_summary_calculator.dart
class WeeklySummary {
  final String weekId;                 // ISO week, e.g. '2025-W07'
  final double avgResponseLatencyMs;   // >= 0
  final double accuracyTwoLetterPct;   // 0..100
  final double accuracyThreeLetterPct; // 0..100
  final double levenshteinTrend;       // second-half mean minus first-half mean; negative = improving
  final int attemptCount;
}

class WeeklySummaryCalculator {
  /// Pure. Uses only attempts with timestamp in (now - 7 days, now]. Order of input does not matter.
  static WeeklySummary compute(List<DrillAttempt> attempts, DateTime now);
  static String weekId(DateTime t);
}
```

The calculator sorts attempts by `(timestamp, id)` before splitting into halves, which makes the result independent of input order and therefore deterministic. With no attempts every numeric field is 0.

```dart
// core/ai_orchestrator.dart (Dart-side policy only; inference is Kotlin)
class RemoteConfigResolver {
  /// ai_inference_mode actually used for Smart Glance.
  static String effectiveInferenceMode(AppRemoteConfig rc);   // ONLY_ON_DEVICE when !enableCloudFallback
  /// Debug override if set, otherwise effectiveInferenceMode(rc). Pure, never persists anything.
  static String resolveInferenceMode(AppRemoteConfig rc, {String? override});
  static int effectiveMorseUnitMs(AppRemoteConfig rc, TactilePreferences? prefs); // prefs wins, then clamp >= minPerceptible
  static double effectiveInterLetterGap(AppRemoteConfig rc, TactilePreferences? prefs);
}

class DeckValidator {
  /// null when valid, otherwise the index of the first invalid prompt.
  static DeckValidationError? validate(List<String> prompts); // 1..20 prompts, each 1..3 words of [A-Z0-9]
}

class TouchRecorder {
  /// Quantizes press intervals to 10 ms and cuts the total at 60000 ms.
  static List<TouchPulse> quantize(List<RawPress> presses);
}
```

### Dart: Datamodels

All classes are immutable (`final` fields, `const` constructors), implement `==`/`hashCode` by value, and provide `toJson()`, `fromJson(Map<String, dynamic>)`, `copyWith(...)`. They share a tolerant-parse helper set in `datamodels/json_helpers.dart`:

```dart
int readInt(Object? v, {required int fallback, int? min, int? max});
double readDouble(Object? v, {required double fallback, double? min, double? max}); // NaN/Infinity -> fallback
bool readBool(Object? v, {required bool fallback});
String readString(Object? v, {required String fallback, int? maxLength});
T readEnum<T extends Enum>(Object? v, List<T> values, T fallback);
List<T> readList<T>(Object? v, T? Function(Object?) item);
DateTime readTime(Object? v, {required DateTime fallback}); // Timestamp | int millis | ISO string
```

`fromJson` never throws. Wrong-typed, null or missing fields take the field default. Numeric fields clamp to the documented range. Timestamps are stored as `Timestamp` in Firestore by `FirestoreService` and as ISO-8601 UTC strings in `toJson()` (the Firestore converter swaps them), so `toJson`/`fromJson` stays a pure Dart round trip.

### Dart: Services

```dart
// services/native_bridge_service.dart
class NativeBridgeService {
  NativeBridgeService({MethodChannel? commands, EventChannel? telemetry});
  Future<void> bindChannels();               // throws NativeBridgeUnavailableException on failure
  Future<bool> startCameraPipeline();        // false on denied/unavailable within 5 s
  Future<void> stopCameraPipeline();
  Future<void> pulseMorse({
    required String text,
    required int unitMs,
    required double charGapMultiplier,
    required double wordGapMultiplier,
    required int dotAmplitude,
    required int dashAmplitude,
    String? categoryPrefix,
  });
  Future<void> pulseRawWaveform(List<int> timings, List<int> amplitudes);
  Future<void> pulseAlignmentTick(bool locked);
  Future<void> stopHaptics();
  Future<Map<String, dynamic>> runSmartGlance({
    required bool useCloudFallback,
    required int maxWords,
    bool deepVerify = false,                 // true: Deep Verify (full frame, deep_verify_model, PREFER_IN_CLOUD)
    String? cloudModel,                      // resolved cloud_fallback_model; null means Kotlin uses its compiled default
    String? inferenceMode,                   // resolved ai_inference_mode; null means PREFER_ON_DEVICE
    String? inferenceModeOverride,           // debug only; null or one of the 4 Inference_Mode names
  });
  Future<void> setReadingMode(String mode);  // 'spell' | 'glance'
  Future<void> setVolumeKeysActive(bool active); // true while Live Reader or Calibration is active
  Stream<TelemetryFrame> get telemetry;      // malformed events dropped
  Stream<OnDeviceModelEvent> get modelEvents;
  Stream<RouteEvent> get routeEvents;        // valid "route" events only
}
```

Command surface. The MethodChannel carries exactly the commands in requirements 1.7 to 1.11: `startCameraPipeline`, `stopCameraPipeline`, `pulseMorse`, `pulseRawWaveform`, `pulseAlignmentTick`, `stopHaptics`, `runSmartGlance`, `setReadingMode` and `setVolumeKeysActive`. Flutter calls `setVolumeKeysActive(true)` when Live Reader or Calibration becomes active and `setVolumeKeysActive(false)` when it becomes inactive, and Kotlin stores the value in `volumeKeysActive`. There is no separate AI configuration command. Flutter passes the resolved Remote Config values on each `runSmartGlance` call: `useCloudFallback` carries `enable_cloud_fallback`, `maxWords` carries `max_distilled_words`, `deepVerify` selects the Deep Verify path (default false), and the optional `cloudModel` and `inferenceMode` carry the model name and the resolved `ai_inference_mode`. When `deepVerify` is true, Flutter puts the resolved `deep_verify_model` in `cloudModel`, and Kotlin uses `PREFER_IN_CLOUD` regardless of `inferenceMode`. Because Flutter resolves them per request, a Remote Config change applies to the next request (requirement 5.5) with no extra message. When `cloudModel` is absent, Kotlin uses its compiled default for the path (`gemini-3.8-flash`, or `gemini-4-hydrogen` for Deep Verify), and when `inferenceMode` is absent it uses `PREFER_ON_DEVICE`. The SDK's routing picks on-device or cloud for each request, so no separate command is needed to choose a route.

The telemetry EventChannel carries three event types, distinguished by a `type` key: `"frame"` (a TelemetryFrame), `"model"` (on-device model state: `checkStatus` result and download states `DownloadStarted`, `DownloadInProgress`, `DownloadCompleted`, `DownloadFailed`) and `"route"` (a RouteEvent, see Hybrid Routing). `TelemetryFrame.tryParse` only accepts `type == "frame"` events and returns `null` for anything else. `RouteEvent.tryParse` does the same for `"route"`.

```dart
// datamodels/telemetry_frame.dart
class TelemetryFrame {
  final double fingerX, fingerY;           // 0..1
  final RoiRect roi;                       // normalized
  final String ocrSnippet;
  final AlignmentState alignment;          // none, near, locked
  final MorseSymbol symbol;                // dot, dash, gap, idle
  final String activeChar;
  final int timestampMs;
  final bool tracking;                     // optional on the wire, true when absent
  static TelemetryFrame? tryParse(Object? raw); // null for malformed/out-of-range or non-bool tracking
  Map<String, dynamic> toJson();
}
```

`tracking` is false when the AlignmentStateMachine reports `TrackingLost`. In that case `FingerOcrAnalyzer` still emits a frame with finger and ROI zeroed, alignment `none` and `"tracking":false`, and keeps emitting while no finger is found, so Flutter never infers tracking loss from silence. `LiveReaderScreen` shows TRACKING UNAVAILABLE from this flag and announces the change through a semantics live region (`SemanticsService.announce`). `tryParse` accepts an absent `tracking` as true and rejects a non-bool value (requirements 1.18 to 1.20, 2.21).

`tryParse` is the strict parser used on the live stream. `fromJson` (required by 3.17) is the tolerant variant that applies defaults. The stream uses `tryParse` so that invalid X/Y or symbols are discarded rather than defaulted (requirement 1.14).

```dart
// services/firestore_service.dart
class FirestoreService {
  FirestoreService(FirebaseFirestore db);
  static Settings get settings; // persistenceEnabled: true, cacheSizeBytes: CACHE_SIZE_UNLIMITED
  Stream<T?> watchDocument<T>(String path, T Function(Map<String, dynamic>) from);
  Future<void> setDocument<T>(String path, T value, Map<String, dynamic> Function(T) to, {bool merge = false});
  Future<void> updateDocument(String path, Map<String, dynamic> fields);
  Stream<List<T>> watchCollection<T>(String path, T Function(Map<String, dynamic>) from, {Query Function(Query)? build});
  Future<List<T>> queryCollection<T>(String path, T Function(Map<String, dynamic>) from, {Query Function(Query)? build});

  Future<void> commitDrillAttempt(String uid, DrillAttempt a, MorseLearningProfile p); // one WriteBatch
  Future<void> recordScanSession(String uid, ScanSessionRecord r);
  Future<void> seedIfNeeded(String uid, SeedBundle seed);               // one WriteBatch
  Future<void> writeAdaptiveDeck(String uid, PracticeDeck d, List<String> focus); // one WriteBatch
  Future<void> publishSharedDeck(String uid, PracticeDeck d);           // validates first
  Future<PracticeDeck> importCaregiverDeckByCode(String uid, String shareCode); // throws DeckNotFoundException
  Future<void> writeWeeklySummary(String uid, WeeklySummary s);
}
```

```dart
// services/document_paths.dart
abstract final class DocumentPaths {
  static String user(String uid) => 'users/$uid';
  static String tactilePrefs(String uid) => 'users/$uid/settings/tactile_prefs';
  static String learningProfile(String uid) => 'users/$uid/learning/morse_profile';
  static String scanSessions(String uid) => 'users/$uid/scan_sessions';
  static String scanSession(String uid, String id) => '${scanSessions(uid)}/$id';
  static String drillAttempts(String uid) => 'users/$uid/drill_attempts';
  static String drillAttempt(String uid, String id) => '${drillAttempts(uid)}/$id';
  static String practiceDecks(String uid) => 'users/$uid/practice_decks';
  static String practiceDeck(String uid, String id) => '${practiceDecks(uid)}/$id';
  static String weeklySummaries(String uid) => 'users/$uid/weekly_summaries';
  static String weeklySummary(String uid, String weekId) => '${weeklySummaries(uid)}/$weekId';
  static String sharedDecks() => 'shared_decks';
  static String sharedDeck(String code) => 'shared_decks/$code';
}
```

```dart
// services/firebase_auth_service.dart
class FirebaseAuthService {
  Future<AuthState> ensureSignedIn();      // never shows UI; local guest on failure
  Stream<AuthState> get states;            // guest | signedIn(uid)
  Future<LinkResult> linkEmail(String email, String password);
  Future<LinkResult> linkGoogle();
}
// services/app_check_service.dart
class AppCheckService { Future<void> initialize(); } // kDebugMode ? debug : playIntegrity
// services/remote_config_service.dart
class RemoteConfigService {
  Future<void> initialize();               // setDefaults, then unawaited(fetchAndActivate with 10 s timeout)
  AppRemoteConfig get current;
  Stream<AppRemoteConfig> get changes;
}
```

Guest handling. When `signInAnonymously()` is unavailable, the service emits `AuthState.guest`. Reading and local preferences work against the Firestore offline cache using a placeholder guest key only for in-memory state. Firestore writes are queued until a uid exists, then flushed. A connectivity listener retries within 10 seconds of regaining the network. Online failures retry up to 3 times, at least 5 seconds apart.

### Dart: Providers (Riverpod)

| Provider | Type | Responsibility |
|---|---|---|
| `appStartupProvider` | `FutureProvider<StartupState>` | Order: bind channels, App Check, Remote Config defaults, Auth, seeding. Holds the initialization screen on a bind failure. |
| `authProvider` | `StreamProvider<AuthState>` | Wraps `FirebaseAuthService.states`. |
| `preferencesProvider` | `AsyncNotifierProvider<..., TactilePreferences>` | Watches `tactile_prefs`, applies clamping, writes changes. |
| `remoteConfigProvider` | `StreamProvider<AppRemoteConfig>` | Current allow-listed config. |
| `themeProvider` | `NotifierProvider<..., AppThemeMode>` | Derives from preferences. |
| `telemetryProvider` | `StreamProvider<TelemetryFrame>` | Valid frames only. Also exposes connectivity and model state. |
| `inferenceModeOverrideProvider` | `StateProvider<InferenceModeName?>` | Debug-only, in-memory Inference_Mode override. Starts `null`, never persisted. |
| `routingInspectorProvider` | `NotifierProvider<..., RoutingInspectorState>` | Subscribes to `routeEvents`. Holds a `RouteRingBuffer` of at most 20 events, the last event, and the on-device model state. No debounce, so the UI updates on the next frame. |
| `aiReaderProvider` | `NotifierProvider<..., ReaderState>` | Spell, Smart Glance and Deep Verify triggers, category prefix, Morse playback, session recording, tap-to-stop. |
| `learningSessionProvider` | `NotifierProvider<..., LearningSessionState>` | Curriculum state machine, drills, keypad input, `commitDrillAttempt`. |

### Dart: Hybrid Routing Inspector

```dart
// core/route_ring_buffer.dart (pure)
class RouteRingBuffer {
  static const int capacity = 20;
  const RouteRingBuffer._(this._items);
  factory RouteRingBuffer.empty();
  /// Returns a new buffer. Appends [e] as the newest item and drops the oldest when over capacity.
  RouteRingBuffer add(RouteEvent e);
  List<RouteEvent> get oldestFirst;   // arrival order
  RouteEvent? get last;
}

// ui/widgets/hybrid_routing_inspector.dart
class HybridRoutingInspector extends ConsumerWidget {
  const HybridRoutingInspector({super.key, this.compact = false});
}
```

The widget reads `routingInspectorProvider`, `remoteConfigProvider` and `inferenceModeOverrideProvider`.

- **Summary block.** On-device model status, configured Inference_Mode (the override when set, with a "debug override" label), cloud model name, and for the last request: actual route, escalation reason, latency in ms and App Check provider.
- **History.** A scrollable list of up to 20 route events, newest first, each row showing route, reason and latency.
- **AI Distillation Card.** `ui/widgets/ai_distillation_card.dart` shows the last result: distilled text in a large Design_System style, category as icon plus text, Morse preview with tabular figures, route (on-device or cloud) as icon plus text, confidence, and a 72dp Replay `AccessibleControl` that replays through `AiReaderProvider` and increments `replayCount` in the recorded session. Text and category are exposed as a semantics live region for TalkBack and Braille displays. For a low-confidence Smart Glance result the card shows "Could not read. Try Deep Verify" with an icon instead (see Dart: Low-Confidence Hint). It sits in the right pane of `TabletSplitLayout` and in `MobileReaderLayout` (requirements 2.21, 2.23).
- **Camera preview and navigation.** The left pane shows the CameraX Preview through a Flutter `Texture` backed by a `TextureRegistry` SurfaceProducer, excluded from the accessibility tree and described by text ("Camera active, finger tracked"), with the ROI and reticle drawn on top (requirement 2.22). A bottom `NavigationBar` (72dp) switches the four primary destinations and emits the Activity-Start signature (requirement 2.25).
- **Placement.** In `TabletSplitLayout` it sits in the right pane, below the Oscilloscope and AI Distillation Card. In `MobileReaderLayout` it is an expandable panel (`compact: true`) that is collapsed by default and shows a one-line summary when collapsed.
- **Accessibility.** Each route and status uses an icon plus a text label (for example a phone icon with "ON-DEVICE", a cloud icon with "CLOUD", a magnifier-cloud icon with "DEEP VERIFY", a slash-cloud icon with "OFFLINE FALLBACK"). Color is never the only cue. The summary and each history row have a `Semantics` label that reads the full sentence, for example "Last request: cloud, reason none, 812 milliseconds". Hit areas follow the 56dp rule.
- **Timing.** `routingInspectorProvider` listens to `routeEvents` directly and updates state synchronously, so the widget rebuilds on the next frame, well inside the 200 ms limit in requirement 7.19. A widget test checks it with a fake event stream.
- Timing and latency numbers use tabular figures.

### Dart: Deep Verify Controls and Status

Deep Verify (requirements 6.21 and 7.14) has two triggers in `Live_Reader_Screen` while Smart_Glance_Mode is active:

- **Button.** An edge-anchored `Deep Verify` button, at least 72dp high (`edgeActionHeight`) and at least 56dp wide, with a `Semantics` label such as "Deep Verify, read the whole page with the stronger model". It shows an icon and a text label, so the state does not rely on color.
- **Gesture.** A two-finger long press of 800 ms anywhere on the reader surface.

Both call `AIReaderProvider.triggerDeepVerify()`, which calls `NativeBridgeService.runSmartGlance(deepVerify: true, cloudModel: deep_verify_model, ...)`. Both give the same tactile confirmation within 50 ms. While a Deep Verify request runs, the control shows a busy state with a text label and ignores a second trigger. The result then goes through the normal path: Category_Prefix, Morse playback, `recordScanSession`.

The status pill that shows ON-DEVICE vs CLOUD FALLBACK shows `DEEP VERIFY` (icon plus text) while a Deep Verify request is running and for the route of its result. The Hybrid Routing Inspector shows `DEEP VERIFY` as the route label for `deepVerifyCloud`, and shows the reason `deepVerify` for both the cloud and on-device Deep Verify rows. A Deep Verify request that the SDK ran on-device is labelled `ON-DEVICE` with the reason `deepVerify`. A Deep Verify offline skip is labelled `OFFLINE FALLBACK` with the reason `offline`.

### Dart: Low-Confidence Hint

This section covers requirements 2.29, 2.30 and 6.49 to 6.51. Device evidence showed Smart Glance results of `UNKNOWN`, `BLANK` and `NO TEXT` with confidence 0 being pulsed in Morse as if they were text. A user cannot tell that from a real word, so the app tells them to try Deep Verify instead.

```dart
// core/low_confidence.dart (pure)
class LowConfidence {
  static const double threshold = 0.3;
  static const Set<String> placeholders = {'UNKNOWN', 'BLANK', 'NO TEXT'};
  /// True when confidence < 0.3, or the trimmed, uppercased text is empty or one of the placeholders.
  static bool isLowConfidence(String distilledText, double confidence);
}

// ui/morse_haptic_signatures.dart (pure builder, added to the existing Haptic_Signatures)
/// Two pulses of 300 ms at amplitude 200 with one 150 ms gap: timings [0, 300, 150, 300], amplitudes [0, 200, 0, 200].
static HapticWaveform tryDeepVerifyHint();   // on MorseHapticSignatures, next to activityStart and resetSwipeBuzz
```

- **Distinct pattern.** The hint has 2 pulses of 300 ms, so it differs from every Activity-Start pattern (100 ms pulses, 100 ms gaps), from `resetSwipeBuzz()` (one 1200 ms pulse) and from the error pattern. A unit test asserts the pattern differs from `activityStart(1..4)`, `resetSwipeBuzz()` and the error pattern.
- **Skip and hint.** In `AiReaderProvider`, after a Smart Glance result arrives (not a Deep Verify result, requirement 6.51), `LowConfidence.isLowConfidence(text, confidence)` decides. When true, the provider skips the Category_Prefix and the Morse call, calls `NativeBridgeService.pulseRawWaveform` with `tryDeepVerifyHint()`, sets `ReaderState.lowConfidence = true`, and still calls `recordScanSession` with the normal record (`readingMode smartGlance`, the actual route, `confidence`, `rawOcrSnippet`). When false, the existing order applies (prefix, Morse, record).
- **Deep Verify.** A result of a `runSmartGlance(deepVerify: true)` call always takes the normal path, whatever its confidence or text.
- **Card and live region.** When `ReaderState.lowConfidence` is true, `AiDistillationCard` replaces the distilled text with "Could not read. Try Deep Verify" and a warning icon (icon plus text, not color alone), keeps the route and confidence rows, and exposes the message through the semantics live region, so the announcement happens within the 500 ms of requirement 2.21. The Replay control replays the hint, not Morse, for such a result. The state clears on the next result.

### Kotlin Interfaces

```kotlin
// PulseNavApplication.kt
class PulseNavApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        FirebaseApp.initializeApp(this)
        val factory = if (BuildConfig.DEBUG) DebugAppCheckProviderFactory.getInstance()
                      else PlayIntegrityAppCheckProviderFactory.getInstance()
        Firebase.appCheck.installAppCheckProviderFactory(factory)
    }
}
```

`DebugAppCheckProviderFactory` is referenced from a `debug` source set only (`src/debug/kotlin/.../AppCheckFactoryProvider.kt`), and the release source set has its own `AppCheckFactoryProvider` that returns Play Integrity. `firebase-appcheck-debug` is declared as `debugImplementation`. This keeps release builds free of the debug provider, as requirement 4.10 requires. Both source sets expose `object AppCheckFactoryProvider { fun create(): AppCheckProviderFactory }`, and `PulseNavApplication` calls it.

```kotlin
// MainActivity.kt
class MainActivity : FlutterActivity() {
    private lateinit var bridge: PulseNavBridge
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        bridge = PulseNavBridge(this, engine.dartExecutor.binaryMessenger)
    }
    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean =
        if (bridge.handleVolumeKey(keyCode)) true else super.onKeyDown(keyCode, event)
    override fun onPause()  { bridge.shutdownHardware(); super.onPause() }   // vibrator.cancel(), unbind CameraX
    override fun onDestroy() { bridge.shutdownHardware(); super.onDestroy() }
}
```

Volume keys are consumed only when `bridge.volumeKeysActive` is true (set by Flutter when Live Reader or Calibration is the active screen). Unit changes use `MorseUnit.step(current, delta)` (Property 23). At a bound, the value stays and a single tick is vibrated.

```kotlin
// bridge/PulseNavBridge.kt
class PulseNavBridge(activity: ComponentActivity, messenger: BinaryMessenger) {
    fun handleVolumeKey(keyCode: Int): Boolean
    fun shutdownHardware()
    val volumeKeysActive: Boolean
    // MethodChannel handler: startCameraPipeline, stopCameraPipeline, pulseMorse, pulseRawWaveform,
    // pulseAlignmentTick, stopHaptics, runSmartGlance, setReadingMode, setVolumeKeysActive
    // EventChannel stream handler: emits {"type":"frame",...} and {"type":"model",...}
}

object ArgValidator {
    sealed interface Result { data class Ok(val args: Map<String, Any?>) : Result; data class Invalid(val reason: String) : Result }
    fun pulseMorse(raw: Map<*, *>?): Result
    fun pulseRawWaveform(raw: Map<*, *>?): Result      // equal list lengths, non-negative timings, 0..255 amplitudes
    fun setReadingMode(raw: Map<*, *>?): Result        // "spell" | "glance"
    fun runSmartGlance(raw: Map<*, *>?): Result        // useCloudFallback (bool), maxWords (int), optional deepVerify (bool, absent means false), optional cloudModel (String), inferenceMode and inferenceModeOverride: absent, null or one of the 4 mode names
    fun setVolumeKeysActive(raw: Map<*, *>?): Result   // active (bool)
}
```

Invalid arguments produce `result.error("invalid_arguments", reason, null)` and no side effect.

**Camera permission.** This covers requirements 1.22 to 1.24. CAMERA is a dangerous permission, so declaring it is not enough and `FingerOcrAnalyzer.start()` returns false until the user grants it at runtime. The bridge adds two commands, neither of which takes arguments (`ArgValidator` accepts only a null or empty map):
- `requestCameraPermission` returns a status String: `granted`, `denied` (the user can be asked again) or `permanentlyDenied` (the system will not show the dialog again, detected as `shouldShowRequestPermissionRationale(CAMERA)` being false after a denied request). It replies exactly once, on the main thread. `MainActivity` registers an `ActivityResultContracts.RequestPermission` launcher in `onCreate` (before the activity is STARTED, as the API requires). If CAMERA is already granted, the command replies `granted` without showing a dialog. Otherwise a pending-result holder keeps the list of waiting `MethodChannel.Result` objects, so concurrent calls share one dialog; the launcher callback drains the list and replies to each with the status. If the activity is not resumed, the reply is `denied`. The holder is also drained with `denied` in `onDestroy` so no result is left unanswered.
- `openAppSettings` returns `bool`. It starts an `ACTION_APPLICATION_DETAILS_SETTINGS` intent for the package and replies true, or false if no activity can handle the intent.

Dart side: `NativeBridgeService.requestCameraPermission()` and `openAppSettings()` are typed: `requestCameraPermission()` returns `CameraPermissionStatus { granted, denied, permanentlyDenied }` (a platform error or unknown reply gives `denied`) and `openAppSettings()` returns `Future<bool>` (false on error). `cameraPermissionProvider` (a `NotifierProvider<..., CameraPermissionState>`) holds `granted`, `denied` or `permanentlyDenied` (plus `unknown` before the first request). The provider copies the status from the command and does not infer anything from timing. The "Open app settings" control is shown only in that state.

Flow in `LiveReaderScreen` when it becomes active: check `cameraPermissionProvider`, call `requestCameraPermission()` if not granted, and call `startCameraPipeline()` only after the status is `granted`. The 5 second limit applies to `startCameraPipeline`, so the timer starts after the permission is granted and never covers the time the user spends on the system dialog. On a denial the screen shows a "Camera permission needed" state (icon plus text, a live-region announcement, a haptic error pattern) with an "Allow camera" control and, in the `permanentlyDenied` state, an "Open app settings" control that calls `openAppSettings()`. The screen shows no spinner and starts no pipeline in this state. When the app returns from settings (`AppLifecycleState.resumed`), the screen re-checks the permission and starts the pipeline if it is now granted. `AndroidManifest.xml` in `src/main` declares `android.permission.INTERNET` and `android.permission.CAMERA`, so release builds can reach Firebase AI Logic, Auth, Firestore and Remote Config.

```kotlin
// haptics/MorseWaveform.kt  (pure)
data class MorseParams(val unitMs: Int, val intraGap: Double, val interLetterGap: Double, val wordGap: Double,
                       val dotAmp: Int, val dashAmp: Int, val thudEnabled: Boolean)
data class Waveform(val timings: LongArray, val amplitudes: IntArray)
object MorseWaveform {
    fun normalizeToWords(text: String): List<String>
    fun build(text: String, p: MorseParams): Waveform   // same rules and rounding as MorseCodec.toWaveform
}

// haptics/TactileReaderHaptics.kt
class TactileReaderHaptics(private val vibrator: Vibrator) {
    fun playMorse(text: String, p: MorseParams, categoryPrefix: TactileCategory?)
    fun playRaw(timings: LongArray, amplitudes: IntArray)
    fun alignmentTick(locked: Boolean)   // tick: 20 ms @60; snap: 50 ms @160
    fun cancel()
}
```

```kotlin
// vision/FingerOcrAnalyzer.kt
class FingerOcrAnalyzer(
    private val handLandmarker: HandLandmarker,
    private val textRecognizer: TextRecognizer,
    private val sink: FrameSink,
) : ImageAnalysis.Analyzer {
    override fun analyze(image: ImageProxy)
    /** Smart Glance input: the Context_Crop Bitmap of the latest upright frame (full frame when no fingertip). Null before the first frame. */
    fun captureContextCrop(): SmartGlanceCapture?
}
data class SmartGlanceCapture(val bitmap: Bitmap, val crop: CropRect)

// vision/CropGeometry.kt (pure, no Android imports)
data class CropRect(val left: Int, val top: Int, val width: Int, val height: Int)
data class RoiSpec(val gapNearPx: Int, val gapFarPx: Int, val widthPx: Int)
object CropGeometry {
    const val REFERENCE_HEIGHT = 720
    fun contextCrop(frameW: Int, frameH: Int, fingerX: Int?, fingerY: Int?): CropRect   // 60% x 35%, above the fingertip, clamped; full frame when fingerX or fingerY is null
    fun scaleRoi(frameH: Int): RoiSpec                                                   // 15 / 40 / 160 px at 720, linear in frameH
}

// vision/AlignmentStateMachine.kt (pure)
sealed interface AlignmentEvent { object Tick : AlignmentEvent; object Snap : AlignmentEvent; object TrackingLost : AlignmentEvent }
class AlignmentStateMachine(private val tickIntervalMs: Long, private val enabled: () -> Boolean) {
    fun onObservation(nowMs: Long, finger: PointF?, textBox: RectF?): List<AlignmentEvent>
}
```

```kotlin
// ai/HybridTactileExtractor.kt
enum class InferenceSource { OnDevice, InCloud, DeepVerifyCloud, DeterministicFallback }  // same values as Route
data class ExtractionResult(val distilledText: String, val category: String, val confidence: Double,
                            val inferenceSource: InferenceSource, val modelId: String, val latencyMs: Long,
                            val inferenceMode: InferenceModeName, val onDeviceStatus: OnDeviceStatus,
                            val escalationReason: EscalationReason)
data class ExtractorOptions(val maxWords: Int, val cloudFallbackEnabled: Boolean, val cloudModel: String,
                            val inferenceMode: InferenceModeName, val deepVerify: Boolean = false)
// deepVerify == true: cloudModel holds deep_verify_model and inferenceMode is PREFER_IN_CLOUD.
data class OcrToken(val text: String, val confidence: Float)

/** Thin wrapper over the SDK. The only class that touches GenerativeModel and reads the route from the response. */
interface HybridModelGateway {
    suspend fun generate(modelName: String, mode: InferenceModeName, purpose: RequestPurpose, prompt: String, image: Bitmap?): GatewayResponse
}
/** Explicit request purpose (requirement 6.53). The gateway never infers it from the mode. */
enum class RequestPurpose { SmartGlance, DeepVerify }
data class GatewayResponse(val json: String?, val route: Route)   // route read from the SDK response

/** Receives one RouteEvent per request: sends it to the EventChannel and writes the Logcat line. */
interface RouteReporter { fun report(event: RouteEvent) }

@OptIn(PublicPreviewAPI::class)
class HybridTactileExtractor(
    private val gateway: HybridModelGateway,
    private val onDeviceAdmin: OnDeviceAdmin,       // wraps checkStatus, download, warmUp(modelName: String); status reporting only
    private val reporter: RouteReporter,
    private val connectivity: ConnectivityProbe,
    private val foreground: ForegroundProbe,
    private val appCheck: AppCheckProbe,            // AppCheckProbe { val providerName: String; suspend fun tokenOk(): Boolean }
    private val clock: Clock = Clock.System,
) {
    suspend fun initialize(opts: ExtractorOptions)   // checkStatus -> download if DOWNLOADABLE, warmUp if AVAILABLE; reports status
    /** [image] is the Context_Crop Bitmap (Smart Glance), or the full-frame Bitmap when opts.deepVerify is true. [ocr] is the request-time OCR over the same region. */
    suspend fun extract(image: Bitmap?, ocr: List<OcrToken>, opts: ExtractorOptions, handwriting: Boolean): ExtractionResult
    val modelState: StateFlow<OnDeviceModelState>   // for display only
}
```

`extract` follows this order. Nothing in it chooses a model from the status value.

1. Read the current `onDeviceStatus` for reporting. Apply the debug override when `BuildConfig.DEBUG` and the argument is present.
2. `RoutePolicy.clampMode(mode, quotaBlocked, foreground)`. For Deep Verify the mode is `PREFER_IN_CLOUD` and the model name is `deep_verify_model`; the debug override is ignored.
3. `RoutePolicy.preflight(mode, status, online)`. On `Skip`, return the deterministic fallback with that reason. No SDK call is made.
4. Call `gateway.generate(cloudModel, mode, purpose, prompt, image)` (`purpose` is `DeepVerify` when `opts.deepVerify`, otherwise `SmartGlance`) with the retry loop for `BUSY` (`BackoffSchedule`) and the timeout from the Hybrid Routing section (15000 ms for Deep Verify). For Deep Verify, `image` is the full-frame Bitmap and the prompt carries the full OCR text. `PromptBuilder` truncates that text to the character budget below, so the request stays under 4000 tokens when the SDK runs it on-device.
5. Parse with `ResponseParser`. Set `inferenceSource` and `modelId` from `GatewayResponse.route` (`modelId` is "on-device" for `OnDevice` and the cloud model name for `InCloud`). For a Deep Verify request, a cloud route is recorded as `DeepVerifyCloud` with `modelId` = `deep_verify_model` and reason `DeepVerify`, and an on-device route (the SDK ran it offline) is recorded as `OnDevice` with `modelId` "on-device" and reason `DeepVerify`.
6. `EscalationPolicy.decide(route, confidence, handwriting, cloudAllowed, online, tokenOk, deepVerify)`. It returns `null` for every Deep Verify request, so a Deep Verify result is never resent. Otherwise, if it returns a reason, call `gateway.generate(cloudModel, ONLY_IN_CLOUD, SmartGlance, prompt, image)` and use that result when it parses. If the resend fails, keep the on-device result with reason `None`.
7. On `ONLY_ON_DEVICE` exceptions, return `DeterministicFallback.from(ocr)` with reason `OnDeviceError` (or `QuotaExceeded` when the clamp set it). On a parse failure or a timeout with no result, use the same reasons only when an on-device run could have happened. When no on-device run happened (the status is not `AVAILABLE`, or the mode is `ONLY_IN_CLOUD`), a cloud failure or timeout records reason `None` (requirement 6.55). The mapping is the pure `FailureReason.forCloudFailure(mode, status, clampReason)`, which keeps `QuotaExceeded` from the clamp. A Deep Verify cloud failure, a timeout over 15000 ms or a parse failure returns the deterministic fallback with reason `None`. An offline pre-flight skip returns it with reason `Offline`.
8. Build one `RouteEvent`, call `reporter.report`, and return the result.

`FirebaseAIOnDevice.checkStatus()` is called only inside `OnDeviceAdmin`. Its value feeds the status field of the route event, the on-device status pill and `RoutePolicy.preflight`. In `preflight` it is used only to avoid a call that cannot succeed offline.

`ForegroundProbe` (requirement 6.52) is backed by `ProcessLifecycleOwner.get().lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)`, read on the main thread through a thread-safe holder that a `DefaultLifecycleObserver` updates, instead of a started-activity counter. Device logs showed Deep Verify requested as `ONLY_IN_CLOUD` because the counter reported background while the app was visible. The process lifecycle also stays STARTED across a configuration change or an orientation change, and it is the right signal for a service-less single-process app. It needs `androidx.lifecycle:lifecycle-process` (added to `app/build.gradle.kts` if it is not already on the classpath). The pure `RoutePolicy.clampMode(mode, quotaBlocked, foreground)` is unchanged and keeps taking a plain Boolean, so existing tests stay valid.

`GatewayResponse.route` is the SDK's report of where the request ran. If the SDK exposes it differently in the pinned version, only the gateway implementation changes.

Model construction (requirements 6.2, 6.22 and 6.35 to 6.38), inside the real gateway. Deep Verify uses the same code with `modelName = deep_verify_model` and `mode = PREFER_IN_CLOUD`. `AiBackendSelector` is pure Kotlin:

```kotlin
enum class AiBackend { GoogleAI, VertexAI }
object AiBackendSelector {
    /** "googleAI" -> GoogleAI, "vertexAI" -> VertexAI, anything else (including empty) -> GoogleAI. Exact, case-sensitive match. */
    fun resolve(value: String): AiBackend
    /** The string written to route events and log lines: "googleAI" or "vertexAI". */
    fun wireName(b: AiBackend): String
}
```

`build.gradle.kts` reads `aiBackend` (default `googleAI`) with `buildConfigField("String", "AI_BACKEND", ...)`. When the value is not `googleAI` or `vertexAI`, the Gradle script writes `googleAI` and `AiBackendSelector.resolve` also falls back at runtime. The first time the gateway is built, it writes one debug-level Logcat line (tag `PulseNavHybrid`) naming the rejected value.

```kotlin
val backend = when (AiBackendSelector.resolve(BuildConfig.AI_BACKEND)) {
    AiBackend.GoogleAI -> GenerativeBackend.googleAI()
    AiBackend.VertexAI -> GenerativeBackend.agentPlatform()   // "vertexAI" is the property and wire value for the Agent Platform backend
}
val model = Firebase.ai(backend = backend).generativeModel(
    modelName = modelName,                       // cloud_fallback_model, or deep_verify_model for Deep Verify
    generationConfig = generationConfig {
        temperature = 0.1f
        maxOutputTokens = spec.maxOutputTokens   // 256 for Smart Glance, 1280 for Deep Verify (answer budget + thinking budget)
        responseMimeType = "application/json"
        responseSchema = ExtractionSchema.schema
        spec.thinking?.let { t ->                // from ThinkingPolicy.forRequest(purpose, modelName), see below
            thinkingConfig = thinkingConfig {    // Smart Glance: budget 0, or level MINIMAL for flash-lite; Deep Verify: budget 1024
                when (t) { is Budget -> thinkingBudget = t.tokens; is Level -> thinkingLevel = t.level }
            }
        }                                        // null: no thinking config (retry variant, or SDK without a level setter)
    },
    onDeviceConfig = OnDeviceConfig(mode = InferenceMode.valueOf(mode.name)),   // PREFER_ON_DEVICE by default
)
```

The gateway keeps models in a map keyed by `(modelName, mode, purpose, thinkingVariant)`, where `thinkingVariant` is `configured` or `none` (requirement 6.60), so the no-thinking retry model never replaces the normal one, and where `purpose` is the explicit `RequestPurpose` passed by the extractor (requirements 6.53 and 6.54), so a Smart Glance and a Deep Verify request that share a model name and mode never share a model or its thinking configuration. A new key builds a model once. Smart Glance (`cloud_fallback_model`) and Deep Verify (`deep_verify_model`, `PREFER_IN_CLOUD`) each have their own cached entry. The gateway remembers the last name used for each purpose. When a `runSmartGlance` call arrives with a different name for a purpose, the entries for the old name are dropped, so the new value applies to the next request (requirement 5.5). Resends use the `ONLY_IN_CLOUD` entry for the same Smart Glance model name.

Thinking configuration (requirements 6.44, 6.56 to 6.60). The gateway picks the config through the pure function `ThinkingPolicy.forRequest(purpose, modelName)`, so it can be unit tested:

| Purpose | Model name | Thinking config | maxOutputTokens |
|---|---|---|---|
| Deep Verify | any | `thinkingBudget = 1024` | 1280 |
| Smart Glance | contains `flash-lite` | `thinkingLevel = MINIMAL` | 256 |
| Smart Glance | any other | `thinkingBudget = 0` | 256 |

SDK check result (task 9.16, javap on firebase-ai 18.2.0): `ThinkingConfig.Builder` has `setThinkingLevel(ThinkingLevel)` and `ThinkingLevel.MINIMAL` exists, so the `flash-lite` row uses level MINIMAL. If the firebase-ai 18.2.0 `thinkingConfig` builder has no thinking-level setter (task 9.16 checks with javap and records the result), the `flash-lite` row sends no thinking config instead (requirement 6.58). Device and REST measurements on 23 Nov 2026 (firebase-ai 18.2.0, googleAI backend): `gemini-3.5-flash-lite` rejects `thinkingBudget = 0` with HTTP 400 "Request contains an invalid argument" (so every Smart Glance fell back to `deterministicFallback` after task 9.10), and accepts MINIMAL (1.6 s), LOW (2.4 s) and no config (2.3 s). `gemini-3.8-flash` accepts budget 0 (4.2 s) and LOW (4.1 s), rejects MINIMAL ("Thinking level MINIMAL is not supported for this model"), and with no config takes 4.6 s and 181 thought tokens.

Invalid-argument retry (requirements 6.59 and 6.60). When a cloud call that carried a thinking config fails with a ServerException for HTTP 400 INVALID_ARGUMENT, `HybridTactileExtractor` calls the gateway once more with the `none` thinking variant, inside the same cloud time limit as the first call (the remaining time of the one limit, not a new 10000 ms window), and writes one `PulseNavHybrid` line `thinkingRetry model=<name> reason=invalidArgument` (formatted by `RouteLogFormatter` if a helper is needed). The extractor retries at most once per request, and a second failure follows the normal failure path. This covers model names the name-based rule does not know.

Earlier measurements for `gemini-3.8-flash` (task 9.10): Rationale: `gemini-3.8-flash` is a thinking model, and with the default config it spent about 245 thinking tokens, took 5.1 to 5.7 s (over the former 5000 ms cloud limit) and ended with finishReason MAX_TOKENS and broken JSON because thinking consumed the 256-token output budget. With `thinkingBudget = 0` the same request returned valid JSON in about 2.6 s; `thinkingLevel LOW` took 3.8 s; `MINIMAL` is not supported for this model; `gemini-3.5-flash-lite` returned in 1.7 s.

Output token budget and cloud limit (requirement 6.44, 6.27). Thinking tokens count against `maxOutputTokens`, so the gateway takes `maxOutputTokens` from the same per-purpose `ThinkingPolicy` spec as the thinking budget: the answer budget (256) plus the thinking budget. Smart Glance uses 256 (thinking budget 0, or level MINIMAL for `flash-lite`). Deep Verify uses 1280 (1024 thinking plus 256 answer). Device measurements that drive this: on a Redmi with Android 16 and Wi-Fi at about 200 ms RTT to Google, a Smart Glance with `gemini-3.8-flash` and thinking budget 0 hit the 5000 ms limit (`failure kind=timeout ... elapsedMs=5008`) although the same request takes about 2.6 s from a desktop, so `HybridTactileExtractor.CLOUD_LIMIT_MS` is 10000 ms (the resend uses the same limit). A Deep Verify with `gemini-4-hydrogen` reached the cloud but failed after 6078 ms with `ResponseStoppedException ... MAX_TOKENS`, because the 1024-token thinking budget consumed the 256 `maxOutputTokens`. The `gateway model path used` log line also records the thinking budget and `maxOutputTokens`. The 15000 ms Deep Verify limit, the 1500 ms on-device limit and the Deep Verify routing do not change.

Pure helpers used by the extractor:

```kotlin
object ResponseParser { fun parse(json: String?, maxWords: Int): ParsedResponse? }     // null on any violation
object RoutePolicy / EscalationPolicy / RouteLogFormatter                               // see Hybrid Routing
object BackoffSchedule { fun delaysMs(maxRetries: Int = 3, startMs: Long = 200): List<Long> }
object DeterministicFallback { fun from(tokens: List<OcrToken>): ExtractionResult }
object PromptBuilder { fun build(ocrText: String, maxWords: Int): String }  // English, < 4000 tokens (char budget)
```

Request budget. The prompt text is capped at 6000 characters (about 1500 tokens) with the OCR text truncated first, leaving room for one image. The SDK does not expose `countTokens` use here (requirement 6.32 forbids it), so a character budget stands in.

## Data Models

Field lists, defaults and ranges follow requirement 3. Types are Dart. `DateTime` fields are UTC.

```mermaid
classDiagram
    class UserProfile {
      String uid
      String? displayName  (max 100)
      bool isAnonymous
      VisionHearingProfile visionHearingProfile
      String? pairedCaregiverUid
      bool onboardingDrillCompleted
      DateTime createdAt
      DateTime lastActiveAt
    }
    class TactilePreferences {
      int morseUnitMs = 80  (60..250)
      double intraCharGapMultiplier = 1.0
      double interLetterGapMultiplier = 3.0  (3.0..6.0)
      double wordGapMultiplier = 7.0  (7.0..10.0)
      int dotAmplitude = 220  (100..255)
      int dashAmplitude = 255  (120..255)
      bool wordBoundaryThudEnabled = true
      bool alignmentHapticsEnabled = true
      bool categoryPrefixEnabled = true
      AppThemeMode themeMode
    }
    class TactileReadResult {
      String id
      ReadingMode readingMode
      String rawOcrSnippet (max 500)
      String distilledText (upper, 1..3 words)
      String morsePreview
      TactileCategory category
      double confidence (0..1)
      InferenceSource inferenceSource
      String modelId
      InferenceModeName inferenceMode
      OnDeviceStatus onDeviceStatus
      EscalationReason escalationReason
      int latencyMs (>=0)
      bool wasOffline
      int replayCount (>=0)
      DateTime createdAt
    }
    class ScanSessionRecord
    class MorseLearningProfile {
      List~String~ curriculumOrder
      int currentBlockIndex (0..8)
      LearningPhase currentPhase
      List~String~ unlockedLetters
      Map~String,LetterMastery~ letterStats
      Map~String,Map~String,int~~ confusionMatrix
      List~String~ completedSentences
      List~String~ adaptiveFocusLetters
      int totalPracticeSeconds (>=0)
    }
    class LetterMastery { int attempts; int correct (0..attempts); int totalResponseMs; DateTime? lastPracticedAt }
    class DrillAttempt
    class PracticeDeck {
      String id
      String title (max 100)
      String description (max 500)
      List~String~ prompts (1..50, each 1..3 words)
      List~String~ targetLetters
      DeckSourceType sourceType
      String? shareCode
      DateTime updatedAt
    }
    class TelemetryFrame
    class AppRemoteConfig
    ScanSessionRecord --|> TactileReadResult : same fields plus session metadata
    MorseLearningProfile "1" --> "*" LetterMastery
```

Design notes on the models:

- `ScanSessionRecord` composes a `TactileReadResult` (the fields in requirement 3.11 are identical) and adds nothing else. It is a separate class so the session log schema can evolve.
- `inferenceSource` is an enum with `onDevice`, `inCloud`, `deepVerifyCloud` and `deterministicFallback`. `escalationReason` is an enum with `none`, `lowConfidence`, `handwriting`, `deepVerify`, `onDeviceError`, `quotaExceeded` and `offline`. `modelId` holds `gemini-4-hydrogen` (the configured `deep_verify_model`) for a `deepVerifyCloud` result.
- `inferenceMode` (default `PREFER_ON_DEVICE`), `onDeviceStatus` (default `UNAVAILABLE`) and `escalationReason` (default `none`) are enums stored by name. The tolerant `fromJson` uses `readEnum` with those defaults. They are copied from the Kotlin `ExtractionResult` map returned by `runSmartGlance`, and the same values appear in the matching `RouteEvent`.
- `RouteEvent` is a Datamodel in `datamodels/route_event.dart`. It is not stored in Firestore. Its parser is strict (`tryParse`), unlike the other Datamodels.
- `distilledText` is uppercased and cut to 3 words on parse. `MorseLearningProfile.confusionMatrix` drops zero or negative counts on parse. `LetterMastery.correct` is clamped to `0..attempts`.
- `curriculumOrder` is kept as stored. The 3-letter block groups used by the UI come from the fixed constant `kBlocks` in `app_constants.dart` (`AFK, MOT, ISB, CDE, GHJ, LNP, QRU, VWX, YZ`), not from `curriculumOrder`. `unlockedLetters` is the union of blocks `0..currentBlockIndex`.
- `AppRemoteConfig` holds `morseUnitMs`, `morseMinPerceptibleMs`, `enableCloudFallback`, `maxDistilledWords`, `alignmentTickIntervalMs`, `learningBlockPassRate`, `cloudFallbackModel`, `deepVerifyModel`, `aiInferenceMode`. `AppRemoteConfig.fromRemote(Map<String, Object?>)` applies the allow-lists.

`TelemetryFrame` JSON:

```json
{"type":"frame","fingerX":0.52,"fingerY":0.61,
 "roi":{"left":0.40,"top":0.48,"right":0.66,"bottom":0.56},
 "ocr":"TAKE 2 PILLS","alignment":"locked","symbol":"dot","char":"T","ts":1735000000123}
```

### Firestore Layout

```text
users/{uid}                                   UserProfile
users/{uid}/settings/tactile_prefs            TactilePreferences
users/{uid}/learning/morse_profile            MorseLearningProfile
users/{uid}/scan_sessions/{id}                ScanSessionRecord
users/{uid}/drill_attempts/{id}               DrillAttempt
users/{uid}/practice_decks/{id}               PracticeDeck  (ids: quickstart, mio_sentence, adaptive_current, imported ids)
users/{uid}/weekly_summaries/{weekId}         WeeklySummary
shared_decks/{shareCode}                      PracticeDeck + creatorUid
```

Seeding (`seedIfNeeded`): if `learning/morse_profile` does not exist (checked from cache first), one batch writes `tactile_prefs` defaults, `morse_profile` with `unlockedLetters: [A, F, K]`, and the two starter decks. If the batch throws, nothing is written and the check runs again on the next start. `shared_decks/{code}` documents carry `creatorUid`, which the rules compare to `request.auth.uid`.

Share codes are 6 characters from an unambiguous alphabet (`ABCDEFGHJKMNPQRSTUVWXYZ23456789`), generated client-side. A publish uses `set` with a precondition check in the rules that the document does not already exist (`!exists`), so a code collision fails and the client retries with a new code.

### Security Rules Outline

```text
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {

    function signedIn() { return request.auth != null; }

    match /users/{uid}/{document=**} {
      allow read, write: if signedIn() && request.auth.uid == uid;
    }

    // okAt(p, i) is true when p has no entry i, or entry i matches the prompt pattern.
    function okAt(p, i) {
      return p.size() <= i || p[i].matches('^[A-Z0-9]+( [A-Z0-9]+){0,2}$');
    }
    // validPromptStrings(p) is okAt(p, 0) && ... && okAt(p, 19), unrolled in firestore.rules.

    match /shared_decks/{code} {
      allow read: if signedIn();
      allow create: if signedIn()
        && request.resource.data.creatorUid == request.auth.uid
        && request.resource.data.prompts is list
        && request.resource.data.prompts.size() >= 1
        && request.resource.data.prompts.size() <= 20
        && validPromptStrings(request.resource.data.prompts);
      allow update, delete: if signedIn() && resource.data.creatorUid == request.auth.uid;
    }
  }
}
```

Rules cannot loop over a list. Firestore Rules offer `list.hasAll`, `size()`, `matches` on strings and recursion-free helper functions, but no `map`, `every` or `where`. The design therefore validates prompts in rules by size (1 to 20), by `creatorUid`, and by a bounded unrolled check of each index up to 20 (`p.size() <= i || p[i].matches('^[A-Z0-9]{1,}( [A-Z0-9]+){0,2}$')`, repeated for `i = 0..19` through a helper `okAt(p, i)`). The client `DeckValidator` stays the primary check and gives the user the first invalid prompt (requirement 9.9).

Update rule note: on `update`, the same prompt validation applies to `request.resource.data` so the creator cannot bypass limits afterward. The `creatorUid` field cannot change on update (`request.resource.data.creatorUid == resource.data.creatorUid`).

Import by code reads `shared_decks/{code}` and writes under `users/{uid}/practice_decks/`, which the user-owns-subtree rule allows.

### Remote Config Handling

```mermaid
flowchart TD
    A["initialize()"] --> B["setDefaults(all compiled defaults)"]
    B --> C["expose AppRemoteConfig.defaults (under 100 ms, no network)"]
    C --> D["unawaited: fetchAndActivate().timeout(10 s)"]
    D -->|success| E["AppRemoteConfig.fromRemote(values)"]
    D -->|error or timeout| F["keep defaults / last activated"]
    E --> G["allow-list and range checks per key"]
    G --> H["publish to remoteConfigProvider"]
```

Per-key rules in `AppRemoteConfig.fromRemote`:

| Key | Type | Default | Accept only |
|---|---|---|---|
| `morse_unit_ms` | int | 80 | any int; effective value clamped to `>= morse_min_perceptible_ms` and `<= 250` when used |
| `morse_min_perceptible_ms` | int | 60 | int in 1..250, else 60 |
| `enable_cloud_fallback` | bool | true | bool |
| `max_distilled_words` | int | 2 | 1..3, else 2 |
| `alignment_tick_interval_ms` | int | 400 | 50..5000, else 400 |
| `learning_block_pass_rate` | double | 1.0 | 0.0..1.0, else 1.0 |
| `cloud_fallback_model` | string | `gemini-3.8-flash` | `gemini-3.8-flash`, `gemini-3.5-flash-lite` |
| `deep_verify_model` | string | `gemini-4-hydrogen` | `gemini-4-hydrogen`, `gemini-3.8-flash` |
| `ai_inference_mode` | string | `PREFER_ON_DEVICE` | `PREFER_ON_DEVICE`, `ONLY_ON_DEVICE`, `PREFER_IN_CLOUD` |

Allow-listing is exact, case-sensitive string match. The model cache in `HybridModelGateway` drops the entries for a purpose when its configured name changes (`cloud_fallback_model` for Smart Glance, `deep_verify_model` for Deep Verify). Because every Gemini 2.x name is outside the lists, requirement 5.7 holds without a separate deny-list. The ranges for `morse_min_perceptible_ms`, `alignment_tick_interval_ms` and `learning_block_pass_rate` are design choices because the requirements give defaults but no bounds.

Precedence for effective values: `TactilePreferences` value if it exists, otherwise Remote Config, then clamp to `max(value, morse_min_perceptible_ms)`. When `TactilePreferences` are seeded for the first time, `morseUnitMs` is set to the effective Remote Config `morse_unit_ms` (clamped to 60..250 and to the minimum). A guest with no uid and no stored prefs uses the Remote Config value directly, and a saved user value always wins (requirements 5.12, 5.13). `enable_cloud_fallback == false` forces `ONLY_ON_DEVICE`. In debug builds, the in-memory Inference_Mode override (if set) replaces that result for the next request, so a demo can force any of the four modes, including `ONLY_IN_CLOUD`, which Remote Config does not accept. The Flutter side passes the resolved values to Kotlin as arguments of each `runSmartGlance` call (`useCloudFallback`, `maxWords`, `cloudModel`, `inferenceMode`), so there is no separate configuration message.

**Published template (requirements 5.14 to 5.16).** `remoteconfig.template.json` sits at the workspace root, next to `firestore.rules`, and `firebase.json` gets a `"remoteconfig": { "template": "remoteconfig.template.json" }` entry, so `firebase deploy --only remoteconfig` publishes it. The file uses the Remote Config REST template shape (`parameters` with `defaultValue.value` strings and `valueType`), and holds all 9 keys at their compiled defaults except one:

| Key | Template value |
|---|---|
| `morse_unit_ms` | `80` |
| `morse_min_perceptible_ms` | `60` |
| `enable_cloud_fallback` | `true` |
| `max_distilled_words` | `2` |
| `alignment_tick_interval_ms` | `400` |
| `learning_block_pass_rate` | `1.0` |
| `cloud_fallback_model` | `gemini-3.5-flash-lite` (on the allow-list; the compiled default stays `gemini-3.8-flash`) |
| `deep_verify_model` | `gemini-4-hydrogen` |
| `ai_inference_mode` | `PREFER_ON_DEVICE` |

Rationale: on the test phone `gemini-3.8-flash` took 2.5 to over 10 s per Smart Glance, while `gemini-3.5-flash-lite` answered in 1.7 s from a desktop. Because the template is the only place that differs from the compiled defaults, a fetch failure or an offline start still runs `gemini-3.8-flash`, and the value can be reverted without an app update. A unit test (`remote_config_template_test.dart`) reads the file, checks that it has exactly the 9 keys, that every value except `cloud_fallback_model` equals `AppRemoteConfig.defaults`, and that `cloud_fallback_model` passes the allow-list in `AppRemoteConfig.fromRemote`.

### On-Device Model State

```mermaid
stateDiagram-v2
    [*] --> Checking: app foreground
    Checking --> Available: AVAILABLE (warmUp)
    Checking --> Downloadable: DOWNLOADABLE (download starts)
    Checking --> Unavailable: UNAVAILABLE
    Checking --> Downloading: DOWNLOADING
    Downloadable --> Downloading: DownloadStarted / InProgress
    Downloading --> Available: DownloadCompleted (warmUp)
    Downloading --> Failed: DownloadFailed
    Failed --> Downloadable: next foreground check
    Available --> QuotaBlocked: PER_APP_BATTERY_USE_QUOTA_EXCEEDED
    QuotaBlocked --> [*]: cleared at next app start
```

This state machine reports status, starts downloads and triggers `warmUp()`. It does not choose a route. Requests go to the SDK in every state, and the SDK decides (see Hybrid Routing). The only app-side effects of the state are the pre-flight skip when offline and not `Available`, and the quota flag. `QuotaBlocked` is a process-lifetime flag, so it clears when the app restarts. While it is set, `RoutePolicy.clampMode` changes the mode so no on-device run starts. The same clamp applies when `ForegroundProbe` reports the activity is not resumed.

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system-essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

Reflection results from the prework:

- Datamodel field-range criteria (3.9 to 3.16) are folded into Property 2 (tolerant parse) and Property 3 (TactilePreferences clamping). Property 3 is kept separate because it covers the numeric ranges with arbitrary numbers, including NaN.
- Morse encode and decode (7.8, 7.9) are one round-trip property (Property 6). Timing formulas (7.10, 7.11) are Property 7. Parity (7.12) is Property 8 and is not implied by Property 7 because it compares two implementations.
- Block unlock (8.2, 8.4) and Play Suffix Only (8.14) are separate small properties because they touch different functions.
- Adaptive deck "only unlocked letters and 2..maxWordLength" (9.4, 9.6) is one property. The deck-size and no-throw conditions (9.4, 9.5) are merged into it.
- Remote Config allow-list (5.6, 5.7, 5.11) is one property. Effective resolution (5.8, 5.9, 5.10) is another.
- Hybrid routing adds five properties: route event parsing (Property 27), inspector buffer (Property 28), pre-flight skip (Property 29), debug override resolution (Property 30), and the revised escalation decision (Property 20). Deep Verify extends existing properties instead of adding new ones: Property 20 (never resend Deep Verify results), Property 29 (pre-flight covers `PREFER_IN_CLOUD`), Property 27 (route event enums), Property 17 (allow-list covers `deep_verify_model`) and Property 24 (`deepVerify` argument validation). The route event round trip and the strict rejection of invalid enums are one property because both describe `tryParse`. Property 29 and Property 20 stay separate because they cover different functions and different inputs. Routes the SDK chooses (rows marked "SDK" in the decision table) are not properties of our code, so they are covered by the fake gateway example tests and the device smoke test.

### Property 1: Datamodel JSON round trip

*For any* valid instance of any Datamodel (UserProfile, TactilePreferences, TactileReadResult, ScanSessionRecord, TelemetryFrame, MorseLearningProfile, LetterMastery, DrillAttempt, PracticeDeck, AppRemoteConfig), `fromJson(toJson(instance))` equals the original instance.

**Validates: Requirements 3.3, 3.5, 3.17**

### Property 2: Tolerant parse never throws and restores invariants

*For any* JSON map, including maps with missing keys, null values, values of the wrong type, legacy keys and out-of-range numbers, `Datamodel.fromJson` returns an instance without throwing, and that instance satisfies the field invariants (string length limits, `0 <= correct <= attempts`, `0.0 <= confidence <= 1.0`, `distilledText` has 1 to 3 upper-case words or is the default, confusion counts are at least 1, prompt lists have 1 to 50 entries when non-default). Each field that was invalid holds its default value.

**Validates: Requirements 3.4, 3.8, 3.11, 3.12, 3.13, 3.14, 3.15, 3.16**

### Property 3: TactilePreferences numeric clamping

*For any* numeric input (including negative values, values above range, NaN and infinity) placed in a numeric field of a TactilePreferences JSON, the parsed value lies in that field's range (morseUnitMs 60..250, interLetterGapMultiplier 3.0..6.0, wordGapMultiplier 7.0..10.0, dotAmplitude 100..255, dashAmplitude 120..255). *For any* in-range input, the parsed value equals the input. Non-finite input yields the field default.

**Validates: Requirements 3.9, 3.10, 8.19**

### Property 4: Document paths match their templates

*For any* non-empty uid, id and share code, each `DocumentPaths` function returns exactly the template string in requirement 3.7, and `scanSession(uid, id)` starts with `scanSessions(uid)` followed by `/` and the id.

**Validates: Requirements 3.7**

### Property 5: Telemetry frame validation discards invalid events

*For any* raw event, `TelemetryFrame.tryParse` returns a frame if and only if the event is a map with `type == "frame"`, finger X and Y in `[0, 1]` and a symbol in `{dot, dash, gap, idle}`. Otherwise it returns `null` and does not throw. After any sequence of mixed valid and invalid events, the stream of parsed frames equals the sub-sequence of valid events, in order.

**Validates: Requirements 1.13, 1.14**

### Property 6: Morse encode/decode round trip with unsupported characters

*For any* string of supported characters (A-Z, 0-9, `. , ? / -`, space as word separator), `decode(toMorseString(text))` equals the text uppercased with runs of spaces collapsed. *For any* string containing unsupported characters, the encoded output equals the encoding of the same string with each unsupported character replaced by a space, so all supported characters are still encoded.

**Validates: Requirements 7.8, 7.9**

### Property 7: Waveform timing formulas

*For any* supported text of 1 to 200 characters and any valid `MorseTiming`, the generated segments satisfy: every dot is `on(T, dotAmplitude)`; every dash is `on(3T, dashAmplitude)`; every gap between symbols within a letter is `off(round(intra * T))`; every gap between letters is `off(round(interLetter * T))`; every word boundary is `off(round(wordGap * T))`, preceded by `on(30, 70)` when the thud is enabled and by nothing when it is disabled. The sequence has no leading or trailing off segment, and `toWaveform` has equal-length timings and amplitudes with `timings[0] == 0`.

**Validates: Requirements 7.10, 7.11**

### Property 8: Dart and Kotlin waveform parity

*For any* supported text of 1 to 200 characters and any valid timing parameters, the Dart `MorseCodec.toWaveform` and the Kotlin `MorseWaveform.build` produce identical timings and amplitudes.

**Validates: Requirements 7.12**

### Property 9: Haptic signature builders

*For any* index in 1..4, `activityStart(index)` returns `index` pulses of 100 ms at amplitude 200 separated by 100 ms gaps. *For any* index outside 1..4, it throws an argument error. *For any* `TactileCategory`, `categoryPrefix` returns the pattern in requirement 2.16 (the price pattern has its second amplitude greater than its first). `tryDeepVerifyHint()` returns two pulses of 300 ms at amplitude 200 with one 150 ms gap, and differs from every `activityStart` pattern and from `resetSwipeBuzz()`. Calling any builder twice with the same input returns equal output.

**Validates: Requirements 2.4, 2.15, 2.16, 2.17, 2.29**

### Property 10: Normalized Levenshtein bounds

*For any* pair of strings `expected` (non-empty) and `responded`, `normalizedLevenshtein(expected, responded)` is in `[0, 1]`, equals 0 if and only if the two strings are equal, and equals `min(1, levenshtein(expected, responded) / expected.length)`. `levenshtein(a, b) == levenshtein(b, a)` and `levenshtein(a, b) <= max(a.length, b.length)`.

**Validates: Requirements 8.15**

### Property 11: Confusion matrix increments

*For any* existing confusion matrix and any pair of strings, `updateConfusion` returns a matrix whose total count is greater by exactly the number of positions `i < min(len)` where `expected[i] != responded[i]`. Each such position increments `matrix[expected[i]][responded[i]]` by one, and every other cell is unchanged. Equal strings leave the matrix unchanged. The input matrix is not mutated.

**Validates: Requirements 8.15, 3.14**

### Property 12: Block unlock rule

*For any* accuracy in `[0, 1]` and pass rate in `[0, 1]`, `blockPassed(accuracy, passRate)` is true if and only if `accuracy >= passRate`. *For any* learning profile at block index `i < 8` where the block test passes, the next profile has `currentBlockIndex == i + 1` and `unlockedLetters` equal to the union of blocks `0..i+1`; where it fails, the profile's unlocked letters and block index are unchanged.

**Validates: Requirements 8.2, 8.4, 8.6**

### Property 13: Play Suffix Only

*For any* expected string and entered string that is a prefix of it, `suffixToReplay(expected, entered)` has length `expected.length - entered.length`, and `entered + suffix == expected`.

**Validates: Requirements 8.14**

### Property 14: Adaptive deck prompts use only unlocked letters

*For any* profile with at least 2 unlocked letters, any confusion matrix (including empty and with locked letters), any letter statistics, any `deckSize` in 1..20 and any `maxWordLength` in 2..3, the generator does not throw and returns a deck with exactly `deckSize` prompts. Each prompt contains only unlocked letters and has length between 2 and `maxWordLength`. The returned focus lists have at most 3 letters and at most 3 pairs, and every focus letter and pair letter is unlocked. The deck has `sourceType == aiAdaptive`.

**Validates: Requirements 9.3, 9.4, 9.5, 9.6, 9.7**

### Property 15: Deck validation reports the first invalid prompt

*For any* list of prompts, `DeckValidator.validate` returns no error if and only if the list has 1 to 20 prompts and every prompt has 1 to 3 words made only of `A-Z` and `0-9`. Otherwise, it returns an error naming the lowest index of a violating prompt (or a count error when the list size is out of range), and nothing is written.

**Validates: Requirements 9.8, 9.9**

### Property 16: Weekly summary determinism and bounds

*For any* set of drill attempts and any `now`, `WeeklySummaryCalculator.compute` returns accuracies in `[0, 100]`, a non-negative average latency, and only counts attempts from the past 7 days. Computing it twice, or on any permutation of the input list, returns equal summaries.

**Validates: Requirements 9.13, 9.14**

### Property 17: Remote Config allow-list fallback

*For any* map of fetched values (arbitrary strings, ints, doubles, bools, nulls and absent keys), `AppRemoteConfig.fromRemote` returns `cloudFallbackModel` in `{gemini-3.8-flash, gemini-3.5-flash-lite}`, `deepVerifyModel` in `{gemini-4-hydrogen, gemini-3.8-flash}`, `aiInferenceMode` in `{PREFER_ON_DEVICE, ONLY_ON_DEVICE, PREFER_IN_CLOUD}` and `maxDistilledWords` in 1..3. Any value outside the allow-list or range (including every `gemini-2.*` name for `cloud_fallback_model` and `deep_verify_model`) yields the compiled default for that key. Any value inside the allow-list is kept.

**Validates: Requirements 5.4, 5.6, 5.7, 5.11**

### Property 18: Effective configuration resolution

*For any* `AppRemoteConfig` and optional `TactilePreferences`, `effectiveMorseUnitMs` equals the preferences value when preferences exist and the Remote Config value otherwise, and is never below `morse_min_perceptible_ms`. `effectiveInferenceMode` is `ONLY_ON_DEVICE` whenever `enable_cloud_fallback` is false, and equals `ai_inference_mode` otherwise.

**Validates: Requirements 5.8, 5.9, 5.10**

### Property 19: Extraction response normalization

*For any* string returned by a model (valid JSON, malformed JSON, extra fields, out-of-range confidence, unknown category, empty text, text with lowercase letters or more than `maxWords` words), `ResponseParser.parse` returns either `null` or a result with `distilledText` upper-case, 1 to `maxWords` words with `maxWords <= 3`, `category` in `{label, price, dosage, room, hazard, general}` and `confidence` in `[0.0, 1.0]`. It never throws.

**Validates: Requirements 6.15, 6.16**

### Property 20: Cloud escalation decision

*For any* actual route, confidence in `[0, 1]`, handwriting flag, cloud-allowed flag, online flag and App Check token flag, `EscalationPolicy.decide` returns a resend reason if and only if the actual route is `OnDevice`, cloud is allowed, the device is online, a token is available, the request is not a Deep Verify request, and either confidence is below 0.65 or handwriting was detected. The reason is `Handwriting` when handwriting was detected and `LowConfidence` otherwise. For any actual route other than `OnDevice`, and for any Deep Verify request (including one the SDK ran on-device), it returns no reason, so a Deep Verify result is never resent.

**Validates: Requirements 6.20, 6.21, 6.22, 4.12**

### Property 21: Deterministic fallback

*For any* list of OCR tokens, `DeterministicFallback.from` returns, without throwing, a result with `category == general`, `inferenceSource == DeterministicFallback`, empty `modelId`, and `distilledText` made only of upper-case letters and digits. When at least one token contains an alphanumeric character, the text derives from the highest-confidence such token (first in list order on ties). When none does, the text is empty.

**Validates: Requirements 6.30**

### Property 22: BUSY backoff schedule

*For any* retry limit in 0..3 and start delay, `BackoffSchedule.delaysMs` returns exactly `retryLimit` delays, each double the previous, starting at 200 ms for the default start. For the default parameters, the delays are `[200, 400, 800]`, and a retry loop whose total waiting would exceed the 1500 ms on-device budget stops and falls back.

**Validates: Requirements 6.28**

### Property 23: Volume key unit stepping

*For any* current `morseUnitMs` in 60..250 and any step of +10 or -10, `MorseUnit.step` returns a value in 60..250. It returns `current + step` when that value is in range and `current` otherwise.

**Validates: Requirements 1.5, 1.6**

### Property 24: Command argument validation

*For any* argument map for `pulseMorse`, `pulseRawWaveform`, `setReadingMode`, `runSmartGlance` or `setVolumeKeysActive`, `ArgValidator` returns `Invalid` if a parameter is missing, has the wrong type, has a mode other than `spell`/`glance`, has `timings` and `amplitudes` of unequal length, has a `deepVerify` or `setVolumeKeysActive` `active` value that is present, non-null and not a bool, or has an `inferenceMode` or `inferenceModeOverride` that is present, non-null and not one of the four Inference_Mode names. It returns `Ok` otherwise (an absent `deepVerify` means false). A rejected call causes no vibration and no mode change.

**Validates: Requirements 1.12**

### Property 25: Alignment haptics gating

*For any* sequence of observations (finger position, nearest text box, timestamps), the `AlignmentStateMachine` emits no `Tick` or `Snap` when `alignmentHapticsEnabled` is false or when no text is within 40 px of the fingertip. When text is above or below and the finger is not locked, consecutive `Tick` events are at least `alignment_tick_interval_ms` apart. After a `TrackingLost` (finger missing for more than 500 ms), no `Tick` is emitted until tracking resumes.

**Validates: Requirements 7.3, 7.4, 7.6, 7.7**

### Property 26: Touch recording quantization

*For any* list of press intervals, `TouchRecorder.quantize` returns pulses whose on and off durations are multiples of 10 ms, whose total duration is at most 60000 ms, and whose order matches the input order.

**Validates: Requirements 8.18**

### Property 27: Route event round trip and strict parsing

*For any* valid `RouteEvent` (any requested mode, on-device status, actual route (including `deepVerifyCloud`), escalation reason (including `deepVerify`) and App Check provider, any `cloudModel` string up to 100 characters, any `latencyMs >= 0`), `RouteEvent.tryParse(event.toJson())` equals the event. *For any* raw value that is not a map with `type == "route"`, has a missing key, has a wrong-typed field, has a negative `latencyMs`, or has a string outside the allowed values for `requestedMode`, `onDeviceStatus`, `actualRoute`, `escalationReason` or `appCheckProvider`, `tryParse` returns `null` and does not throw.

**Validates: Requirements 6.9**

### Property 28: Routing inspector buffer is bounded and ordered

*For any* sequence of route events of any length, after adding them in order to `RouteRingBuffer`, the buffer holds exactly the last `min(n, 20)` events, in arrival order (`oldestFirst`), and `last` is the most recently added event. Adding an event never changes the order of the events that remain, and the buffer never holds more than 20 events.

**Validates: Requirements 7.19**

### Property 29: Pre-flight skip when offline without an on-device model

*For any* Inference_Mode (including the `PREFER_IN_CLOUD` mode used by Deep Verify) and any on-device status other than `AVAILABLE`, `RoutePolicy.preflight(mode, status, online = false)` returns `Skip(Offline)`. The extractor, given such a request, returns the deterministic fallback with route `deterministicFallback` and reason `offline`, and makes zero calls to the model gateway. This holds for a Deep Verify request with `PREFER_IN_CLOUD` and reason `offline`. *For any* mode and status when `online` is true, `preflight` returns `Proceed`.

**Validates: Requirements 6.7, 6.25**

### Property 30: Debug override resolution is never persisted

*For any* `AppRemoteConfig` and any optional override from the four Inference_Mode names, `RemoteConfigResolver.resolveInferenceMode` returns the override when it is set, and `effectiveInferenceMode(rc)` otherwise. Calling it does not change the `AppRemoteConfig`, the `TactilePreferences`, or any value written to Firestore, and a fresh `inferenceModeOverrideProvider` always starts as `null`.

**Validates: Requirements 6.11**

### Property 31: Context crop stays inside the frame and ROI scaling is linear

*For any* upright frame size (width and height from 1 to 4000) and any fingertip position (inside or outside the frame, or absent), `CropGeometry.contextCrop` returns a rectangle that lies fully inside the frame, equals the full frame when the fingertip is absent, and otherwise has a width of `round(0.60 x frameW)` and a height of `round(0.35 x frameH)`, both clamped to the frame size. *For any* frame height, `CropGeometry.scaleRoi` returns offsets and width equal to 15, 40 and 160 multiplied by `frameH / 720`, each rounded and at least 1, and equals 15, 40 and 160 at a height of 720.

**Validates: Requirements 6.45, 6.46, 7.24**

### Property 32: Low-confidence classification

*For any* distilled text and any confidence in 0.0 to 1.0, `LowConfidence.isLowConfidence` is true exactly when the confidence is below 0.3 or the trimmed, uppercased text is empty, `UNKNOWN`, `BLANK` or `NO TEXT`. *For any* Smart Glance result classified as low confidence, `AiReaderProvider` makes no `pulseMorse` call and exactly one `pulseRawWaveform` call with the hint pattern, and records exactly one session. *For any* Deep Verify result, `AiReaderProvider` never plays the hint.

**Validates: Requirements 6.49, 6.50, 6.51**

### Property 33: Failure reason mapping

*For any* inference mode, on-device status and clamp reason, `FailureReason.forCloudFailure` returns `none` when the status is not `AVAILABLE` or the mode is `ONLY_IN_CLOUD` (except that a `quotaExceeded` clamp reason is kept), and never returns `onDeviceError` for those inputs.

**Validates: Requirements 6.55**

### Property 34: Thinking policy mapping

*For any* model name and purpose, `ThinkingPolicy.forRequest` returns thinking budget 1024 and maxOutputTokens 1280 when the purpose is Deep Verify. When the purpose is Smart Glance, it returns thinking level MINIMAL if and only if the model name contains `flash-lite` (thinking budget 0 otherwise) and maxOutputTokens 256. If the SDK has no thinking-level setter, the `flash-lite` case maps to no thinking config.

**Validates: Requirements 6.56, 6.57, 6.58**

## Error Handling

| Area | Failure | Behavior |
|---|---|---|
| Channel bind (R1.2) | `bindChannels()` throws | `appStartupProvider` stays in `StartupState.bridgeUnavailable`. The initialization screen shows an on-screen message and Flutter plays an error pattern with `HapticFeedback` (the native bridge is not available for vibration). The camera route is not pushed. |
| Camera | Permission denied, camera busy | Kotlin completes `startCameraPipeline` with `false` within 5 s (a watchdog timer) and unbinds all use cases. |
| Invalid command args | Missing or mistyped argument | `PlatformException(code: 'invalid_arguments')`. No state change. |
| Telemetry | Malformed event | Dropped in `tryParse`. One debug log line, with a rate limit so a bad stream cannot flood logs. |
| Lifecycle | `onPause`/`onDestroy` | `vibrator.cancel()` and unbind within 200 ms. In-flight inference coroutines are cancelled. |
| No vibrator | `hasVibrator()` is false | `TactileReaderHaptics` becomes a no-op. The UI shows a visible state change within 100 ms (R2.20). |
| Firestore batch | `commitDrillAttempt` fails | Neither document is written (batch atomicity). The error returns to the provider, which keeps the in-memory profile on the old value and shows a non-blocking message. |
| Seeding | Batch fails | Nothing is written. The `seedIfNeeded` check runs again at next start. |
| Deck import | Code not found | `DeckNotFoundException`. No document is created. |
| Deck validation | Invalid prompt | UI names the first invalid prompt. No write. |
| Auth offline | First launch with no network | `AuthState.guest`. Connectivity listener retries within 10 s of reconnection. |
| Auth online failure | `signInAnonymously` throws | Up to 3 retries at least 5 s apart. No blocking dialog. |
| Account linking | `linkWithCredential` throws | The anonymous session and data stay as they are. A message says linking failed. |
| App Check | Token not obtainable | Cloud inference is treated as unavailable (`tokenOk` false, so no escalation resend). The extractor uses the SDK result if on-device ran, otherwise the deterministic fallback. |
| Remote Config | Fetch error or over 10 s | Keep defaults or last activated values. No throw to the caller. |
| Model download | `DownloadFailed` | State `Failed` is shown on the live reader. Requests still go to the SDK, which routes to the cloud when allowed. The pre-flight skip and deterministic fallback apply when offline. The next foreground start checks again. |
| AICore `BUSY` | Transient | Exponential backoff 200/400/800 ms, within a 1500 ms budget. Then fall back. |
| AICore quota | `PER_APP_BATTERY_USE_QUOTA_EXCEEDED` | Process-wide flag. Until app restart, `RoutePolicy.clampMode` sends requests as `ONLY_IN_CLOUD` with reason `quotaExceeded`, or the deterministic fallback when offline. |
| On-device timeout | Over 1500 ms with `ONLY_ON_DEVICE`, or on-device unsupported | Deterministic fallback within 10 ms. With a cloud-capable mode the SDK has already routed, and the 10000 ms request limit applies. |
| `ONLY_ON_DEVICE` without a model | SDK throws | The extractor catches it, returns the deterministic fallback, and the route event reports `onDeviceError`. Nothing reaches Flutter as an exception. |
| Offline, model not available | Pre-flight | `RoutePolicy.preflight` skips the SDK call and returns the deterministic fallback with reason `offline`. No network call. |
| Route event | Malformed event | Dropped in `RouteEvent.tryParse`, logged once at debug level. The inspector keeps its last good state. |
| AI backend | `aiBackend` value other than `googleAI` or `vertexAI` (including empty) | Build and runtime use `googleAI`. One debug-level `PulseNavHybrid` Logcat line names the rejected value. No error reaches Flutter. |
| Smart Glance crop | `FingerOcrAnalyzer` has no upright frame yet, or request-time OCR throws or finds no text | The request still goes out with the best available Bitmap (the full upright frame when it exists) and an empty OCR text, and `DeterministicFallback` has no tokens, so the result is `UNKNOWN` with confidence 0, which the low-confidence hint handles (requirement 6.49). No exception reaches Flutter. |
| Low-confidence result | Smart Glance result with confidence below 0.3 or text `UNKNOWN`, `BLANK`, `NO TEXT` or empty | `AiReaderProvider` skips the Morse pulses and plays the Try_Deep_Verify_Hint, the card shows "Could not read. Try Deep Verify", the live region announces it, and the session is still recorded (requirements 6.49, 6.50, 2.30). |
| Debug override | Invalid mode string or release build | `ArgValidator` rejects an unknown string with `invalid_arguments`. A release build ignores the argument. |
| Cloud timeout | Over 10000 ms | Return the on-device result, or the deterministic fallback when none exists. When no on-device run happened (status not `AVAILABLE`, or mode `ONLY_IN_CLOUD`), the reason is `none`, not `onDeviceError` (requirement 6.55). |
| Deep Verify cloud failure | Request fails or takes over 15000 ms | Return the deterministic fallback. No escalation resend. |
| Deep Verify offline | Offline and on-device status not `AVAILABLE` | `RoutePolicy.preflight` skips the SDK call and returns the deterministic fallback with reason `offline`. When the status is `AVAILABLE`, the SDK runs the request on-device with the OCR text truncated, and the result is recorded as `onDevice` with reason `deepVerify`. |
| Background | Process lifecycle below STARTED (`ProcessLifecycleOwner`) | No on-device request is started. A visible app is never treated as background (requirement 6.52). |
| Adaptive deck | Fewer than 2 unlocked letters | `AdaptiveDeckException`. The UI shows a message and keeps the previous deck. This state is not reachable through the normal curriculum. |
| Response parse | Bad JSON, schema violation | `ResponseParser` returns `null`. The extractor treats the result as a failure and moves to the next path. |

The Dart exception types live in `core/app_exceptions.dart`: `NativeBridgeUnavailableException`, `InvalidArgumentsException`, `DeckNotFoundException`, `DeckValidationException`, `AdaptiveDeckException`, `LinkFailedException`.

Security notes: no App Check token or debug secret is committed. `.gitignore` excludes `google-services.json` debug tokens and any `*.token` files, and a CI check runs a secret scan (`gitleaks` or a grep for the debug token pattern) over tracked files. The Firebase API key in `google-services.json` is a public identifier and is not treated as a secret, but access is limited by App Check and Security Rules.

## Testing Strategy

Property-based testing applies to the pure logic: codecs, parsers, metrics, generators, validators, calculators, resolvers, backoff and state machines. It does not apply to CameraX, MediaPipe, ML Kit, AICore, Firestore, Auth, App Check, Remote Config transport, widget rendering and Gradle configuration. Those use example, widget, integration and smoke tests.

### Libraries

- **Dart:** [`kiri_check`](https://pub.dev/packages/kiri_check) 1.4.0 (SDK ^3.4.0) is the Dart property-based testing library. It is built on `package:test`, works with `flutter_test` and `dart test` (used for `core/` and `datamodels/`), and provides generators and shrinking. Custom generators are in `test/support/generators.dart`. The choice is recorded in `pubspec.yaml` dev dependencies.
- **Kotlin:** [Kotest property testing](https://kotest.io/docs/proptest/property-based-testing.html) (`io.kotest:kotest-property`, `kotest-runner-junit5`) for JVM unit tests under `src/test`. These tests cover the pure Kotlin objects, so they need no Android runtime.
- **Property-based testing is never implemented from scratch.**

### Property Test Rules

- Every property test runs at least 100 iterations (Dart: `property(...)` with `forAll(...)` and `maxExamples: 100`; Kotlin: `checkAll(iterations = 100)`). Properties 8 and 14 use 200.
- Each property is implemented by a single property-based test.
- Each test carries a tag comment: `// Feature: pulsenav-tactile-reader, Property N: <title>`.
- Failing seeds are printed and added as regression examples.

### Dart / Kotlin Parity (Property 8)

Two Dart tests and one Kotlin test share a vector file:

1. A Dart test generates cases (text, timing) with kiri_check, computes the Dart waveform, and writes `{input, timings, amplitudes}` to `test/golden/morse_parity.json` only when run with `--update-goldens`.
2. The committed file is checked in. A Dart test asserts the current codec still reproduces every entry. A Kotlin Kotest test reads the same file (copied to `src/test/resources` by a Gradle task) and asserts `MorseWaveform.build` matches every entry.
3. Kotlin also runs a Kotest property test that checks Property 7 on its own output, so a Kotlin-only regression is caught without regenerating the file.

The golden file holds at least 500 generated cases plus hand-written edge cases (empty after normalization, one character, 200 characters, all punctuation, boundaries of every timing range, thud on and off).

### Unit and Example Tests

- Design tokens: palette values (R2.8 to 2.11), contrast ratio of `#FFD600` on `#000000` is at least 14.8:1, spacing tokens, tabular figures on timing text.
- Widget tests: `AdaptiveShell` at 599dp and 600dp, 56x56dp hit targets and semantics labels, `ThreeZoneMorseKeypad` gestures (single tap, double tap within 300 ms, swipe right-to-left), Calibration test button, status pills, tracking-unavailable indicator, no audio plugins in `pubspec.lock`.
- `AiReaderProvider` with a fake `NativeBridgeService`: call order is prefix, then Morse, then `recordScanSession` (R6.33), and a tap during playback calls `stopHaptics`.
- `LearningSessionProvider`: Introduce, Practice, Block Test flow, error buzz plus one replay on a wrong answer, restart on failed Block Test, cumulative repetition after every second block.
- `FirebaseAuthService` with mocks: anonymous sign-in at start, 3 retries, guest state, linking failure keeps uid.
- `RemoteConfigService` with a fake client: defaults exposed before fetch completes, timeout path, change stream.
- Kotlin `HybridTactileExtractor` with a `FakeHybridModelGateway` and a `FakeRouteReporter` (see Fakes below). Examples cover each row of the routing decision table: the extractor sends the same request in every status, sets `inferenceSource` from the fake's reported route, and never branches on status except through `RoutePolicy`. Other cases: `OnDeviceAdmin` status-to-action table (`AVAILABLE` warms up, `DOWNLOADABLE` downloads, others only report), `BUSY` retry loop, quota clamp, background clamp, `ONLY_ON_DEVICE` exception returns the deterministic fallback with `onDeviceError`, escalation resend uses `ONLY_IN_CLOUD`, a failed resend keeps the on-device result, Deep Verify cases (online records `deepVerifyCloud` / `deepVerify` with `deep_verify_model` and the full-frame Bitmap, offline with `AVAILABLE` records `onDevice` / `deepVerify` with truncated OCR text, offline without a model returns the fallback with `offline` and zero gateway calls, a failure or a 15000 ms timeout returns the fallback, and no resend happens after a Deep Verify result), and exactly one route event and one log line per request.
- Smart Glance input and fixes (JVM): `CropGeometryTest` (Property 31). `HybridTactileExtractorTest` adds: the extractor passes `RequestPurpose.DeepVerify` for Deep Verify and `SmartGlance` otherwise, a `FakeForegroundProbe` that reports foreground lets on-device modes through, and a cloud timeout with status `UNAVAILABLE` or mode `ONLY_IN_CLOUD` records reason `none` (Property 33). Dart: `LowConfidence` boundary examples (0.29, 0.3, `UNKNOWN`, `no text`, empty), `AiReaderProvider` with a fake bridge (Property 32) and a widget test of the card message and live region. Thinking retry (Property 34 for the policy): a `FakeHybridModelGateway` throws an invalid-argument error once, the extractor retries with no thinking config and succeeds, writes one `thinkingRetry model=<name> reason=invalidArgument` line, and makes no second retry when the retry also fails.
- `RouteLogFormatter` example: the line starts with `route requestedMode=`, ends with `appCheck=<provider> aiBackend=<backend>`, has all eight route fields, contains `aiBackend=` for both `googleAI` and `vertexAI` events, and contains no OCR or prompt text.
- `AiBackendSelectorTest` (Kotlin unit test): `resolve("googleAI")` is `GoogleAI`, `resolve("vertexAI")` is `VertexAI`, and an unknown value (for example "VERTEXAI" or "other") and the empty string both give `GoogleAI`. `wireName` returns the matching string. The route event JSON from the extractor includes `aiBackend`, and `RouteEvent.tryParse` accepts an event without `aiBackend` (default `googleAI`), so Property 27 is unchanged.
- Flutter widget tests for `HybridRoutingInspector`: shows icon plus text for each route, has `Semantics` labels, updates within 200 ms of a fake route event (`tester.pump(Duration(milliseconds: 200))`), shows at most 20 history rows, and is an expandable panel in the mobile layout. A Calibration_Screen test checks the override selector appears only when `kDebugMode` is true, and that `AIReaderProvider` passes the override to a fake `NativeBridgeService`.
- Flutter widget tests for the Deep Verify controls: the button is at least 72dp high with a `Semantics` label, an 800 ms two-finger long press and a button tap both call `runSmartGlance(deepVerify: true)` on a fake `NativeBridgeService`, and the pill and inspector show `DEEP VERIFY`.
- Kotlin `PulseNavBridge` with fake channel results: `invalid_arguments` paths, `startCameraPipeline` false within 5 s.

### Fakes for Hybrid Routing

- `FakeHybridModelGateway` implements `HybridModelGateway`. A test scripts it per `(mode, call number)` with a JSON string and a `Route`, or with an exception (`BUSY`, quota, `ONLY_ON_DEVICE` without a model, timeout). It counts calls, so Property 29 can assert zero calls. To act like the SDK, a helper `FakeHybridModelGateway.sdkLike(status, online)` returns `OnDevice` for `AVAILABLE` and `InCloud` otherwise for `PREFER_ON_DEVICE`, following the "SDK" rows of the decision table.
- `FakeRouteReporter` implements `RouteReporter` and stores every `RouteEvent` it receives.
- `FakeOnDeviceAdmin`, `FakeConnectivityProbe`, `FakeForegroundProbe` and `FakeAppCheckProbe` return fixed values.
- Dart: `FakeNativeBridgeService` exposes a `StreamController<RouteEvent>` so provider and widget tests can emit route events.

On-device execution is verified on a supported AICore phone when one is available, and otherwise by the fake gateway. The Redmi Note 14 cannot run the on-device model, so the on-device rows of the decision table are not covered by a real device in the default test run.

### Integration and Smoke Tests

- **Firestore Security Rules:** Firebase Emulator Suite with `@firebase/rules-unit-testing` under `firestore-rules-test/`. Cases: owner can read and write own subtree; other users cannot; unauthenticated access is denied; any signed-in user can read `shared_decks/{code}`; creation is accepted only with `creatorUid == auth.uid` and valid prompts (0, 1, 20 and 21 prompts, bad characters, 4 words); update and delete only by the creator; `creatorUid` cannot be changed.
- **FirestoreService against the emulator:** batch atomicity for `commitDrillAttempt` (inject a failure and check that neither document exists), seeding creates exactly four documents, `importCaregiverDeckByCode` copy and not-found.
- **Offline sync:** one emulator test goes offline, writes, goes online and checks that the pending writes arrive.
- **Instrumented Android tests (device or emulator):** lifecycle cancel and unbind within 200 ms, volume key interception, vibration waveform accepted by `Vibrator`, 15 to 30 FPS telemetry, camera permission denial.
- **Hybrid routing smoke test (instrumented, `HybridRoutingSmokeTest`):** documented to run on the Redmi Note 14 with network access and a registered App Check debug token. It builds the real gateway with `PREFER_ON_DEVICE`, sends one request with a bundled sample ROI image, and asserts the route event has `requestedMode == PREFER_ON_DEVICE`, `onDeviceStatus` in `{UNAVAILABLE, DOWNLOADING}`, `actualRoute == inCloud`, `cloudModel == gemini-3.8-flash`, `escalationReason == none` and `appCheckProvider == debug`. On a phone where `checkStatus()` reports `AVAILABLE`, the same test is skipped with `Assume` and a second variant asserts `actualRoute == onDevice`. The run command is `./gradlew :app:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=com.pulsenav.app.ai.HybridRoutingSmokeTest`, and the steps go in `README.md`. It is excluded from CI because it needs a physical device and a real token.
- **Build smoke tests:** `minSdk >= 26`; dependency versions `firebase-ai:18.2.0` and `firebase-ai-ondevice:16.0.0-beta08`; `firebase-appcheck-debug` appears only in the debug classpath and not in the release one (`./gradlew :app:dependencies`); `LICENSE` is Apache-2.0; `README.md` contains the hybrid routing, App Check debug token and expected-behavior sections; no `functions/` directory exists; secret scan finds no tokens; the source tree contains no `gemini-2` string and no Braille symbols.
- **Manual device checks (not automated):** subjective Morse legibility with real motors, on-device model download on a supported AICore device, and App Check debug-token registration.

### Test Layout

```text
pulsenav/test/
  core/            morse_codec_test.dart, learning_metrics_test.dart, adaptive_deck_generator_test.dart, route_ring_buffer_test.dart, inference_override_resolver_test.dart, low_confidence_test.dart, ...
  datamodels/      roundtrip_and_tolerant_parse_test.dart, route_event_test.dart
  services/        document_paths_test.dart, remote_config_parse_test.dart, remote_config_template_test.dart, telemetry_parse_test.dart
  ui/              haptic_signatures_test.dart, theme_tokens_test.dart, widget tests (including the low-confidence card)
  golden/          morse_parity.json
  support/         generators.dart
pulsenav/android/app/src/androidTest/kotlin/com/pulsenav/app/ai/HybridRoutingSmokeTest.kt
pulsenav/android/app/src/test/kotlin/com/pulsenav/app/
  haptics/MorseWaveformPropertyTest.kt, MorseParityTest.kt
  ai/ResponseParserPropertyTest.kt, EscalationPolicyPropertyTest.kt, RoutePolicyPropertyTest.kt, HybridTactileExtractorTest.kt, fakes/, DeterministicFallbackPropertyTest.kt, BackoffSchedulePropertyTest.kt
  bridge/ArgValidatorPropertyTest.kt, MorseUnitPropertyTest.kt
  vision/AlignmentStateMachinePropertyTest.kt, CropGeometryTest.kt
  ai/FailureReasonTest.kt, ThinkingPolicyTest.kt (purpose, model name, cache key with thinking variant)
firestore-rules-test/   rules.test.ts
```

### Open Gaps To Confirm

The revised requirements resolve these earlier gaps: the app no longer decides the route from `checkStatus()` (6.2, 6.3), route and escalation reasons are now defined (6.9), `ScanSessionRecord` now carries `inferenceMode`, `onDeviceStatus` and `escalationReason` (3.11), the README content is required (1.17), `setVolumeKeysActive` and the optional `runSmartGlance` arguments (`deepVerify`, `cloudModel`, `inferenceMode`, `inferenceModeOverride`) are now part of Requirement 1 (1.11, 1.12), and Deep Verify is specified (6.21 to 6.26, 5.4 to 5.6, 7.14, 7.18). Because the SDK's routing picks the route for each request, no extra channel commands are needed for AI. The gaps below remain.

1. Requirement 8.15 says "each substituted character" without defining it for strings of different lengths. This design counts only position-wise substitutions over the shorter length.
2. The ranges for `morse_min_perceptible_ms`, `alignment_tick_interval_ms` and `learning_block_pass_rate` are not given in the requirements. The values in the Remote Config table are proposals.
3. Firestore Rules cannot loop over lists, so prompt content checks in rules are unrolled for 20 entries. The client validator remains the primary check.
4. Requirement 6.9 does not say how the app reads the route from the SDK response. The design reads it in one class (`HybridModelGateway`) and assumes the pinned `firebase-ai:18.2.0` exposes it. If it does not, the gateway needs a different signal and the route event field `actualRoute` may be less exact. For Deep Verify the same signal tells `deepVerifyCloud` apart from an on-device run.
5. Requirement 6.11 lists `ONLY_IN_CLOUD` as an override value, but requirement 5.6 does not allow it as a Remote Config value. The design allows it only through the debug override.
6. Requirement 6.20 does not say what the route and reason are when the cloud resend fails. The design keeps the on-device result with reason `none`.
7. Requirements 6.29 and 6.31 (quota, background) stop on-device runs. Because the SDK picks the route, the design implements this by clamping the mode to `ONLY_IN_CLOUD` in `RoutePolicy.clampMode`, which is a small addition to the "pre-flight skip and escalation" policy.
8. Requirement 6.22 does not say whether the debug Inference_Mode override applies to Deep Verify. The design ignores it for Deep Verify, which always uses `PREFER_IN_CLOUD`.
9. Requirement 6.26 gives no `escalationReason` for a failed Deep Verify cloud request. The design returns the deterministic fallback with reason `none`. Requirement 5.8 forces `ONLY_ON_DEVICE` only for Smart Glance, so Deep Verify is not affected by `enable_cloud_fallback`.
10. Requirement 6.24 depends on the SDK running a `PREFER_IN_CLOUD` request on-device when offline. The design relies on this SDK behavior and records the route the SDK reports. The Redmi Note 14 cannot show this row, so it is covered by the fake gateway and by a supported phone.

If any of these should change, requirements can be updated and the design adjusted to match.
