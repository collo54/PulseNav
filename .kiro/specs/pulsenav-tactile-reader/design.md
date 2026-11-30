# Design Document: PulseNav Tactile Reader

## Overview

PulseNav Tactile Reader is an offline-first Point-to-Read app for Deafblind users. The user points a finger at printed text. The app finds the word under the fingertip with on-device OCR, optionally distills a label to one or two words with Firebase AI Logic, and plays the result as vibrotactile International Morse Code. Vibrotactile Morse is the only output. There is no Braille and no audio.

The system has two parts inside `pulsenav-workspace/`:

- A Flutter app in `pulsenav/` for UI, state, theming, Firestore, Auth, App Check and Remote Config.
- A Kotlin Android pipeline for CameraX, MediaPipe Hand Landmarker, ML Kit OCR, vibration and hybrid AI inference. Flutter reaches it only through typed Platform Channels: MethodChannel `com.pulsenav.app/commands` and EventChannel `com.pulsenav.app/telemetry`. ffigen is not used.

There is no custom backend and no Cloud Functions. Adaptive decks, weekly summaries and starter seeding run in Dart on the device. Firestore Security Rules in `firestore.rules` (workspace root) are the only server-side logic.

### Motivation: The Deafblind User Operating the App Alone

The main user is a Deafblind person who runs the app alone. That person cannot find on-screen buttons or scroll, but can reliably find the physical volume rocker by touch. The app already opens on Live Tactile Reader (the default destination), so the volume keys become the controls: Volume Up runs Smart Glance and Volume Down runs Deep Verify, in either reading mode. The on-screen gestures and the 72dp Deep Verify button stay for caregivers. A caregiver handles the camera permission dialog and onboarding on the first launch, and every later launch opens straight on Live Reader. Beginners also found the 80 ms Morse unit too fast. A unit of 250 ms with a 6-unit inter-letter gap gave them the confidence to learn, and they speed up over time on the Calibration screen, so these are the defaults for new users only. The design for this is in "Deafblind Solo Controls: Volume Keys, Ready Signal and Slow Defaults" under Architecture (requirements 1.5, 1.6, 1.25 to 1.29, 2.35 to 2.41, 5.17 to 5.19, 7.25 to 7.34, 8.21, 8.22).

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
3. In `AndroidManifest.xml` (main, debug, profile), replace any hard-coded package references. Register `android:name=".PulseNavApplication"` on `<application>`. Add the `CAMERA` and `VIBRATE` permissions (the optional runtime permission `READ_CONTACTS` of the incoming-message-reader spec is the only later exception).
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

### Smart Glance Evidence Gate and Unverified Escalation

This section covers requirements 2.31 to 2.34 and 6.61 to 6.76. It is specified here and not yet built (task 9.17, pending user research).

**Why.** The users are deafblind and cannot check what the phone says. A confident wrong reading, above all a medication dose, is worse than "could not read". Field evidence from 23 Nov 2026:

| Photo | Request-time ML Kit OCR | Smart Glance (`gemini-3.5-flash-lite`, thinking MINIMAL) | Deep Verify (`gemini-4-hydrogen`, budget 1024) |
|---|---|---|---|
| Printed medicine pack | Full packet text | `AGYCIN 500`, 0.99, correct | not run |
| Handwritten prescription on a brown envelope | Nothing | `PARACETAMOL 250`, category label, 0.85. The 250 is probably invented from medical knowledge and the dose is missing. | `PARACET 2X3`, category dosage, 0.85 |

ML Kit reads print well and handwriting poorly, so the amount of OCR text is a cheap on-device signal for print versus handwriting. The gate therefore delivers a Smart Glance result only when the OCR text backs it, and otherwise asks Deep Verify.

**Pure Kotlin (no Android imports).**

```kotlin
// ai/OcrEvidence.kt
enum class Evidence { STRONG, WEAK, EMPTY }
object OcrEvidence {
    const val MIN_WORDS = 3            // provisional, replace with values measured by tools/eval (task 9.17)
    const val MIN_MEAN_CONF = 0.6f     // provisional
    /** EMPTY when no token has text. STRONG when words >= MIN_WORDS and mean confidence >= MIN_MEAN_CONF. WEAK otherwise. */
    fun classify(tokens: List<OcrToken>): Evidence
}
// ai/Grounding.kt
object Grounding {
    /** normalize(s) = s uppercased with everything except letters and digits removed (spaces, hyphens, punctuation). */
    fun normalize(s: String): String
    /** True when the distilled text has at least one word with a non-empty normalized form and every such word is a substring of normalize(ocrText). UNKNOWN, BLANK and NO TEXT are never grounded. */
    fun isGrounded(distilledText: String, ocrText: String): Boolean
}
// ai/SmartGlanceGate.kt
sealed interface GateDecision { object Deliver; object EscalateDeepVerify; object Hint }
object SmartGlanceGate {
    /** Deliver iff evidence == STRONG && grounded. Otherwise EscalateDeepVerify when deepVerifyAvailable, else Hint. */
    fun decide(evidence: Evidence, grounded: Boolean, deepVerifyAvailable: Boolean): GateDecision
}
```

A "word" for `classify` is a token that contains at least one letter or digit. The mean confidence is taken over those tokens. Substring matching on the normalized text tolerates ML Kit splitting or joining words (`AGYCIN 500` against `AGYCIN500mg`). The cost is that a short word such as `OD` can match inside a longer OCR word, so grounding is a plausibility check, not proof. That is why the prompt rules below also forbid invention.

**Flow in `HybridTactileExtractor.extract` (Smart Glance only).** After step 6 (the existing low-confidence and handwriting escalation resend) and before step 8, when `opts.deepVerify` is false and the result did not come from `DeterministicFallback`:

1. `evidence = OcrEvidence.classify(ocr)` and `grounded = Grounding.isGrounded(result.distilledText, ocrText)`.
2. `deepVerifyAvailable = online && cloudAllowed && tokenOk && !quotaBlocked`. Cloud allowed is `enable_cloud_fallback`.
3. `SmartGlanceGate.decide(...)`. `Deliver` returns the result with `verifiedByOcr = true`. `EscalateDeepVerify` sends one `escalating` progress event on the route EventChannel, then runs the Deep Verify path (steps 2 to 5 with `purpose = DeepVerify`, the full-frame Bitmap, `deep_verify_model`, `PREFER_IN_CLOUD`, 15000 ms) and returns that result with `verifiedByOcr = false`, route `DeepVerifyCloud` and reason `Unverified`. The full-frame Bitmap comes from `HybridAiDelegate`, which already captures it for a user-triggered Deep Verify, so it must hand the extractor both the crop and the full frame for a Smart Glance call.
4. `Hint`, or an escalation that fails, times out or does not parse, returns `UNKNOWN`, confidence 0.0, category `general`, route `DeterministicFallback`, reason `Unverified`, `verifiedByOcr = true`. `LowConfidence.isLowConfidence` on the Dart side then plays the Try_Deep_Verify_Hint (Property 32), so the user can still try Deep Verify by hand.
5. Exactly one route event and one log line are written per `extract` call. The route event describes the final result (the escalated request when one ran). The first Smart Glance request is not logged as its own route line; its failure and thinking-retry lines still follow requirements 6.43 and 6.60.

The deterministic OCR fallback is built from OCR tokens, so it is grounded by construction and skips the gate (requirement 6.69). A user-triggered Deep Verify is never gated (requirement 6.70). A Smart Glance result that is itself `UNKNOWN` is never grounded and so escalates, which is intended: nothing legible in the crop should still get one full-frame attempt.

**Prompt rules.** `PromptBuilder.build` adds the same four lines to the Smart Glance prompt and the Deep Verify prompt: output only characters that are visibly written; never add names, strengths or doses from medical knowledge; if a dosing frequency is visible (`2X3`, `1X2`, `1X3`, `TDS`, `BD`, `OD`) output the NAME plus the FREQUENCY within `max_distilled_words` with category `dosage`; if nothing is legible output `UNKNOWN`. A JVM test asserts the rules appear in both prompts. Prompt rules reduce invention but do not prove anything, which is why the gate does not rely on them alone.

**Marker for the user.** `ExtractionResult` gets `verifiedByOcr: Boolean = true` and the bridge map carries it. In Dart, `TactileReadResult.verifiedByOcr` defaults to true when the key is absent and is not written to Firestore (it is not part of `ScanSessionRecord`, so the Security Rules and requirement 3.11 are unchanged). For a non-low-confidence result with `verifiedByOcr == false`, `AiReaderProvider` plays `MorseHapticSignatures.uncertainPrefix()` through `pulseRawWaveform`, then the Category_Prefix (if enabled), then the Morse pulses, and `AiDistillationCard` shows "Handwriting. Please confirm" in the live region.

| Pattern | Pulses | Timings (ms) | Amplitudes |
|---|---|---|---|
| `uncertainPrefix()` | 3 pulses of 60 ms, gaps 80 ms | [0, 60, 80, 60, 80, 60] | [0, 160, 0, 160, 0, 160] |

It differs from `activityStart` (100 ms pulses at 200 with 100 ms gaps, 1 to 4 pulses), `resetSwipeBuzz` (one 1200 ms pulse), the error pattern, the category prefixes (45 to 70 ms pulses at other counts or gaps: dosage 2, hazard 5, price 2 rising, room 1) and `tryDeepVerifyHint` (two 300 ms pulses). A Dart test compares it by value with every one of these and checks the pulse count, pulse length, gap and amplitude.

**Busy pattern (reuse).** design.md and the code have no dedicated "processing" haptic. The existing busy indication is `ReaderState.busy` (Smart Glance controls disabled, hourglass state) plus `ReaderState.deepVerifyBusy`, which drives the `DEEP VERIFY (running)` pill in `TelemetryBadges` and the hourglass icon of `DeepVerifyButton`. An Unverified_Escalation reuses exactly these two. Dart cannot know that Kotlin escalated until a result arrives, so Kotlin sends one progress event `{"type":"escalating","reason":"unverified"}` on the existing route EventChannel just before the Deep Verify request. `RouteEvent.tryParse` returns `null` for it as for any non-route event, and a small `RouteProgress.tryParse` in `datamodels/route_event.dart` recognizes it; `AiReaderProvider` then sets `deepVerifyBusy` true until the call returns. This event is a new item on the channel contract and needs confirming at review.

**Evaluation harness (first step of task 9.17, development tool, not shipped).** `tools/eval/` holds a script (Python 3 or Dart, standard library only) with a README. Input: a gitignored folder, for example `tools/eval/photos/`, of 15 to 20 labelled images (printed packs, handwritten envelopes, poor light) and a `labels.csv` or `labels.json` with `file`, `expectedText`, `expectedCategory`. For each image and each configuration (model plus thinking setting, from a small list in the script), it calls the Gemini REST `generateContent` endpoint that the Firebase AI Logic Developer API uses in development, with the app's prompt rules and response schema, and writes a report with exact-match accuracy, dose correctness (the expected dose or frequency token is present and no extra dose is invented), median and maximum latency, and a table of OCR evidence statistics (word count and mean confidence per image, split into print and handwriting). The OCR figures come from running ML Kit offline on the same images, or from values the user records in the labels file; the script reads them from an optional `ocr` column and the README explains how to produce it. The report is how `MIN_WORDS` and `MIN_MEAN_CONF` get chosen. The API key is read from `pulsenav/android/app/google-services.json` (`client[0].api_key[0].current_key`) at run time, is sent only in the request, and is never printed or written to the report. `.gitignore` excludes the photo folder and report output because photos may show personal data.

**Unchanged.** The 10000, 15000 and 1500 ms limits, `deep_verify_model` and its thinking values, the per-model Smart Glance thinking config of task 9.16 and the 9 Remote Config keys.

**Testing.** Property 35 and Property 36 (JVM, Kotest): `OcrEvidence`, `Grounding` and `SmartGlanceGate`. `HybridTactileExtractorTest` with `FakeHybridModelGateway`: a printed-pack case delivers the Smart Glance result with `verifiedByOcr = true` and one gateway call; a handwriting case (empty OCR, invented `PARACETAMOL 250`) makes a second call with `DeepVerify` purpose, the full-frame Bitmap and `deep_verify_model`, returns `verifiedByOcr = false`, route `DeepVerifyCloud` and reason `Unverified`, and writes one route line; an offline, quota-blocked and cloud-disabled case each returns `UNKNOWN` with no second call; a failed escalation returns `UNKNOWN`; a user-triggered Deep Verify is never gated; the deterministic fallback is not gated. `PromptBuilderTest` checks the four rules in both prompts. `RouteLogFormatterTest` checks `escalationReason=unverified`. Dart: `uncertainPrefix` values and distinctness, `RouteEvent` round trip with `unverified` (Property 27 still holds), `RouteProgress.tryParse`, `TactileReadResult` default `verifiedByOcr`, `AiReaderProvider` order (uncertain prefix, category prefix, Morse), no marker when `verifiedByOcr` is true, hint wins over marker for a low-confidence result, `deepVerifyBusy` set by the progress event, and a widget test for the card message and live region.

### Deafblind Solo Controls: Volume Keys, Ready Signal and Slow Defaults

This section covers requirements 1.5, 1.6, 1.11, 1.12, 1.25 to 1.29, 2.35 to 2.41, 3.9, 5.4, 5.17 to 5.19, 7.10, 7.25 to 7.34, 8.21 and 8.22 (task 9.18). The motivation is in the Overview.

**Key flow.** Kotlin consumes the volume keys only while `volumeKeysActive` is true. It does not decide what a press means: it sends every key-down as an event and Dart decides with one pure function. This keeps the decision in one place that a property test can cover.

```mermaid
sequenceDiagram
    participant U as User
    participant MA as MainActivity (Kotlin)
    participant BR as NativeBridgeService
    participant RP as AiReaderProvider
    participant K as Kotlin pipeline
    U->>MA: volume key down
    alt volumeKeysActive false
        MA-->>U: system volume (no interception)
    else volumeKeysActive true
        MA->>MA: consume key, no system popup, track down state
        MA->>BR: {"type":"volumeKey","direction","repeatCount","otherKeyDown"}
        BR->>RP: VolumeKeyEvent
        RP->>RP: VolumeKeyAction.decide(...)
        alt SmartGlance or DeepVerify
            RP->>K: pulseRawWaveform(press confirmation) within 50 ms
            RP->>K: runSmartGlance(deepVerify: false or true)
            Note over RP,K: silence while Deep Verify processes
            K-->>RP: result, then prefix and Morse as before
        else StopPlayback
            RP->>K: stopHaptics() within 50 ms, no request
        else Busy
            RP->>K: pulseRawWaveform(busyBuzz())
        else Ignore
            RP-->>RP: nothing
        end
    end
```

**Kotlin side.** `MainActivity.onKeyDown` and `onKeyUp` call `bridge.handleVolumeKey(keyCode, event)`. When `volumeKeysActive` is false it returns false and the system handles the key (requirement 1.6). When true it consumes both key-down and key-up for `KEYCODE_VOLUME_UP` and `KEYCODE_VOLUME_DOWN` (so the system popup never appears), keeps a small set of keys that are currently down, and on key-down emits the event with `repeatCount = event.repeatCount` and `otherKeyDown` = the other volume key is in the down set. A pure helper `bridge/VolumeKeyMapper.kt` (no Android imports) maps the key code to `up`, `down` or null and builds the event map, so a JVM test can cover it. `MorseUnit.kt` is removed because nothing else calls `step`. The TalkBack shortcut (both keys held) is handled by the accessibility service before the app sees a long hold, and the `otherKeyDown` flag makes the app do nothing if the keys reach it.

**Decision function (Dart, pure).**

```dart
// core/volume_key_action.dart
enum VolumeKeyActionKind { smartGlance, deepVerify, stopPlayback, busy, ignore }

abstract final class VolumeKeyAction {
  /// Checks in this order: repeat, both keys, playing, busy, direction.
  static VolumeKeyActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
    required bool playing,   // Morse or a hint is playing
    required bool busy,      // a Smart Glance or Deep Verify request is running
  });
}
```

| Order | Condition | Result | Haptic | Request |
|---|---|---|---|---|
| 1 | `repeatCount > 0` | Ignore | none | none |
| 2 | `otherKeyDown` | Ignore | none | none |
| 3 | `playing` | StopPlayback | none (the stop is the feedback) | none, the next press starts a new read |
| 4 | `busy` | Busy | `busyBuzz()` | ignored |
| 5 | direction up | SmartGlance | `pressConfirm()` within 50 ms | `runSmartGlance(deepVerify: false)` |
| 5 | direction down | DeepVerify | `pressConfirm()` within 50 ms (the same pattern as for up) | `runSmartGlance(deepVerify: true)` |

`AiReaderProvider` gets `onVolumeKey(VolumeKeyEvent)`. `playing` is the existing playback state that tap-to-stop uses (requirement 7.17), and `busy` is `ReaderState.busy`. SmartGlance calls the existing `runSmartGlance` path and DeepVerify calls the existing `triggerDeepVerify()`, so result handling (low-confidence hint, uncertain prefix, category prefix, Morse, session record) does not change. Both work in Spell and Smart Glance reading mode, because the request does not depend on the reading mode. `LiveReaderScreen` subscribes to `volumeKeyEvents` and forwards them; it no longer saves `morseUnitMs`.

**Press confirmation and other patterns.** All are pure builders on `MorseHapticSignatures`, played through `pulseRawWaveform`. While a Deep Verify request processes, nothing vibrates until the result (the user chose this to avoid confusion), except the `busyBuzz()` answer to a press.

| Builder | Timings (ms) | Amplitudes | Meaning |
|---|---|---|---|
| `pressConfirm()` | [40] | [255] | Volume Up or Volume Down accepted: one tick, the same for both keys (the user knows which end of the rocker was pressed) |
| `busyBuzz()` | [150] | [150] | Press ignored, request still running |
| `readyPattern()` | [60, 80, 250] | [180, 0, 255] | Camera running, a press will work |

Distinctness (requirement 2.39). Two patterns are distinct when they differ in pulse count, or in some pulse or gap duration by at least 10 ms, or in some amplitude by at least 40. The nearest existing patterns are compared below.

| Existing pattern | Shape | Closest new pattern | Why it is distinct |
|---|---|---|---|
| `activityStart(1)` | [100] @200 | `pressConfirm` [40] @255, `busyBuzz` [150] @150 | Duration differs by 60 and 50 ms |
| `activityStart(2..4)` | 2 to 4 pulses of 100 ms @200 | `pressConfirm`, `busyBuzz` | Pulse count |
| `resetSwipeBuzz` | [1200] @230 | `busyBuzz` | 1200 vs 150 ms |
| error pattern | defined in task 1.8 and requirement 1.2 | all three | Compared by value in the test; if any pair fails the rule, change the new pattern, not the old one |
| `categoryPrefix` dosage, hazard, price, room | [45,70,45] @200; 5 pulses; [60,60,60] @120/220; [70] @200 | all three | Count, or 20 ms or more in a pulse |
| `tryDeepVerifyHint` | [300,150,300] @200 | `readyPattern` | Both have 2 pulses; ready has 60 and 250 ms pulses and a 80 ms gap, 40 or more ms from the hint in every duration |
| `uncertainPrefix` | [60,80,60,80,60] @160 | `readyPattern`, `pressConfirm` | Count (3 vs 2 and 3 vs 1) |
| alignment tick | 20 ms @60 | `pressConfirm` | 20 ms and 195 amplitude apart |
| lock snap | 50 ms @160 | `pressConfirm` [40] @255 | Duration differs by 10 ms and amplitude by 95 |

The snap and `pressConfirm` are the closest pair in duration. The snap only occurs while a finger is aligned under text and is much weaker (amplitude 160 vs 255), so Property 38 uses the amplitude arm of the rule for that pair.

**Playback gate.** A result can arrive almost at once (the deterministic OCR fallback or an offline result), and its first pulses would merge with the Press_Confirmation tick. The pure helper `PlaybackGate.delayBeforePlayback(DateTime pressAt, DateTime resultAt, {int minGapMs = 500}) -> Duration` in `lib/core/playback_gate.dart` returns `max(0, minGapMs - (resultAt - pressAt))` as a `Duration`, so it is zero when `resultAt - pressAt >= 500 ms`. `AiReaderProvider` records `pressAt` (from an injectable clock) only when `VolumeKeyAction.decide` returns SmartGlance or DeepVerify, at the moment it plays `pressConfirm()`. When the result arrives, it waits `delayBeforePlayback(pressAt, clock.now())` before it starts the Uncertain_Prefix, Category_Prefix, Morse or Try_Deep_Verify_Hint, and it clears `pressAt` afterwards. A press that maps to StopPlayback, Busy or Ignore never sets `pressAt`, and results that do not come from a volume key press (on-screen triggers) are not delayed (requirement 7.35).

**Ready signal.** `LiveReaderScreen` plays `readyPattern()` once when `startCameraPipeline()` returns true after the permission is granted (requirement 7.33). A pipeline restart (for example after the app returns from the background) plays it again. The Live Tactile Reader Activity-Start signature (1 pulse) belongs to navigation between primary destinations, so launching straight onto Live Reader plays only the ready pattern. This avoids two overlapping signals at start.

**Keep screen on.** A new bridge command `setKeepScreenOn(on: bool)` is validated by `ArgValidator.setKeepScreenOn` and calls `window.addFlags` or `clearFlags` with `FLAG_KEEP_SCREEN_ON` on the main thread. `LiveReaderScreen` sets it true together with `setVolumeKeysActive(true)` and false when it becomes inactive. `MainActivity.onDestroy` clears it. Without it the screen would time out and stop the camera and volume keys for a user who cannot touch the screen to wake it.

**Volume key ownership.** `LiveReaderScreen` sets `volumeKeysActive` true, and so do `TactileKeyboardScreen` (including Destination_Mode and Contact_Page_Mode), the `ShowScreen` it opens (tactile-keyboard spec) and `MessageReaderScreen` (incoming-message-reader spec). `LiveReaderScreen` stays the only screen where a volume key starts Smart Glance or Deep Verify. `CalibrationScreen` stops subscribing to `volumeKeyEvents`, never calls `setVolumeKeysActive`, and removes the help text "Volume up and down change the Morse unit"; its sliders are the only way to change the unit. On every other screen the volume keys are the system volume. `VolumeKeyEvent` drops `morseUnitMs` and gains `repeatCount` (default 0) and `otherKeyDown` (default false); `tryParse` stays strict (requirement 1.26).

**Starting mode.** `ReaderState.mode` defaults to `ReadingMode.smartGlance` (it was `spell`). The mode is held in memory only, so every app start opens in Smart Glance, which includes new users. A caregiver can switch to Spell on screen. The pills and the two-finger gestures are unchanged.

**Slow defaults for new users.** `TactilePreferences.morseUnitMs` defaults to 250 and `interLetterGapMultiplier` to 6.0 (ranges 60..250 and 3.0..6.0 are unchanged). The tolerant parser in `fromJson` uses these as the fallback for a missing, null or wrong-type field, and the clamp keeps any stored in-range value. `AppRemoteConfig.morseUnitMs` defaults to 250 in `AppRemoteConfig.defaults`, in the `fromJson` fallback and in the `fromRemote` fallback. `RemoteConfigResolver.effectiveInterLetterGap` falls back to 6.0 when there are no prefs. `remoteconfig.template.json` publishes `morse_unit_ms` 250 (deployed with `firebase deploy --only remoteconfig --project fbailogic26vrt-3039`). Seeding (requirement 5.13) stores the effective Remote Config value, which is now 250 unless a fetched value differs. A document that already exists in `tactile_prefs` is never rewritten (requirement 5.17), so existing users keep their stored 80 ms or any other value. The Learn_Morse_Screen already reads the effective values, so learning mode plays at 250 ms and 6.0 for new users (requirement 8.22).

**Removed.** Property 23 (volume key unit stepping), `MorseUnit.step`, `MorseUnit.kt`, `MorseUnitPropertyTest.kt` and the `morseUnitMs` field of the channel event are retired. Property 37 replaces the press logic, Property 38 covers the new builders and Property 39 covers the playback gate.

**Testing.** Dart unit tests: defaults (new prefs 250 and 6.0; stored values preserved; missing field gives the new defaults), the Remote Config template test, `VolumeKeyEvent` parsing, Property 37, Property 38 with exact values, Property 39 with a fake clock, and widget or provider tests with a fake `NativeBridgeService` that Up calls `runSmartGlance(deepVerify: false)` and Down calls `runSmartGlance(deepVerify: true)` in both reading modes, that a press during playback calls `stopHaptics` and starts no request, that a press while busy plays `busyBuzz()` only, that a fast result after a press waits for the 500 ms gate and a late result does not, that a press that stops playback or is ignored opens no gate, that the ready pattern plays once after `startCameraPipeline` returns true, that `setKeepScreenOn` follows the screen, and that `CalibrationScreen` never calls `setVolumeKeysActive(true)`. Kotlin JVM tests: `VolumeKeyMapperTest` (key code mapping, event map with `repeatCount` and `otherKeyDown`), an `ArgValidator.setKeepScreenOn` case in Property 24, and the consume and pass-through rule if it is written as a pure function.

### Orientation and Rotation

This section covers requirements 1.21, 2.26 to 2.28, 7.21 and 7.22. Users keep moving the phone, so the app works in portrait, reverse portrait, landscape and reverse landscape and never locks orientation.

- **No recreation.** The `MainActivity` manifest entry already declares `configChanges` with `orientation|screenSize|density` (plus others), and no `screenOrientation` attribute is set. A rotation therefore does not recreate the activity, and the camera pipeline, haptics, `volumeKeysActive` and Flutter state continue.
- **Physical orientation to target rotation.** `FingerOcrAnalyzer` owns an `OrientationEventListener`. It maps the device angle (0..359, or `ORIENTATION_UNKNOWN`) to a `Surface.ROTATION_*` value through the pure function `OrientationMapper.surfaceRotation(degrees, previous)` (quarter-turn buckets with hysteresis; unknown keeps the previous value) and sets `targetRotation` on both the `Preview` and `ImageAnalysis` use cases within 500 ms. It never unbinds or rebinds. Using the physical sensor, not the display rotation, keeps this working when the system orientation lock is on.
- **Upright frames.** `ImageInfo.rotationDegrees` is still applied to every analyzed frame to produce an upright bitmap before MediaPipe and ML Kit. Landmark coordinates, the ROI (above the fingertip in the upright frame) and the telemetry fields are normalized to that upright frame.
- **Preview geometry.** The `Preview` `SurfaceRequest` transformation info (rotation and resolution) is converted by `OrientationMapper.quarterTurns(rotationDegrees)` into the clockwise quarter turns to apply to the Texture. The analyzer emits a new telemetry event `{"type":"preview","width":<upright int>,"height":<upright int>,"rotationDegrees":<0|90|180|270>}` whenever the geometry changes. The simplest way to give Flutter the initial value is a sibling command `getPreviewInfo` returning the same map (the `startCameraPipeline` result stays `bool`, so `getPreviewTextureId` is not extended). `ArgValidator` accepts it with no arguments.
- **Dart side.** `PreviewGeometry` (`datamodels/preview_geometry.dart`) has `width`, `height`, `rotationDegrees`, a strict `tryParse` (positive sizes, rotation in 0, 90, 180, 270, otherwise null), `toJson` and a `quarterTurns` getter. `NativeBridgeService` adds `previewEvents` (valid events only) and `getPreviewInfo()`. `LiveReaderScreen` wraps the `Texture` in `RotatedBox(quarterTurns)` inside an `AspectRatio` of the upright size, letterboxed (`FittedBox`/centered, never cropped). The ROI box and fingertip reticle overlay sits in the same box, so normalized telemetry lines up with the picture. The Texture stays excluded from the accessibility tree.
- **Layouts.** `AdaptiveShell` keeps its width breakpoints (below 600dp mobile, 600dp and above tablet split) and re-evaluates them on every orientation change through `LayoutBuilder`. Providers hold the state, so it survives the layout switch.
- **Testing.** A pure unit test covers `OrientationMapper` (device degrees to `Surface.ROTATION_*`, including boundaries, unknown and hysteresis, and transformation rotation to quarter turns). A Dart widget test covers `PreviewGeometry.tryParse` and the rotated, letterboxed texture box with an overlay alignment check. Manual device checks cover all four orientations, with and without the system orientation lock.

### Flat Editorial Visual Design

This section covers requirements 2.8, 2.9 and 10.1 to 10.47 (task 9.20). It changes presentation only. Haptic patterns, state, providers, callbacks, data flow and Semantics labels do not change.

**Rationale.** Caregivers and partially sighted users read the screen. Screenshots of the build showed three problems: the bottom bar labels "Calibration and Sensitivity" and "Practice Decks and Caregiver Sync" wrapped to three lines and were clipped, the share code was buried in a subtitle, and every control read as the same white rectangle with a radio-circle word ("○ Off"). A flat editorial puzzle style (near-white canvas, flat pastel tiles, dark ink, pill buttons) fixes these with short visible labels, color-coded cards and chips that always carry an icon and text, and a few read-only progress elements. The Deafblind user relies on haptics, which do not change, so the redesign adds no new haptic and removes none.

**Palette tokens** (`ui/app_colors.dart`, extending `AppColorPalette`; the 17 original fields stay and 12 are added; every field is non-null in all three palettes):

| Field | Light | Dark | High-Contrast |
|---|---|---|---|
| canvas | #F8F9FC | #0B0E14 (unchanged) | #000000 |
| surface, surfaceElevated | #FFFFFF | #151A23 (unchanged) | #0A0A0A |
| ink, textPrimary | #1D2226 | #F3F4F6 (unchanged) | #FFFFFF |
| inkSecondary, textSecondary | #4A4E54 | existing secondary text | #FFFFFF |
| inkMuted | #8C9196 | muted, disabled only | #FFFFFF with a non-color cue |
| disabledFill, hairline | #E5E7EB | a dark neutral | #0A0A0A with a 2dp border |
| calloutCream | #FFF4DE | a dark warm neutral | #000000 with a 2dp #FFD600 border |
| pastelPeriwinkle (also primary) | #9299F8 | darkened, at least 4.5:1 with textPrimary | #FFD600 |
| pastelSky (also morseDotActive) | #6AC1FA | darkened | #FFD600 |
| pastelCyan | #35D6F7 | darkened | #FFD600 |
| pastelMint (also alignmentLocked) | #96E08D | darkened | #FFD600 |
| pastelLime (also alignmentNear) | #CEDB65 | darkened | #FFD600 |
| pastelAmber (also morseDashActive, offlineBadge) | #F0CE54 | darkened | #FFD600 |
| cloudFallbackBadge | #FFFFFF | surfaceElevated | #0A0A0A |
| danger | #B42318 | existing | #FFFFFF |
| borderStrong, borderSubtle | ink, hairline | existing | #FFD600 at 2dp |

Dark keeps its existing colors and darkens only the pastel fields. High-Contrast keeps #FFD600 on #000000 (14.8:1 or more, requirement 2.3) and has no pastels. In Light, text on any pastel fill is `ink` (#1D2226), never white.

**Type scale** (`ui/app_typography.dart`; family `PlusJakartaSans`, bundled in `pulsenav/assets/fonts/` at weights 500, 600, 700 and 800 with `OFL.txt` beside it, declared under `fonts:` in `pubspec.yaml`, listed in the README, and never fetched at runtime):

| Style | Size | Weight | Notes |
|---|---|---|---|
| Screen title | 22 sp | 800 | letterSpacing -0.3 |
| Hero readout (AI card text) | 32 sp | 800 | tabular figures |
| Card title, section header | 18 sp | 700 | |
| Body | 15 sp | 500 | height 1.35, color inkSecondary or ink |
| Pill and badge | 14 sp | 600 | |
| Morse strings, big numbers | monospace, tabular figures | 700 | requirement 2.12 |

All sizes scale with the system font scale. At 200 percent every row wraps or scrolls and never overflows (requirement 2.24). Long labels use `Flexible` with soft wrap, not `maxLines: 1` ellipsis, except the NavigationBar labels, which are short by design.

**Shapes and elevation** (`ui/app_spacing.dart`, `ui/app_theme.dart`): `elevation: 0` and `scrolledUnderElevation: 0` everywhere, no `BoxShadow`. Cards radius `radiusMd` 14 with a 1 px hairline, tiles `radiusTile` 16, form fields `radiusField` 12, Morse tiles `radiusSegment` 10, pads spaced by `keyGap` 10, all pills `StadiumBorder`. Requirement 2.13 tokens stay.

**Pill contract** (one widget, `ui/widgets/pill_button.dart`, replacing the look of `TactileControl`; `TactileControl` keeps its callback, haptic call and Semantics wiring and delegates painting):

| State | Fill | Border | Content | Semantics value |
|---|---|---|---|---|
| enabled | surface | 1.2 px ink (2dp in High-Contrast) | ink label, optional icon | existing state word, for example "Ready" |
| selected, on | pastelPeriwinkle | 1.5 px ink | leading check icon, ink label | "Active", "On" or "Playing" |
| disabled | disabledFill | none | inkMuted label | "Disabled" or "Off" |

Minimum height 56dp, 72dp for primary edge-anchored actions (the 44 to 48 px of the old skill draft is rejected: it breaks requirement 2.7). The state word that used to be drawn as "○ Off / ○ Ready / ✓ Active" now lives in the Semantics value, and the non-color cues are the check icon, the border weight and the fill, so TalkBack still announces "Active", "Off", "Ready" or "Playing".

**Chip mapping** (`ui/chip_style.dart`, pure, no Flutter imports, no Color): `chipStyleFor(route, confidence, lowConfidence)` returns a `ReaderChips { routeChip, confidenceChip?, showLowConfidenceCallout }`. A `ChipStyle` is `{ fill: ChipFill, borderWidth, icon: ChipIcon, label, semanticsLabel }`. Widgets map `ChipFill` to a palette field.

| Input | Chip | ChipFill | Icon | Label |
|---|---|---|---|---|
| route onDevice | route | mint | phone | ON-DEVICE |
| route inCloud | route | whiteOutlined | cloud | CLOUD |
| route deepVerifyCloud | route | periwinkle | hourglass | DEEP VERIFY |
| route deterministicFallback | route | amber | offline | OFFLINE FALLBACK |
| confidence 0.80 to 1.0 | confidence | mint | check | for example 85% |
| confidence 0.30 to 0.79 | confidence | whiteOutlined | info | for example 62% |
| confidence below 0.30, or lowConfidence | none; callout "Could not read. Try Deep Verify" | cream with amber 1.5 px border | warning | the callout text |

Confidence is clamped to 0..1 and a NaN counts as 0. The function is total: every route value, every double and both flags return a value with a non-empty label and an icon. The status pills on the camera card (OFFLINE, ON-DEVICE, CLOUD, DEEP VERIFY, SPELL, SMART GLANCE) reuse `ChipStyle`.

**Pure helpers.** `core/progress_segments.dart`: `progressSegments(int total, int currentIndex)` returns `List<SegmentState>` (done, current, upcoming); an index equal to `total` means every segment done (the completion state); `total < 1` returns an empty list and an index is clamped to `0..total`. `core/week_track.dart`: `WeekTrack.practicedDays(Iterable<DateTime> attemptTimes, DateTime now)` returns a `List<bool>` of seven (Monday first). The week is the local calendar week (Monday 00:00 to Sunday 24:00 in local time) that contains `now`; each timestamp is converted with `toLocal()` and counted by its local weekday. This is not the "past 7 days" window of the weekly summary (requirement 9.13), so the stats row uses the summary as it is and the Week_Track uses the calendar week. Plural helper `ui/plural.dart`: `promptCountLabel(n)` gives "1 prompt" and "8 prompts".

**Per-screen layout notes** (every callback, provider, Semantics label and haptic call stays):

- **Shell (`primary_navigation_shell.dart`).** `NavigationDestination` labels Reader, Drill, Tune, Decks (one line, `labelBehavior: alwaysShow`); each destination wrapped in `Semantics(label: <full name>)`; indicator pastelPeriwinkle with ink icon and label; bar at least 72dp; Activity-Start haptics unchanged. App bar titles use the short names, and the full name is the header Semantics label.
- **Live Reader.** Camera card radius 14 with a hairline. Mode selector: two-segment pill group "Spell | Smart Glance" (selected segment periwinkle plus check, mapped to the existing `ReaderState.mode`). Smart Glance and Deep Verify are full-width pills of at least 72dp; Deep Verify keeps hourglass and running state. A hint line "Volume Up: Smart Glance · Volume Down: Deep Verify" sits under them. It keeps the volume-key wiring of task 9.18 untouched. AI Distillation Card: white card, hero text, category chip (icon plus text), Morse preview in monospace, route and confidence chips from `chipStyleFor`, Replay pill of at least 72dp, cream callout with a 1.5 px amber border for low confidence. Routing Inspector: key-value rows with hairlines and a pill expander.
- **Learn Morse Drill.** Progress_Track above the prompt (done mint, current amber with a 1.5 px ink ring, upcoming disabledFill, Semantics "Prompt 2 of 6"). Block-path row "Block 1 of 9" with the block letters as small pastel tiles. Entered Morse as periwinkle tiles (radius 10, filled circle for a dot, bar for a dash) inside a 1.5 px ink outer ring, with a placeholder tile when empty. Pills for Play Suffix Only and End session. Keypad: the three full-height columns, hit areas and semantics stay; pads radius 16 with 10dp gaps (DOT sky, SUBMIT and SPACE surface with a 1.5 px ink border, DASH amber) and a 2dp ink pressed ring. "Block complete" card (headline, accuracy as a big number, mint "Next block" or "Practice again" pill) restyles the existing completion state, using only data the session already holds.
- **Practice Decks and Caregiver Sync.** Stats row (Attempts, Accuracy %, Avg ms, Trend) from the weekly summary the screen already computes, then the Week_Track (practiced amber with check, other days disabledFill). Deck cards by source (caregiver periwinkle, alternating amber for adjacent caregiver cards; Quickstart sky; sentence mint), prompt count in a white badge with a 1.2 px ink border, Edit as a white pill. Share code ticket: code in large tabular letters in a calloutCream inner card inside a 1.5 px ink ring (radius 16, 4dp gap), and a "Copy code" pill that calls `Clipboard.setData`, emits the existing tactile confirmation and announces "Code copied" through a live region. Outlined fields (1.2 px ink, radius 12, label above), full-width Save deck and Publish pills, cream import banner with an icon. The duplicate "Deck 01" seen in a screenshot is an open issue: task 9.20 investigates (a duplicate import by shareCode, a duplicate document id, or the list builder showing both `practice_decks` and the adaptive deck) and dedupes the display or the import, with no other data change.
- **Calibration.** Sections as white cards; sliders with an ink track, a periwinkle active track and a 28dp thumb with an ink border; the value as a big tabular number with its unit; the debug Inference_Mode override as a pill selector.
- **Onboarding and initialization.** The same tokens, type scale and pills.

#### Morse Cheat Sheet

Requirements 10.38 to 10.47. A reference screen for the Learn Morse Drill tab.

- **Layout.** The Learn_Morse_Screen shows a "Cheat sheet" Pill_Control (56dp or more) that pushes `screens/morse_cheat_sheet_screen.dart` as a route with a back control. The Activity-Start haptics are not replayed on push or pop. A search field sits at the top. Below it are three sections in order: Letters (A to Z), Numbers (0 to 9), Symbols (. , ? / - and any other symbol the codec supports), each with a section header and a grid. The grid has 3 columns below 600dp and 6 columns at 600dp or wider. At 200 percent font scale the tiles grow in height and the grid may drop to 2 columns, so nothing overflows. An empty filter result shows "No match" in place of the grid.
- **Tile.** Flat editorial tile (radius radiusTile, 1.2 px ink border): Letters pastelPeriwinkle, Numbers pastelSky, Symbols pastelAmber, ink text. It shows the character large, the pattern as dot and dash glyph tiles (the glyphs of the entered-Morse row), and the text pattern in the monospace family. A symbol tile also shows its name.
- **Data source.** `core/morse_cheat_sheet.dart` is pure. `MorseCheatSheet.entries()` reads the supported characters from the `MorseCodec` table (no second hard-coded table) and returns `CheatSheetEntry { char, section, name, pattern }`, where `pattern` is `MorseCodec.toMorseString(char)`. `section` comes from the character class (letter, digit, other). `symbolName(char)` returns the display name for a symbol (period, comma, question mark, slash, hyphen) and falls back to the character itself for any other supported symbol, so a codec addition still appears. `filter(query)` trims the query, lower-cases it, and keeps the entries whose lower-cased character or name contains it; an empty query returns all entries.
- **Haptic behavior.** Tapping a tile calls the existing AI_Reader_Provider pulse path with the character and the effective `morseUnitMs` and gap multipliers that the drills use (the same resolver, so a Calibration change applies), and plays the standard tactile confirmation. Tapping while playing stops playback, as in criterion 7.17. `dispose` and leaving the route stop playback. There is no AI call, no Firestore write and no drill attempt. During a drill session the screen is a pushed route above the session, so the session state, the prompt index and the answer are untouched and opening it does not count as an answer.
- **Semantics.** Each tile reads the character, the name for a symbol, and the pattern in words: "A, dot dash" and "Question mark, dot dot dash dash dot dot". Dot and dash glyphs and the text pattern are excluded from the semantics tree so TalkBack reads the label once. The search field is labeled "Search characters".
- **Tests.** Property 44 in `test/core/morse_cheat_sheet_test.dart` (kiri_check, `maxExamples` at least 100, for the filter over random queries). Widget tests in `test/screens/morse_cheat_sheet_screen_test.dart` with a fake `NativeBridgeService`: opens from the Drill tab; every codec character is present; the Semantics label format; a tap calls pulse with the effective timing; a tap during playback stops it; popping the route stops it; no overflow at 360dp width and at 200 percent font scale.

**Gamification limits.** Presentation only. No new persisted field, no new provider beyond read-only derivations (the stats row, the Week_Track and the Progress_Track are computed from state and local `drill_attempts` that already exist), no sound, no animation over 300 ms, and `MediaQuery.disableAnimations` turns off every non-essential animation (segment fill, check pop).

**Accessibility mapping.**

| Requirement | How the redesign keeps it |
|---|---|
| 2.3 | High-Contrast keeps #FFD600 on #000000 and 2dp borders and has no pastels. |
| 2.7 | `PillButton` minimum height 56dp (72dp for primary actions), full Semantics label, state word in the Semantics value, check icon and border weight as non-color cues. |
| 2.21, 2.30, 2.33 | The live regions of the AI card and the "Code copied" announcement stay as live regions. |
| 2.24 | Contrast test over every declared pair; 200 percent font scale widget tests on each redesigned screen. |
| 2.25 | NavigationBar at least 72dp, four destinations, full names as Semantics labels, logical focus order, Activity-Start haptics unchanged. |

**Testing.** Properties 40 to 43 (and Property 44 for the cheat sheet, see "Morse Cheat Sheet") (kiri_check, `maxExamples` at least 100): `test/ui/palette_contrast_test.dart`, `test/ui/chip_style_test.dart`, `test/core/progress_segments_test.dart`, `test/core/week_track_test.dart`. Widget tests: the four NavigationBar labels render on one line at 360dp width and 200 percent font scale and the Semantics labels are the full names; each pill state exposes its state word in Semantics; the AI card shows the right chips for a mint, an outlined and a low-confidence result; the keypad columns keep full height and a hit area of at least 56dp; "Copy code" writes the code to a fake clipboard (`SystemChannels.platform` mock for `Clipboard.setData`), plays the tactile confirmation and announces "Code copied"; reduced motion disables the animations; the plural helper gives "1 prompt" and "8 prompts". Golden tests for Light, Dark and High-Contrast are optional. Device check: screenshots of Reader, Drill, Tune and Decks in all three palettes, no overflow at 200 percent font scale, and TalkBack reading the full destination names.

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
enum class EscalationReason { None, LowConfidence, Handwriting, DeepVerify, OnDeviceError, QuotaExceeded, Offline, Unverified }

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
| `escalationReason` | `none`, `lowConfidence`, `handwriting`, `deepVerify`, `onDeviceError`, `quotaExceeded`, `offline`, `unverified` |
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

The Dart enums mirror the Kotlin ones: `RouteKind { onDevice, inCloud, deepVerifyCloud, deterministicFallback }` and `EscalationReason { none, lowConfidence, handwriting, deepVerify, onDeviceError, quotaExceeded, offline, unverified }`.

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

#### Release signing and off-Play distribution

The app is distributed as an APK from the owner's website for judges and is not published on Google Play. Release installs must still pass Play Integrity, because Firebase AI Logic requires App Check enforcement. The Play Integrity provider supports apps distributed outside Google Play (Firebase App Check documentation).

- **Keystore files.** `pulsenav/android/pulsenav-release.jks` (alias `pulsenav`, RSA 2048, validity 10000 days, random password) and `pulsenav/android/key.properties`. Both are gitignored (`pulsenav/android/.gitignore`). The password is never printed in logs or chat and never committed.
- **`key.properties` keys.** `storePassword`, `keyPassword`, `keyAlias`, `storeFile`.
- **Signing config.** `android/app/build.gradle.kts` reads `key.properties` for the release `signingConfig`. If the file is absent (fresh clone, CI), the release build falls back to the debug signing config and prints a Gradle warning, so `flutter build apk --release` still works for contributors. An APK built through the fallback is never distributed.
- **Debug builds** keep the debug key and the App Check debug provider. The debug token registered as `redmi-note-14` is for development only and is revoked after judging.
- **SHA registration.** The release SHA-1 and SHA-256 (read with keytool) are added to the Firebase Android app next to the debug ones with `firebase apps:android:sha:create`, and `google-services.json` is downloaded again if it changes.
- **Play Console link.** The owner creates the app entry with no store listing, release or review, and links the `pulse-nav` Cloud project under Release, App integrity, Play Integrity API.
- **Play Integrity settings for App Check (exclusively outside Google Play):**

| Setting | Value |
| --- | --- |
| PLAY_RECOGNIZED (app recognized by Play) | Not required |
| LICENSED (app licensed by Play) | Not required |
| Minimum device integrity level | Device integrity (MEETS_DEVICE_INTEGRITY) |
| Token TTL | Default |

- **APKs to publish.** Build with `flutter build apk --release --split-per-abi`. Publish `app-arm64-v8a-release.apk` for current phones and `app-armeabi-v7a-release.apk` for older phones.
- **Backup.** The owner backs up the keystore and `key.properties` outside the repository, for example in a password manager. Losing them means a new signing identity: a new SHA registration in Firebase and Play Integrity, and every existing install must be uninstalled before a build signed with the new key can be installed.
- **Enforcement.** Firebase AI Logic enforcement stays ON. Cloud Firestore and Remote Config App Check enforcement stay OFF for now, because the Security Rules already restrict each user to their own data. Enforcement for those two may be enabled later, once release builds pass Play Integrity.
- **Fallback if App Check rejects the token.** If Play does not know the package yet, upload the build to the internal testing track for the owner only, with no publishing, then retry.
- `pulsenav/README.md` (requirement 1.17) has these sections: the hybrid routing design with the diagram above, the routing decision table, how to register an App Check debug token step by step, how to read the Hybrid Routing Inspector and the `PulseNavHybrid` Logcat line (`adb logcat -s PulseNavHybrid`), the debug Inference_Mode override, the expected behavior table for a device without AICore support and a supported device, the `aiBackend` Gradle property (`googleAI` default, `vertexAI` for a temporary lab project), and the Firebase project switch steps (replace `google-services.json`, run `flutterfire configure`, register the App Check debug token, enable Firebase AI Logic with the Gemini Developer API).

#### Repository layout and public documentation

The workspace root (the folder that holds `.kiro/`, `firebase.json`, `firestore.rules`, `remoteconfig.template.json` and `pulsenav/`) is the root of the public GitHub repository. GitHub detects a license only at the repository root, so a `LICENSE` there is what fills the About section. Hackathon judges also read the root first.

- **Root files.** `LICENSE` (full Apache License 2.0 text, byte-identical to `pulsenav/LICENSE`, which stays), `README.md` (requirements 1.31 and 1.32), `.kiro/` (committed, not gitignored), the Firebase files and `pulsenav/`.
- **Root README outline.** (1) Title and value proposition. (2) Main features: Smart Glance (quick checks of clear printed text), Deep Verify (handwriting, small or dense print, multi-column pages), a "which to use" guidance line, slow Morse defaults, learning drills and the Morse cheat sheet, caregiver decks; no Spell mode while task 9.19 is parked. (3) Firebase AI Logic hybrid inference, with links to `HybridModelGateway.kt`, `HybridTactileExtractor.kt` and `OnDeviceAdmin.kt` under `pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/`, plus App Check, Remote Config, Firestore and Authentication. (4) Expected routing: on-device on phones with Gemini Nano via AICore, cloud fallback otherwise. (5) Repository layout. (6) Quick start that links to `pulsenav/README.md`. (7) Install the release APK, with a placeholder for the download URL and the device integrity requirement. (8) How Kiro was used: the spec in `.kiro/specs/pulsenav-tactile-reader`, property-based tests with kiri_check and Kotest, custom skills in `.kiro/skills`, the Firebase MCP server in `.kiro/settings/mcp.json`, sub-agents. (9) License line: Apache-2.0, bundled Plus Jakarta Sans under SIL OFL 1.1.
- **Rules.** The root README holds no API keys, debug tokens, passwords, personal data or third-party logos. It links to `pulsenav/README.md` for setup and does not copy those steps. `pulsenav/README.md` stays the full technical guide (sections listed above).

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
  static double effectiveInterLetterGap(AppRemoteConfig rc, TactilePreferences? prefs); // prefs value, else 6.0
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
  Future<String?> formatMessage({required String text, required String cloudModel, required String inferenceMode}); // tactile-keyboard spec; null for noResult
  Future<void> setGestureExclusionRects(List<Map<String, int>> rects); // tactile-keyboard spec; left, top, right, bottom
  Future<void> setVolumeKeysActive(bool active); // true only while Live Reader, Tactile Keyboard or its Show Screen is active
  Future<void> setKeepScreenOn(bool on);         // true while Live Reader is active (FLAG_KEEP_SCREEN_ON)
  Stream<VolumeKeyEvent> get volumeKeyEvents;    // {"type":"volumeKey","direction","repeatCount"?,"otherKeyDown"?}; malformed dropped
  Stream<TelemetryFrame> get telemetry;      // malformed events dropped
  Stream<OnDeviceModelEvent> get modelEvents;
  Stream<RouteEvent> get routeEvents;        // valid "route" events only
}
```

Command surface. The MethodChannel carries exactly the commands in requirements 1.7 to 1.11: `startCameraPipeline`, `stopCameraPipeline`, `pulseMorse`, `pulseRawWaveform`, `pulseAlignmentTick`, `stopHaptics`, `runSmartGlance`, `setReadingMode`, `setVolumeKeysActive`, `setKeepScreenOn`, `formatMessage` and `setGestureExclusionRects` (requirements 1.7 to 1.12 and 1.27; the last two are defined by the tactile-keyboard spec), plus the message commands and the `messagePosted`, `messageRemoved` and `listenerState` events of the incoming-message-reader spec (requirement 14), which lists them. Flutter calls `setVolumeKeysActive(true)` and `setKeepScreenOn(true)` only when Live Reader, the Message Reader screen, the Tactile Keyboard screen or its Show Screen becomes active, and `false` for both when it becomes inactive (Calibration never activates the volume keys, and only Live Reader starts Smart Glance or Deep Verify from a volume key). Kotlin stores the first value in `volumeKeysActive` and applies the second as `FLAG_KEEP_SCREEN_ON`. There is no separate AI configuration command. Flutter passes the resolved Remote Config values on each `runSmartGlance` call: `useCloudFallback` carries `enable_cloud_fallback`, `maxWords` carries `max_distilled_words`, `deepVerify` selects the Deep Verify path (default false), and the optional `cloudModel` and `inferenceMode` carry the model name and the resolved `ai_inference_mode`. When `deepVerify` is true, Flutter puts the resolved `deep_verify_model` in `cloudModel`, and Kotlin uses `PREFER_IN_CLOUD` regardless of `inferenceMode`. Because Flutter resolves them per request, a Remote Config change applies to the next request (requirement 5.5) with no extra message. When `cloudModel` is absent, Kotlin uses its compiled default for the path (`gemini-3.8-flash`, or `gemini-4-hydrogen` for Deep Verify), and when `inferenceMode` is absent it uses `PREFER_ON_DEVICE`. The SDK's routing picks on-device or cloud for each request, so no separate command is needed to choose a route.

The channel also carries `"volumeKey"` events (`{"type":"volumeKey","direction":"up"|"down","repeatCount":int?,"otherKeyDown":bool?}`, requirements 1.25 and 1.26), which `VolumeKeyEvent.tryParse` parses strictly and `TelemetryFrame.tryParse` ignores. The telemetry EventChannel carries three other event types, distinguished by a `type` key: `"frame"` (a TelemetryFrame), `"model"` (on-device model state: `checkStatus` result and download states `DownloadStarted`, `DownloadInProgress`, `DownloadCompleted`, `DownloadFailed`) and `"route"` (a RouteEvent, see Hybrid Routing). `TelemetryFrame.tryParse` only accepts `type == "frame"` events and returns `null` for anything else. `RouteEvent.tryParse` does the same for `"route"`.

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

Deep Verify (requirements 6.21 and 7.14) has two on-screen triggers in `Live_Reader_Screen` while Smart_Glance_Mode is active, kept for caregivers. A third trigger, Volume Down (requirement 7.27), works in Spell and Smart Glance mode alike and goes through the same `triggerDeepVerify()`:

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
        if (bridge.handleVolumeKey(keyCode, event)) true else super.onKeyDown(keyCode, event)
    override fun onKeyUp(keyCode: Int, event: KeyEvent): Boolean =
        if (bridge.handleVolumeKey(keyCode, event)) true else super.onKeyUp(keyCode, event)
    override fun onPause()  { bridge.shutdownHardware(); super.onPause() }   // vibrator.cancel(), unbind CameraX
    override fun onDestroy() { bridge.setKeepScreenOn(false); bridge.shutdownHardware(); super.onDestroy() }
}
```

Volume keys are consumed only when `bridge.volumeKeysActive` is true, and only Live Reader, Message Reader, Tactile Keyboard and its Show Screen set it (requirements 1.5, 1.6, 1.11). On key-down the bridge emits `{"type":"volumeKey","direction":"up"|"down","repeatCount":n,"otherKeyDown":b}` with no unit value; key-up is consumed without an event. What a press does is decided in Dart (Property 37), not in Kotlin. See "Deafblind Solo Controls" in the Architecture section.

```kotlin
// bridge/PulseNavBridge.kt
class PulseNavBridge(activity: ComponentActivity, messenger: BinaryMessenger) {
    fun handleVolumeKey(keyCode: Int, event: KeyEvent): Boolean   // true = consumed (only while volumeKeysActive)
    fun setKeepScreenOn(on: Boolean)                               // FLAG_KEEP_SCREEN_ON on the main thread
    fun shutdownHardware()
    val volumeKeysActive: Boolean
    // MethodChannel handler: startCameraPipeline, stopCameraPipeline, pulseMorse, pulseRawWaveform,
    // pulseAlignmentTick, stopHaptics, runSmartGlance, setReadingMode, setVolumeKeysActive, setKeepScreenOn,
    // formatMessage, setGestureExclusionRects (the last two are defined by the tactile-keyboard spec)
    // EventChannel stream handler: emits {"type":"frame",...} and {"type":"model",...}
}

object ArgValidator {
    sealed interface Result { data class Ok(val args: Map<String, Any?>) : Result; data class Invalid(val reason: String) : Result }
    fun pulseMorse(raw: Map<*, *>?): Result
    fun pulseRawWaveform(raw: Map<*, *>?): Result      // equal list lengths, non-negative timings, 0..255 amplitudes
    fun setReadingMode(raw: Map<*, *>?): Result        // "spell" | "glance"
    fun runSmartGlance(raw: Map<*, *>?): Result        // useCloudFallback (bool), maxWords (int), optional deepVerify (bool, absent means false), optional cloudModel (String), inferenceMode and inferenceModeOverride: absent, null or one of the 4 mode names
    fun setVolumeKeysActive(raw: Map<*, *>?): Result   // active (bool)
    fun setKeepScreenOn(raw: Map<*, *>?): Result       // on (bool)
    fun formatMessage(raw: Map<*, *>?): Result         // text (1 to 100 supported characters), cloudModel (String), inferenceMode (one of the 4 names); tactile-keyboard spec
    fun setGestureExclusionRects(raw: Map<*, *>?): Result // list of rects with integer left, top, right, bottom; tactile-keyboard spec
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
                            val escalationReason: EscalationReason,
                            val verifiedByOcr: Boolean = true)   // false only for an Unverified_Escalation result (requirement 6.72)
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
      int morseUnitMs = 250  (60..250)  // was 80; new users only, stored values are never changed
      double intraCharGapMultiplier = 1.0
      double interLetterGapMultiplier = 6.0  (3.0..6.0)  // was 3.0; new users only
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
- `inferenceSource` is an enum with `onDevice`, `inCloud`, `deepVerifyCloud` and `deterministicFallback`. `escalationReason` is an enum with `none`, `lowConfidence`, `handwriting`, `deepVerify`, `onDeviceError`, `quotaExceeded`, `offline` and `unverified`. `modelId` holds `gemini-4-hydrogen` (the configured `deep_verify_model`) for a `deepVerifyCloud` result.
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
| `morse_unit_ms` | int | 250 | any int; effective value clamped to `>= morse_min_perceptible_ms` and `<= 250` when used |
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
| `morse_unit_ms` | `250` |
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

### Property 23: Volume key unit stepping (retired)

Retired by task 9.18. Volume keys no longer change `morseUnitMs`, so `MorseUnit.step` and its property test are removed (requirements 1.5 and 1.6 were rewritten). The number stays unused so that Properties 24 to 39 keep their numbers. Property 37 covers the volume key press decision.

**Validates: Requirements 1.5, 1.6**

### Property 24: Command argument validation

*For any* argument map for `pulseMorse`, `pulseRawWaveform`, `setReadingMode`, `runSmartGlance`, `setVolumeKeysActive` or `setKeepScreenOn`, `ArgValidator` returns `Invalid` if a parameter is missing, has the wrong type, has a mode other than `spell`/`glance`, has `timings` and `amplitudes` of unequal length, has a `deepVerify` or `setVolumeKeysActive` `active` value that is present, non-null and not a bool, or has an `inferenceMode` or `inferenceModeOverride` that is present, non-null and not one of the four Inference_Mode names. It returns `Ok` otherwise (an absent `deepVerify` means false). A rejected call causes no vibration and no mode change.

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

### Property 35: OCR evidence and grounding

*For any* list of OCR tokens, `OcrEvidence.classify` returns EMPTY when no token has text, STRONG exactly when the token count with at least one letter or digit is at least `MIN_WORDS` and the mean confidence of those tokens is at least `MIN_MEAN_CONF`, and WEAK otherwise. *For any* OCR text, a distilled text built from one or more of its words (after the same normalization) is grounded, and appending a word that is not a substring of the normalized OCR text makes it ungrounded. *For any* OCR text, the distilled texts UNKNOWN, BLANK and NO TEXT, in any case, are never grounded.

**Validates: Requirements 6.61, 6.62, 6.63, 6.64**

### Property 36: Smart Glance gate decision

*For any* evidence value, grounding flag and Deep Verify availability flag, `SmartGlanceGate.decide` returns Deliver exactly when the evidence is STRONG and the result is grounded, returns EscalateDeepVerify when it does not return Deliver and Deep Verify is available, and returns Hint otherwise.

**Validates: Requirements 6.65, 6.66, 6.68**

### Property 37: Volume key press decision

*For any* direction, any `repeatCount` of 0 or greater, and any values of `otherKeyDown`, `playing` and `busy`, `VolumeKeyAction.decide` returns Ignore when `repeatCount` is greater than 0; otherwise Ignore when `otherKeyDown` is true; otherwise StopPlayback when `playing` is true; otherwise Busy when `busy` is true; otherwise SmartGlance for direction up and DeepVerify for direction down. The result is the same for the same inputs, and it never returns SmartGlance or DeepVerify when any of `repeatCount > 0`, `otherKeyDown`, `playing` or `busy` holds.

**Validates: Requirements 7.26, 7.27, 7.28, 7.29, 7.30**

### Property 38: New haptic builders are exact and distinct

*For any* call, `pressConfirm()` returns timings [40] and amplitudes [255], `busyBuzz()` returns [150] and [150], and `readyPattern()` returns [60, 80, 250] and [180, 0, 255], and a second call returns an equal value. *For any* pair taken from these three patterns together with every `activityStart(1..4)`, `resetSwipeBuzz()`, the error pattern, every `categoryPrefix` that has a pattern, `tryDeepVerifyHint()`, `uncertainPrefix()`, the alignment tick (20 ms at 60) and the lock snap (50 ms at 160), the two patterns are distinct: they differ in pulse count, or in some pulse or gap duration by at least 10 ms, or in some amplitude by at least 40.

**Validates: Requirements 2.35, 2.36, 2.37, 2.38, 2.39**

### Property 39: Playback gate delay

*For any* `pressAt`, any `resultAt` and any `minGapMs` of 0 or greater, `PlaybackGate.delayBeforePlayback` returns a Duration that is never negative; it returns zero when `resultAt - pressAt >= minGapMs`; otherwise it returns `minGapMs - (resultAt - pressAt)`, so that `resultAt` plus the returned delay is never earlier than `pressAt` plus `minGapMs`. With the default `minGapMs` of 500, a result that arrives 0 ms after the press waits 500 ms, one that arrives 200 ms after waits 300 ms, and one that arrives 500 ms or more after waits 0 ms.

**Validates: Requirements 7.35**

### Property 40: Declared color pairs meet their contrast minimum

*For any* palette in {Light, Dark, High-Contrast} and any declared text/fill pair of that palette (ink on each pastel field, inkSecondary on canvas and surface, textPrimary on canvas and surface, primary on canvas in High-Contrast, and the Dark equivalents), the WCAG contrast ratio is at least 4.5:1, and at least 14.8:1 for #FFD600 on #000000. The inkMuted on disabledFill pair is excluded only for a control that also has a non-color disabled cue, and every field of `AppColorPalette` is non-null in every palette.

**Validates: Requirements 2.3, 2.8, 2.9, 2.24, 10.3, 10.4, 10.5**

### Property 41: Chip style mapping is total and never color-only

*For any* route value, any double confidence (including NaN and values outside 0 to 1) and any lowConfidence flag, `chipStyleFor` returns a value without throwing; every chip in it has a non-empty label and an icon identifier; the route chip is mint for ON-DEVICE, whiteOutlined for CLOUD, periwinkle for DEEP VERIFY and amber for OFFLINE FALLBACK; the confidence chip is mint at 0.80 or more and whiteOutlined from 0.30 to below 0.80; and when lowConfidence is true or the clamped confidence is below 0.30 there is no confidence chip and `showLowConfidenceCallout` is true.

**Validates: Requirements 10.16, 10.17**

### Property 42: Progress segments partition the block

*For any* block size n of 1 or more and any index i from 0 to n-1, `progressSegments(n, i)` returns n segments in which the first i are done, the next one is current and the last n-1-i are upcoming, so the count of each state is exactly i, 1 and n-1-i.

**Validates: Requirements 10.19, 10.20**

### Property 43: Week track equals the distinct local weekdays of the current week

*For any* list of attempt timestamps and any current time, `WeekTrack.practicedDays` marks a weekday as practiced if and only if at least one timestamp, converted to local time, falls in the local calendar week (Monday to Sunday) that contains the current time and has that weekday; timestamps outside that week change nothing, and the same inputs give the same result.

**Validates: Requirements 10.25, 10.26**

### Property 44: Cheat sheet entries equal the codec table

*For any* query string, `MorseCheatSheet.entries()` contains exactly the characters supported by `MorseCodec`, each exactly once; the pattern of each entry equals `MorseCodec.toMorseString` of its character; the sections appear in the order Letters, Numbers, Symbols; and `MorseCheatSheet.filter(query)` returns exactly the entries whose character or symbol name contains the query, ignoring case, in the original order.

**Validates: Requirements 10.39, 10.40, 10.44, 10.47**

## Error Handling

| Area | Failure | Behavior |
|---|---|---|
| Channel bind (R1.2) | `bindChannels()` throws | `appStartupProvider` stays in `StartupState.bridgeUnavailable`. The initialization screen shows an on-screen message and Flutter plays an error pattern with `HapticFeedback` (the native bridge is not available for vibration). The camera route is not pushed. |
| Camera | Permission denied, camera busy | Kotlin completes `startCameraPipeline` with `false` within 5 s (a watchdog timer) and unbinds all use cases. |
| Invalid command args | Missing or mistyped argument | `PlatformException(code: 'invalid_arguments')`. No state change. |
| Volume key | Repeat while held, both keys down, press during playback, press during a running request | `VolumeKeyAction.decide` returns Ignore, Ignore, StopPlayback (`stopHaptics()` within 50 ms, no request) and Busy (`busyBuzz()` once, no request) respectively (requirements 7.28 to 7.30). |
| Volume key event | Malformed `volumeKey` event | Dropped in `VolumeKeyEvent.tryParse` (requirement 1.26). No haptic, no request. |
| Haptic hardware | Press confirmation, busy buzz or ready pattern when `hasVibrator()` is false | No-op as for any waveform. The press still starts its request, and the UI shows the busy state (requirement 2.20). |
| Keep screen on | `setKeepScreenOn` with a missing or non-bool `on` | `invalid_arguments`, no flag change. The flag is cleared in `onDestroy`. |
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
| Unverified Smart Glance result | Evidence not STRONG or the text is not grounded in the OCR text | The extractor runs Deep Verify on the full frame by itself and delivers it with `verifiedByOcr = false`, route `deepVerifyCloud` and reason `unverified`. The user feels the busy state and hears the uncertain prefix (requirements 6.65 to 6.67, 2.31 to 2.34). |
| Unverified result, Deep Verify unavailable or failed | Offline, quota block, cloud disabled, no App Check token, a failure, a timeout over 15000 ms or an unparseable response | No unverified text is delivered. The extractor returns `UNKNOWN`, confidence 0.0, and the low-confidence hint path applies (requirement 6.68). |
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
- Deafblind solo controls (task 9.18): Property 37, Property 38 and Property 39 (with a fake clock) as above; unit tests that new `TactilePreferences` default to 250 ms and 6.0, that a stored value (for example 80 ms and 3.0) survives `fromJson` and a save, and that a missing field gives 250 and 6.0; `remote_config_template_test.dart` with `morse_unit_ms` 250; `VolumeKeyEvent` parsing (valid, optional fields, wrong types, no `morseUnitMs`); provider and widget tests with a fake `NativeBridgeService` for Up, Down (identical `pressConfirm()`), a fast result held back to 500 ms after the press, press during playback (no gate), press while busy, ready pattern once, `setKeepScreenOn` follows the screen and Calibration never activates the volume keys; Kotlin `VolumeKeyMapperTest` and the `setKeepScreenOn` case in `ArgValidator` tests.

- Flat editorial redesign (task 9.20): Properties 40 to 44 (44 is the cheat sheet) as above (contrast, chip mapping, progress segments, week track); widget tests for NavigationBar labels at 360dp and 200 percent font scale, pill state words in Semantics, AI card chips, keypad hit areas, and "Copy code" with a fake clipboard and the "Code copied" announcement; golden tests are optional. The details are in "Flat Editorial Visual Design".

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
  core/            volume_key_action_test.dart (Property 37), morse_codec_test.dart, learning_metrics_test.dart, adaptive_deck_generator_test.dart, route_ring_buffer_test.dart, inference_override_resolver_test.dart, low_confidence_test.dart, ...
  datamodels/      roundtrip_and_tolerant_parse_test.dart, route_event_test.dart
  services/        document_paths_test.dart, remote_config_parse_test.dart, remote_config_template_test.dart, telemetry_parse_test.dart
  ui/              haptic_signatures_test.dart (includes Property 38), theme_tokens_test.dart, widget tests (including the low-confidence card)
  golden/          morse_parity.json
  support/         generators.dart
pulsenav/android/app/src/androidTest/kotlin/com/pulsenav/app/ai/HybridRoutingSmokeTest.kt
pulsenav/android/app/src/test/kotlin/com/pulsenav/app/
  haptics/MorseWaveformPropertyTest.kt, MorseParityTest.kt
  ai/ResponseParserPropertyTest.kt, EscalationPolicyPropertyTest.kt, RoutePolicyPropertyTest.kt, HybridTactileExtractorTest.kt, fakes/, DeterministicFallbackPropertyTest.kt, BackoffSchedulePropertyTest.kt
  bridge/ArgValidatorPropertyTest.kt, VolumeKeyMapperTest.kt (MorseUnitPropertyTest.kt removed with Property 23)
  vision/AlignmentStateMachinePropertyTest.kt, CropGeometryTest.kt
  ai/FailureReasonTest.kt, ThinkingPolicyTest.kt (purpose, model name, cache key with thinking variant)
  ai/OcrEvidenceGroundingPropertyTest.kt (Property 35), SmartGlanceGatePropertyTest.kt (Property 36), PromptBuilderTest.kt (prompt rules)
tools/eval/   evaluation harness script, README, labels example (photos folder gitignored, not shipped)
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
