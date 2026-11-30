# Design Document

## Overview

The Tactile Keyboard adds one new route, `Tactile_Keyboard_Screen`, and one follow-on route, `Show_Screen`, to the existing PulseNav app. A user opens it from a new card on the Tune tab (`CalibrationScreen`), which also loses its "Account" card so linking stays only on the Caregiver Decks screen (Main_Spec requirement 4.6, task 3.15).

On the keyboard screen the user explores and commits characters by touch, deletes or clears with a swipe or a two-finger tap, pages with the volume keys, and holds a finger down to send the accumulated raw text to the same Firebase AI Logic gateway the Main_Spec already uses for Smart Glance and Deep Verify. The Kotlin side adds one new request purpose, `FormatMessage`, and one new text-only prompt. The result comes back through a new MethodChannel command, `formatMessage`, is sanitized in Dart, and is shown for confirmation in Morse before the user opens `Show_Screen`, which displays the message in large text to a sighted person nearby and copies it to the clipboard.

Everything in this spec is new Dart and Kotlin code that sits next to the existing pipeline. No existing class is rewritten; `NativeBridgeService`, `PulseNavBridge`, `HybridTactileExtractor`, `MorseCodec` and `MorseHapticSignatures` gain new members but keep their existing behavior for Smart Glance, Deep Verify and the Live Reader unchanged.

### Key decisions

1. **One pure state machine, one pure buffer model.** `KeyboardMode` (Compose, Formatting, Review) and the `MessageBuffer` are modeled as plain Dart classes with no Flutter imports, the same pattern as `VolumeKeyAction` and `PlaybackGate`. The widget layer (`ThreeZoneMorseKeypad`-style raw pointer handling) only translates gestures into events for this state machine; it holds no business rules itself.
2. **Reuse, not a second pipeline.** `formatMessage` runs through the existing `HybridModelGateway`, `ModelCache`, `RoutePolicy`, `ThinkingPolicy` and `RouteLogFormatter`. The only Kotlin additions are a `FormatMessage` member on `RequestPurpose`, a `KeyboardPrompt` object (`ThinkingPolicy` needs no change), and a small `formatMessage` branch in `PulseNavBridge`/`ArgValidator`. This keeps App Check, redaction, retries and route-event shape identical to Smart Glance.
3. **Debounced paging mirrors Quick Scroll.** The 400 ms page-number debounce and the "stop haptics before playing the next cue" rule are the same shape as the Main_Spec's volume-key handling, so the design reuses an injectable-clock timer rather than inventing a new concurrency model.
4. **Delete-swipe edge conflict is solved with gesture exclusion plus a semantics fallback, not gesture suppression.** See "Gesture Recognizer Design" below for the chosen mechanism and its documented 200dp-per-edge limit.
5. **No new Remote Config key, no Firestore writes.** The Message_Buffer and Formatted_Message live only in the screen's own Riverpod state and are discarded on close, matching the privacy decision in requirements.md.

## Architecture

### Component overview

```mermaid
graph LR
    subgraph Dart
        CAL["CalibrationScreen (Tune tab)<br/>Tactile keyboard card"]
        TKS["TactileKeyboardScreen"]
        KBP["KeyboardNotifier<br/>(KeyboardMode state machine)"]
        PAGER["KeyboardPager (pure)"]
        BUF["MessageBuffer (pure)"]
        SAN["FormatSanitizer (pure)"]
        CUES["KeyboardHapticSignatures (pure)"]
        NBS["NativeBridgeService.formatMessage"]
        SHOW["ShowScreen"]
    end
    subgraph Kotlin
        BRIDGE["PulseNavBridge.onMethodCall('formatMessage')"]
        AV["ArgValidator.formatMessage"]
        AI["HybridAiDelegate / AiDelegate"]
        EXT["HybridTactileExtractor.extract(purpose=FormatMessage)"]
        GW["HybridModelGateway (shared)"]
    end

    CAL -- "push route" --> TKS
    TKS --> KBP
    KBP --> PAGER
    KBP --> BUF
    KBP --> CUES
    KBP -- "long press >= 800ms" --> NBS
    NBS --> BRIDGE
    BRIDGE --> AV
    AV --> AI
    AI --> EXT
    EXT --> GW
    GW -- "ExtractionResult text" --> EXT
    EXT -- "raw text or noResult" --> AI
    AI -- "method result" --> BRIDGE
    BRIDGE -- "formatMessage reply" --> NBS
    NBS --> KBP
    KBP --> SAN
    SAN -- "Formatted_Message" --> KBP
    KBP -- "Review confirmed" --> SHOW
```

### Request sequence

```mermaid
sequenceDiagram
    participant U as User
    participant TKS as TactileKeyboardScreen
    participant KN as KeyboardNotifier
    participant NBS as NativeBridgeService
    participant BR as PulseNavBridge (Kotlin)
    participant EX as HybridTactileExtractor
    participant GW as HybridModelGateway

    U->>TKS: hold finger 800 ms (Compose, buffer non-empty)
    TKS->>KN: onLongPressAccepted()
    KN->>KN: stopHaptics(); mode = Formatting
    KN->>NBS: formatMessage(text, cloudFallbackModel, inferenceMode)
    NBS->>BR: invokeMethod("formatMessage", args)
    BR->>BR: ArgValidator.formatMessage(args)
    alt invalid
        BR-->>NBS: PlatformException(invalid_arguments)
        NBS-->>KN: throws InvalidArgumentsException
    else valid
        BR->>EX: extract(purpose=FormatMessage, text, mode)
        EX->>GW: generate(model, mode, FormatMessage, prompt)
        GW-->>EX: GatewayResponse(json, route)
        EX-->>BR: raw text or "no formatted text available"
        BR-->>NBS: {status, text?, route fields}
        NBS-->>KN: raw text or noResult
    end
    KN->>KN: FormatSanitizer.sanitize(raw) or raw buffer fallback
    KN->>KN: mode = Review
    KN->>TKS: Formatted_Message, route chip, cues
```

### Screen navigation

```mermaid
stateDiagram-v2
    [*] --> CalibrationScreen
    CalibrationScreen --> TactileKeyboardScreen: press "Open tactile keyboard"
    TactileKeyboardScreen --> CalibrationScreen: Back_Control or system back
    TactileKeyboardScreen --> ShowScreen: confirm in Review (double tap)
    ShowScreen --> TactileKeyboardScreen: Done_Control or system back (buffer cleared, page 1, Compose)
```

## Components and Interfaces

### `core/keyboard_character_list.dart` (pure)

```dart
/// The 41 supported characters in fixed order (requirement 2.1).
abstract final class KeyboardCharacterList {
  static const List<String> characters = [
    'A','B','C', /* ... */ 'Z',
    '0','1', /* ... */ '9',
    '.', ',', '?', '/', '-',
  ]; // length 41, built from MorseCodec.table keys in this fixed order
}
```

`characters` is built once from `MorseCodec.table` keys reordered to the fixed A-Z, 0-9, `. , ? / -` sequence, so a codec addition cannot silently desync the keyboard from the Morse table (it would fail a length assertion in a debug build instead).

### `core/keyboard_pager.dart` (pure)

```dart
/// One 2x2 page: top-left, top-right, bottom-left, bottom-right. '' means empty.
class KeyboardPage {
  const KeyboardPage(this.topLeft, this.topRight, this.bottomLeft, this.bottomRight);
  final String topLeft, topRight, bottomLeft, bottomRight;
  List<String> get quadrants => [topLeft, topRight, bottomLeft, bottomRight];
}

enum PageStepResult { changed, limit }

abstract final class KeyboardPager {
  static const int firstPage = 1;
  static const int lastPage = 11;

  /// Null outside [firstPage, lastPage] (requirement 2.8).
  static KeyboardPage? pageAt(int page);

  /// (nextPage, PageStepResult). At page 11, stays at 11 and returns limit.
  static (int, PageStepResult) next(int page);

  /// (nextPage, PageStepResult). At page 1, stays at 1 and returns limit.
  static (int, PageStepResult) previous(int page);
}
```

`pageAt` slices `KeyboardCharacterList.characters` into chunks of 4 (`chunk = characters.sublist((page-1)*4, min(page*4, 41))`), pads a short chunk (page 11) with `''`, and returns `null` outside range. `next`/`previous` only do bounds arithmetic; they never touch Quadrant characters, so they stay trivial to keep correct as the invariant property target (Property 2).

### `core/keyboard_volume_action.dart` (pure)

```dart
enum KeyboardVolumeActionKind { pageNext, pagePrevious, ignore }

abstract final class KeyboardVolumeAction {
  /// Checks in this order: repeat, otherKeyDown, mode != Compose, direction
  /// (requirement 4.4). Mirrors VolumeKeyAction.decide's shape exactly.
  static KeyboardVolumeActionKind decide({
    required VolumeKeyDirection direction,
    required int repeatCount,
    required bool otherKeyDown,
    required KeyboardMode mode,
  });
}
```

### `core/message_buffer.dart` (pure)

```dart
/// Immutable; every mutator returns a new value (requirement 6.8).
class MessageBuffer {
  const MessageBuffer._(this._chars);
  const MessageBuffer.empty() : this._(const []);
  final List<String> _chars;

  static const int maxLength = 100;

  String get text => _chars.join();
  int get length => _chars.length;
  bool get isEmpty => _chars.isEmpty;
  bool get isFull => _chars.length >= maxLength;

  /// Unchanged (same instance semantics) when already full (requirement 6.6).
  MessageBuffer commit(String char);

  /// Unchanged when empty (requirement 7.2).
  MessageBuffer deleteLast();

  /// Unchanged (same empty state) when already empty (requirement 7.9).
  MessageBuffer clear();
}
```

Keeping `MessageBuffer` as a pure, gesture-free data type lets Properties 5 to 8 below test the buffer rules directly, independent of pointer-event timing, which is covered separately by widget tests.

### `core/format_sanitizer.dart` (pure)

```dart
/// Null means unusable (requirement 9.7).
abstract final class FormatSanitizer {
  static String? sanitize(String raw);
}
```

Implements the six ordered steps of requirement 9.6: uppercase, drop characters that are not in `KeyboardCharacterList.characters` or a space, collapse space runs, trim, truncate to 120, trim again; returns `null` if the result is empty.

### `core/keyboard_mode.dart` and `providers/keyboard_provider.dart`

```dart
enum KeyboardMode { compose, formatting, review }

/// Pure event set the notifier reduces. Kept separate from the Riverpod
/// notifier so the reducer itself is unit-testable with no ProviderContainer.
sealed class KeyboardEvent {
  const KeyboardEvent();
}
class ExploreTap extends KeyboardEvent { final int quadrant; }
class CommitTap extends KeyboardEvent { final int quadrant; }
class EmptyQuadrantTap extends KeyboardEvent {}
class DeleteSwipe extends KeyboardEvent {}
class ClearTwoFingerTap extends KeyboardEvent {}
class LongPressAccepted extends KeyboardEvent {}
class VolumeKeyAccepted extends KeyboardEvent { final KeyboardVolumeActionKind kind; }
class FormatSucceeded extends KeyboardEvent { final String sanitized; final RouteKind route; }
class FormatFailedOrOffline extends KeyboardEvent {}
class ReviewConfirm extends KeyboardEvent {}
class ReviewDiscard extends KeyboardEvent {}
class ReviewReplayTap extends KeyboardEvent {}
```

`KeyboardReducer.reduce(KeyboardState state, KeyboardEvent event) -> KeyboardTransition` is a pure function (no bridge calls) returning `(KeyboardState, List<KeyboardEffect>)`, where `KeyboardEffect` is a small sealed type (`PlayCue`, `StopHaptics`, `StartFormatRequest`, `PulseMorse`, `Announce`, `OpenShowScreen`, `CloseShowScreen`). `KeyboardNotifier` (a Riverpod `Notifier<KeyboardState>`) is the only class that turns effects into bridge calls; this is the same split `AiReaderNotifier` already uses between `VolumeKeyAction.decide` (pure) and its own bridge calls.

**Explicit transition table** (requirement coverage noted inline):

| From mode | Event | To mode | Guard | Effects |
|---|---|---|---|---|
| Compose | `ExploreTap` | Compose | quadrant non-empty, no pending second tap | stop any playback, pulse Morse of that character (6.1) |
| Compose | `CommitTap` | Compose | quadrant non-empty | append to buffer or play limit cue if full (6.2, 6.6) |
| Compose | `EmptyQuadrantTap` | Compose | - | play empty cue (6.5) |
| Compose | `DeleteSwipe` | Compose | - | delete last or empty cue (7.1, 7.2) |
| Compose | `ClearTwoFingerTap` | Compose | - | clear or empty cue (7.3, 7.4) |
| Compose | `VolumeKeyAccepted(pageNext\|pagePrevious)` | Compose | - | stop haptics, change page or play limit cue, (re)start debounce (4.5-4.9) |
| Compose | `LongPressAccepted` | Formatting | buffer non-empty | stop haptics, start exactly one Format_Request (8.1) |
| Compose | `LongPressAccepted` | Compose | buffer empty | play empty cue, no request (9.13) |
| Formatting | any tap/swipe/double-tap/long-press/volume-key(repeat 0) | Formatting | - | busyBuzz once, no state change; a volume key counts only with repeatCount 0 and otherKeyDown false, handled in `_onVolumeKey` before `KeyboardVolumeAction.decide`; volume key with repeatCount > 0 plays nothing (9.3, 9.4) |
| Formatting | `FormatSucceeded` | Review | - | set Formatted_Message, route chip, formattedReady cue, then Morse after one inter-letter gap (9.9) |
| Formatting | `FormatFailedOrOffline` | Review | - | set Formatted_Message = raw buffer text, route chip "raw", offlineFallback cue (9.10, 9.11) |
| Review | `ReviewConfirm` | Review (Show_Screen opens) | - | sentShown cue once, open Show_Screen (10.1, 11.13) |
| Review | `ReviewDiscard` | Compose | - | deleted cue, buffer unchanged (10.2) |
| Review | `ReviewReplayTap` | Review | no playback running | pulse Formatted_Message again (10.4) |
| Review | volume key / two-finger tap / swipe right or vertical | Review | - | Ignore: no cue, no state change (10.5) |
| Review | long press | Destination_Mode | - | enter Destination_Mode (10.5; requirement 9 of the incoming-message-reader spec) |
| any | screen closed | Compose (fresh) | - | cancel in-flight request, discard buffer and message (14.3) |

This table is the single source of truth the widget layer and the Kotlin bridge calls are built from; it is also what Property 12 (state-machine invariants) below checks computationally rather than by enumeration.

### Dart/Kotlin bridge: `formatMessage`

`NativeBridgeService` gains:

```dart
/// Throws InvalidArgumentsException for bad args (ArgValidator rejects
/// them before any model call). On success returns the raw model text or
/// null when the extractor reports "no formatted text available" — this is
/// a normal outcome, not an exception (requirement 8.15).
Future<String?> formatMessage({
  required String text,
  required String cloudModel,
  required String inferenceMode,
}) async {
  final result = await _invoke<Map<Object?, Object?>>('formatMessage', {
    'text': text,
    'cloudModel': cloudModel,
    'inferenceMode': inferenceMode,
  });
  if (result == null) {
    throw const NativeBridgeUnavailableException('formatMessage returned no result');
  }
  final status = result['status'];
  if (status == 'ok') return result['text'] as String?;
  return null; // status == 'noResult'
}
```

Reply shape on the Kotlin side: `{"status": "ok", "text": String}` or `{"status": "noResult"}`. No route fields travel in the method reply; the route event (same shape as Smart Glance's, with `purpose = "formatMessage"`, requirement 8.11) is emitted separately on the existing telemetry EventChannel, exactly like every other Hybrid_Extractor request, so `routing_inspector_provider.dart` keeps working unmodified and the keyboard screen's route chip (requirement 3.11) is driven by that same `routeEvents` stream filtered to the most recent event after a `formatMessage` call.

### Kotlin additions

```kotlin
// ai/HybridModelGateway.kt — add one enum member, no signature change
enum class RequestPurpose { SmartGlance, DeepVerify, FormatMessage }
```

```kotlin
// ai/ThinkingPolicy.kt: NO change. FormatMessage adds no branch.
fun forRequest(purpose: RequestPurpose, modelName: String): ThinkingSpec = when {
    purpose == RequestPurpose.DeepVerify -> ThinkingSpec(Budget(DEEP_VERIFY_BUDGET), DEEP_VERIFY_MAX_OUTPUT_TOKENS)
    modelName.contains(FLASH_LITE_MARKER) -> ThinkingSpec(Level(MINIMAL), SMART_GLANCE_MAX_OUTPUT_TOKENS)
    else -> ThinkingSpec(Budget(SMART_GLANCE_BUDGET), SMART_GLANCE_MAX_OUTPUT_TOKENS)
}
// FormatMessage falls through to the same per-model Smart Glance mapping
// (requirement 8.4, Main_Spec 6.56 to 6.60):
//   - flash-lite model names: thinking level MINIMAL, 256 output tokens
//   - other models: thinking budget 0, 256 output tokens
// A fixed budget of 0 for FormatMessage is NOT used: the Remote Config model
// gemini-3.5-flash-lite rejects thinkingBudget 0 with HTTP 400 (main-spec task 9.16).
// The existing invalid-argument retry without a thinking config
// (Main_Spec 6.59 and 6.60, generateWithThinkingRetry) also applies to FormatMessage.
```

The `ModelCache` key already includes the request purpose, so `FormatMessage` gets its own cached model and no cache change is needed.

```kotlin
// ai/KeyboardPrompt.kt (new, next to PromptBuilder.kt)
object KeyboardPrompt {
    const val MAX_INPUT_CHARS = 100
    const val MAX_OUTPUT_CHARS = 120

    fun build(rawText: String): String = buildString {
        append("You restore spaces and punctuation to a spaceless message a ")
        append("Deafblind user typed letter by letter on a Morse keyboard.\n")
        append("Rules:\n")
        append("1. Add spaces and punctuation where they clearly belong, and fix small typos.\n")
        append("2. Never add a new word or change the meaning.\n")
        append("3. Output plain uppercase text using only these characters: ")
        append("A-Z, 0-9, period, comma, question mark, slash, hyphen, and space.\n")
        append("4. Output at most $MAX_OUTPUT_CHARS characters, with no quotes and no explanation.\n")
        append("Spaceless text:\n\"\"\"\n")
        append(rawText.take(MAX_INPUT_CHARS))
        append("\n\"\"\"\n")
        append("Reply with the restored text only.")
    }
}
```

This is a plain-text prompt (no JSON schema, unlike Smart Glance), because the `formatMessage` reply is the raw string itself, not a parsed object — requirement 8.15 ("Native_Bridge_Service completes the Future with the raw model output text") says the sanitizing happens in Dart, not in Kotlin. `HybridTactileExtractor` therefore needs a text-only extraction path alongside the existing `extract(image, ocr, opts)`:

```kotlin
// ai/HybridTactileExtractor.kt — new method, reusing attempt()/generateWithThinkingRetry()
// and the existing preflight/clamp/route-event machinery. No image, no JSON parsing.
suspend fun formatMessage(rawText: String, cloudModel: String, mode: InferenceModeName): FormatResult {
    // same preflight(mode, status, online) check as extract() (requirements 8.9, 8.10 and 9.10)
    // same attempt()/generateWithThinkingRetry() call with purpose = RequestPurpose.FormatMessage,
    //   prompt = KeyboardPrompt.build(rawText), image = null, limit = CLOUD_LIMIT_MS (10000)
    // on success: FormatResult.Ok(response.json ?: "")
    // on failure/timeout/offline-skip: FormatResult.NoResult
    // exactly one route event + one PulseNavHybrid log line per call, same as extract()
}

sealed interface FormatResult {
    data class Ok(val text: String) : FormatResult
    object NoResult : FormatResult
}
```

`formatMessage` does not call `ResponseParser` (that parser expects the Smart Glance/Deep Verify JSON schema); it passes the model's raw text straight through, matching requirement 8.15. It does reuse `preflight`, `clampMode`, `attempt`, `generateWithThinkingRetry`, `RouteEvent`, and `RouteLogFormatter.format`/`formatFailure`, so offline pre-flight (9.10), `ONLY_ON_DEVICE` with cloud fallback disabled (8.5, 8.10), the cloud 10000 ms limit with on-device fallback (8.9) plus the existing 400/800 ms BUSY retry schedule, the thinking configuration (8.4) and the no-text-in-logs rule (8.12) all come from code already covered by the Main_Spec's Kotlin tests. The app-side 12000 ms deadline of requirement 9.11 is enforced in Dart around the whole `formatMessage` call (`Future.timeout` wrapping `NativeBridgeService.formatMessage`), 2000 ms above the Kotlin-side 10000 ms cloud limit so a slow cloud failure always surfaces as "no result" before Dart's own deadline fires.

```kotlin
// bridge/ArgValidator.kt — one new function, same shape as runSmartGlance/pulseMorse
fun formatMessage(raw: Map<*, *>?): Result {
    if (raw == null) return invalid("arguments missing")
    val text = raw["text"] as? String ?: return invalid("text must be a String")
    if (text.isEmpty() || text.length > 100) return invalid("text must be 1 to 100 characters")
    if (text.any { it !in KeyboardCharacterSet.chars }) return invalid("text has an unsupported character")
    val cloudModel = raw["cloudModel"] as? String ?: return invalid("cloudModel must be a String")
    val mode = raw["inferenceMode"] as? String
    if (mode == null || mode !in INFERENCE_MODES) return invalid("inferenceMode must be one of $INFERENCE_MODES")
    return Result.Ok(mapOf("text" to text, "cloudModel" to cloudModel, "inferenceMode" to mode))
}
```

`KeyboardCharacterSet.chars` in Kotlin is the same 41-character set as `MorseWaveform`'s `TABLE` keys plus the fixed symbol set, kept as one small shared `Set<Char>` constant so Dart's `KeyboardCharacterList` and Kotlin's validator cannot drift (both are generated from the same literal list during development and asserted equal in a JVM test, the same discipline `MorseWaveform` already follows against `MorseCodec`).

`PulseNavBridge.dispatch` gets one new branch:

```kotlin
"formatMessage" -> withValid(ArgValidator.formatMessage(raw), reply) { args ->
    scope.launch {
        try {
            when (val r = ai.formatMessage(args["text"] as String, args["cloudModel"] as String, args["inferenceMode"] as String)) {
                is FormatResult.Ok -> reply.success(mapOf("status" to "ok", "text" to r.text))
                is FormatResult.NoResult -> reply.success(mapOf("status" to "noResult"))
            }
        } catch (e: kotlinx.coroutines.CancellationException) {
            reply.error("internal_error", "cancelled", null)
            throw e
        } catch (e: Exception) {
            reply.error("internal_error", e.message, null)
        }
    }
}
```

`AiDelegate` gains `suspend fun formatMessage(text: String, cloudModel: String, inferenceMode: String): FormatResult`, implemented by `HybridAiDelegate` delegating to the new `HybridTactileExtractor.formatMessage`, and by `NoOpAiDelegate` returning `FormatResult.NoResult`.

### Calibration_Screen change

`CalibrationScreen` drops the `EditorialCard` that wraps the "Account" heading and `AccountLinkingEntry` (lines building that card in the current file) and inserts a new `EditorialCard` directly below the Inter-letter gap slider and above the debug inference override card:

```dart
EditorialCard(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(header: true, child: Text('Tactile keyboard', style: AppTypography.cardTitle...)),
      const SizedBox(height: AppSpacing.xs),
      SizedBox(
        width: double.infinity,
        child: PillButton(
          label: 'Open tactile keyboard',
          edgeAction: true,
          fullWidth: true,
          onPressedHaptic: () => ref.read(tactileFeedbackProvider).tactileConfirm(),
          onPressed: _openKeyboardDebounced,
        ),
      ),
    ],
  ),
),
```

`_openKeyboardDebounced` guards requirement 1.4 (no second push within 500 ms) the same way `AiReaderNotifier._runGlance` guards `busy`: a `DateTime? _lastOpenAt` compared with an injected clock, cleared when the pushed route pops.

### Gesture Recognizer Design

The keyboard reuses the `ThreeZoneMorseKeypad` approach: a `Listener` with raw `onPointerDown/Move/Up/Cancel` callbacks, not `GestureDetector`, because the single/double-tap distinction, the swipe, the long-press, and the two-finger tap all need to share one pointer-tracking state machine with precise timing, which `GestureDetector`'s built-in recognizers do not expose jointly.

```dart
// ui/widgets/tactile_keyboard_surface.dart — gesture layer only, no business rules
class _PointerTrack {
  final int quadrant;        // 0..3, or -1 if outside any quadrant (e.g. delete swipe start)
  final Offset start;
  final DateTime downAt;
  bool movedBeyondSlop = false;
  bool swiped = false;
}
```

Recognized gestures, all derived from one or two simultaneous `_PointerTrack`s:

| Gesture | Rule | Disambiguation |
|---|---|---|
| Single tap (explore) | down and up within 800 ms, moved at most 18dp, no second same-quadrant tap starts within 300 ms | a 300 ms `Timer` started on lift; firing it (unopposed) reports explore |
| Double tap (commit) | second down on the **same** quadrant starts within 300 ms of the first's lift | cancels the pending explore timer; a different quadrant restarts tracking as a new first tap (6.3) |
| Delete swipe | one finger, horizontal travel ≥ 64dp leftward, `|dx| >= 2 * |dy|` at the moment 64dp is reached | checked continuously in `onPointerMove`, same slop math as `ThreeZoneMorseKeypad`'s `_onMove`; once `swiped` is set, the track reports no further gesture (7.5) |
| Two-finger tap (clear) | second pointer's down is within 150 ms of the first's down; both lift within 300 ms of the first's down; neither moves more than 18dp | tracked with a 2-entry `Map<int, _PointerTrack>`; a third simultaneous pointer aborts the clear candidate |
| Long press (format) | one finger down ≥ 800 ms, moved at most 18dp, no second finger | a `Timer(800ms)` armed on down and cancelled on move-beyond-slop, lift, or a second pointer; firing it while the finger is still down reports the long press (8.1); an early lift, move or second finger leaves the touch to the other gestures (8.14) |

Each recognized gesture produces exactly one `KeyboardEvent` fed to `KeyboardReducer.reduce`; a touch that is claimed by one gesture (delete swipe, two-finger tap, long press) is marked consumed and produces no other event, which is how the exclusivity rules of requirements 7.5, 8.14 and 9.14 are satisfied structurally rather than by extra bookkeeping.

**Why this avoids conflicts with the existing `ThreeZoneMorseKeypad`-style controls:** the keyboard surface is its own widget subtree (the four Quadrants), entirely separate from the Back_Control and header, so there is no shared hit-test region, and its `Listener` uses `HitTestBehavior.opaque` exactly like the keypad, so no gesture leaks to a sibling.

**Open Design Risk resolution — system back gesture on screen edges (requirement 7.7, 7.8).**

The chosen mechanism is Android's `View.setSystemGestureExclusionRects()` (API 29+, available back to the app's `minSdk = 26` through `ViewCompat` as a no-op on older versions), called from the native side on the Flutter-rendered view:

- `MainActivity` (or a small helper invoked from `BridgeFactory`) listens for a new bridge command `setGestureExclusionRects(rects: List<Map<String,Int>>)` that `TactileKeyboardScreen` calls once after its first layout and again on every `onLayout`/orientation change, passing the screen-space rectangles of the left and right 40dp edge strips that overlap the Quadrants (the delete swipe's recognized start zone, requirement 7.7's "within 40dp of the left or right screen edge").
- Kotlin stores the rects and calls `flutterView.setSystemGestureExclusionRects(rects)` (via `ViewCompat.setSystemGestureExclusionRects`) on the main thread inside `ArgValidator`-checked bounds.
- **Documented limit:** Android caps the vertical extent of exclusion rects the system honors at 200dp per edge ([Android gesture navigation guide](https://developer.android.com/develop/ui/views/touch-and-input/gestures/gesturenav); the 200dp cap is independently documented in community references such as a [Stack Overflow answer](https://stackoverflow.com/posts/75851142/revisions)). Content was rephrased for compliance with licensing restrictions. Because the Quadrants occupy at least 65% of a typical phone's screen height (requirement 3.9's "at least 50 percent of the screen height", and requirement 3.2's status header of at most 35 percent), the exclusion rects for a single Quadrant pair can exceed 200dp on a tall screen, so the mechanism is a strong mitigation, not a guarantee on every device and orientation.
- **Fallback for the cases the exclusion misses:** requirement 7.8's semantics actions ("Delete last character", "Clear message") are always present regardless of whether the exclusion rects are honored, so a user who finds the system back gesture firing near an edge has an exact alternative that needs no swipe at all. This is the documented limit's mitigation, not a second attempt at the same gesture.
- The command fails soft: if `setGestureExclusionRects` is unavailable (`MissingPluginException`) or throws, `TactileKeyboardScreen` logs in debug mode and continues; the delete swipe itself is unaffected (it is recognized by Flutter's own pointer events regardless of whether the system back gesture also fires on the same touch — the two can coexist, and in the worst case the user sees the system back animate and must use the semantics action instead).

### Volume Key Handling

`TactileKeyboardScreen` subscribes to the same `NativeBridgeService.volumeKeyEvents` stream `LiveReaderScreen` and `AiReaderNotifier` already use, and calls `setVolumeKeysActive(true)`/`(false)` on show/hide exactly as `LiveReaderScreen` does — this is the Main_Spec 1.11 exception this spec's Change-Needed note calls for (the main spec's design.md sentence "only Live Reader sets it" needs the same edit). No Kotlin change is needed: `PulseNavBridge.handleVolumeKey` already emits an event for any active listener regardless of which Dart screen asked for it.

```dart
void _onVolumeKey(VolumeKeyEvent e) {
  final state = ref.read(keyboardProvider);
  final notifier = ref.read(keyboardProvider.notifier);

  // Requirement 4 criterion 13: the Show_Screen ignores volume keys.
  if (state.showScreenOpen) return;

  // Requirement 9 criterion 3: in Formatting, a first press (repeatCount 0,
  // no other key down) plays busyBuzz() once and changes nothing. This runs
  // before decide() because it takes precedence over decide()'s Ignore result.
  if (state.mode == KeyboardMode.formatting &&
      e.repeatCount == 0 &&
      !e.otherKeyDown) {
    notifier.onBusyInput(); // plays busyBuzz(); no state change, no request
    return;
  }

  final kind = KeyboardVolumeAction.decide(
    direction: e.direction,
    repeatCount: e.repeatCount,
    otherKeyDown: e.otherKeyDown,
    mode: state.mode,
  );
  // Ignore in Compose or Review plays nothing (requirement 4 criterion 10).
  // Ignore in Formatting with repeatCount > 0 or otherKeyDown plays nothing
  // (requirement 9 criterion 4).
  if (kind == KeyboardVolumeActionKind.ignore) return;
  notifier.onVolumeKeyAccepted(kind);
}
```

`KeyboardVolumeAction.decide` stays pure and unchanged. Its decision order (repeatCount, otherKeyDown, mode, then direction) is Property 3, and it never returns a busy-buzz result. The Formatting busy-buzz rule lives in the notifier layer, in front of `decide`, because `decide` can only return PageNext, PagePrevious or Ignore. A Formatting event with repeatCount 0 and otherKeyDown false would otherwise reach `decide` and be dropped as Ignore, which would lose requirement 9 criterion 3. `onBusyInput()` is the same method the touch inputs use in Formatting, so every Formatting input plays the same `busyBuzz()` once.

The Show_Screen check comes first. While the Show_Screen is shown (`showScreenOpen` is true), every volume key event is dropped: no page change, no cue, no buffer or Formatted_Message change (requirement 4 criterion 13). The Tactile_Keyboard_Screen keeps `setVolumeKeysActive(true)` while the Show_Screen is on top, so the keys stay consumed and the system volume popup stays hidden (requirement 4 criterion 12).

**The Live Reader does not react to these events.** `PrimaryNavigationShell` builds only the selected destination. While the Tune tab is shown, the Live Reader screen is disposed, and `LiveReaderScreen._deactivate` has cancelled its `volumeKeyEvents` subscription. The Tactile_Keyboard_Screen is pushed on top of the Tune tab, so its subscription is the only live one and no event can start Smart Glance or Deep Verify (requirement 4 criterion 3). The widget test below checks this.

`KeyboardNotifier.onVolumeKeyAccepted` applies `KeyboardPager.next`/`previous`, calls `stopHaptics()` before any cue (requirement 4.9), plays `scrollTick()` or `limitPulse()`, and (re)starts the debounce timer:

```dart
// providers/keyboard_provider.dart
Timer? _pageNumberTimer;
DateTime? _lastAcceptedPressAt;

void _restartDebounce(int debounceMs) {
  _pageNumberTimer?.cancel();
  _lastAcceptedPressAt = ref.read(keyboardClockProvider)();
  _pageNumberTimer = Timer(Duration(milliseconds: debounceMs), _playPageNumber);
}
```

`keyboardClockProvider` and a `keyboardTimerFactoryProvider` (returning a `Timer Function(Duration, void Function())`, overridden with a `FakeTimer` in tests) are injectable exactly like `aiReaderClockProvider`/`aiReaderSleepProvider`, so Property 4 (idempotent playback) and the cancellation rules of requirement 5.6 can be tested without real delays.

### `Keyboard_Pager`, `Format_Sanitizer`, Haptic Cue Builders — pure function summary

All three are implemented as documented above with no Flutter or platform imports, following the `MorseHapticSignatures`/`PlaybackGate`/`VolumeKeyAction` convention already in the codebase: construct with simple value types, equality-comparable output, and no hidden state. `KeyboardHapticSignatures` (new file, `lib/ui/keyboard_haptic_signatures.dart`) adds the ten builders of requirement 12 following `HapticWaveform`'s exact shape:

```dart
abstract final class KeyboardHapticSignatures {
  static HapticWaveform pageNumberReady() => HapticWaveform(const [200, 100, 80], const [200, 0, 200]);
  static HapticWaveform scrollTick() => HapticWaveform(const [30], const [120]);
  static HapticWaveform limitPulse() => HapticWaveform(const [400], const [255]);
  static HapticWaveform committed() => HapticWaveform(const [25, 40, 25], const [255, 0, 255]);
  static HapticWaveform deleted() => HapticWaveform(const [250], const [100]);
  static HapticWaveform cleared() => HapticWaveform(const [80, 60, 80, 60, 80], const [255, 0, 180, 0, 100]);
  static HapticWaveform formattedReady() => HapticWaveform(const [120, 80, 300], const [150, 0, 255]);
  static HapticWaveform sentShown() => HapticWaveform(const [40, 40, 40, 40, 40, 40, 200], const [200, 0, 200, 0, 200, 0, 255]);
  static HapticWaveform offlineFallback() => HapticWaveform(const [120, 200, 120, 200, 120], const [120, 0, 120, 0, 120]);
  static HapticWaveform emptyBuffer() => HapticWaveform(const [90], const [60]);
}
```

### Show_Screen auto-fit text algorithm

```dart
/// Pure: given the text, the available box and a font family/weight, returns
/// the largest size in [48, 200] at which the text fits without clipping, or
/// 48 with needsScroll = true when even 48 does not fit (requirement 11.2, 11.3).
({double fontSize, bool needsScroll}) fitShowScreenText({
  required String text,
  required Size box,
  required TextStyle baseStyle,
}) {
  // Binary search over integer sp in [48, 200]: at each candidate size, lay
  // out the text with a TextPainter constrained to box.width and check
  // whether the laid-out height fits box.height with no overflow. Binary
  // search is monotonic because TextPainter height is non-decreasing as
  // fontSize increases for fixed width, so the largest fitting size is well
  // defined and search converges in at most 8 steps.
}
```

This is the one Show_Screen behavior pulled out as a pure, testable function (Property 11); the rest of `Show_Screen` (clipboard call, Done_Control, theme colors) is ordinary widget code exercised by widget tests.

### Main_Spec changes needed (restated as design notes; Main_Spec files are not edited by this spec)

- **Main_Spec requirement 1.11 / design.md "Volume key ownership" section** needs the sentence "Only `LiveReaderScreen` sets `volumeKeysActive` true" changed to list `TactileKeyboardScreen` (and the `ShowScreen` it opens, which keeps the flag but ignores events per this spec's requirement 4.13) as a second screen allowed to set it true. The Main_Spec's tasks for `CalibrationScreen` and `LiveReaderScreen` (task 9.18 area) need the matching note that `CalibrationScreen` itself still never sets it.
- **Main_Spec requirement 4.6 and task 3.15** ("Show account-linking controls only in Settings and the Caregiver Decks screen") needs "Settings" replaced by "the Caregiver Decks screen" alone (there is no separate Settings screen in the shipped app; `CalibrationScreen` was the screen carrying the Account card, and this spec removes that card), matching this spec's requirement 1.8/1.9.
- **Main_Spec `CalibrationScreen` card list** gains the "Tactile keyboard" card and loses the "Account" card, a net-neutral card count that keeps existing layout tests' card-count assumptions valid only if they are updated to expect the new title; this is a note for whoever edits the Main_Spec tasks.md, not a code change in this spec.

## Data Models

```dart
// datamodels/keyboard_state.dart
class KeyboardState {
  const KeyboardState({
    this.page = 1,
    this.mode = KeyboardMode.compose,
    this.buffer = const MessageBuffer.empty(),
    this.formattedMessage,
    this.lastRoute,              // RouteKind? — null until a Format_Request completes
    this.pressedQuadrant,        // int? 0..3, for the 1.5px outline (requirement 3.6)
    this.showScreenOpen = false,
  });
  final int page;                     // 1..11
  final KeyboardMode mode;
  final MessageBuffer buffer;
  final String? formattedMessage;     // set only in Review
  final RouteKind? lastRoute;
  final int? pressedQuadrant;
  final bool showScreenOpen;
}
```

`RouteKind` is the existing `datamodels/route_event.dart` enum (`onDevice`, `inCloud`, `deepVerifyCloud`, `deterministicFallback`); the keyboard's Status_Chip maps `onDevice -> "On-device"`, `inCloud`/`deepVerifyCloud -> "Cloud"`, `deterministicFallback` and the offline/failure fallback -> `"Raw"` (requirement 3.11), reusing `ChipStyle`/`StatusChip.fromStyle` with three new `ChipFill`/`ChipIcon`-free literal styles (no new enum values needed; the existing `whiteOutlined` fill and `check`/`cloud`/`offline` icons already cover the three labels).

No new Firestore model, no `ScanSessionRecord` field, and no `TactilePreferences` field; this matches the requirements' explicit "no new Remote Config key" and "not stored in Firestore" decisions.

## Error Handling

| Area | Failure | Behavior |
|---|---|---|
| `formatMessage` invalid arguments (8.3) | Missing/wrong-type param, empty or >100 char text, unsupported character, bad inference mode | `ArgValidator.formatMessage` returns `Invalid`; `PulseNavBridge` replies `PlatformException(invalid_arguments)`; Dart's `NativeBridgeService.formatMessage` throws `InvalidArgumentsException`; `KeyboardNotifier` treats this as `FormatFailedOrOffline` (same as any other failure) and never starts a model call |
| Cloud attempt exceeds 10000 ms or fails (8.9) | `HybridTactileExtractor.formatMessage`'s `attempt()` times out or throws, cloud fallback allowed | falls back to the on-device result when one exists, else `FormatResult.NoResult` |
| `ONLY_ON_DEVICE` and on-device unavailable/fails (8.10) | `enable_cloud_fallback` false, on-device call fails | `FormatResult.NoResult`, one route event with an on-device-error-shaped reason, no cloud call |
| App-side 12000 ms deadline (9.11) | Kotlin never replies (process killed, channel stuck) | Dart's `Future.timeout(Duration(milliseconds: 12000))` around `formatMessage` fires; `KeyboardNotifier` cancels interest in the pending call (ignores a late reply, requirement 9.11), treats it as `FormatFailedOrOffline` |
| Offline pre-flight (9.10) | No network and on-device model unavailable | Dart checks connectivity before calling `formatMessage` at all (reusing the app's existing `connectivity_plus` check the same way `HybridTactileExtractor.preflight` does on the Kotlin side); skips the network call entirely and goes straight to `FormatFailedOrOffline` within 1000 ms |
| `Format_Sanitizer` reports unusable (9.7, 9.11) | Model returned only unsupported characters/whitespace | Treated identically to a failed request: raw buffer text becomes the Formatted_Message, route chip "Raw", `offlineFallback()` cue |
| Screen closed mid-request (8.13, 14.3) | User presses Back while Formatting | `KeyboardNotifier.dispose()` cancels the in-flight `formatMessage` future's continuation (a generation counter exactly like `AiReaderNotifier._generation`) so a late reply is discarded and plays no cue |
| Haptic hardware unavailable (12.13) | `pulseRawWaveform`/`pulseMorse` throws or the vibrator is absent | Every `KeyboardEffect.PlayCue`/`PulseMorse` call is wrapped the same way `AiReaderNotifier._playRaw` wraps bridge haptic calls: caught, logged in debug, state change applied regardless |
| `setGestureExclusionRects` unavailable (7.7 fallback) | Plugin missing or native call throws | Logged in debug only; delete swipe and its semantics-action fallback (7.8) both keep working |
| Bridge unavailable entirely | `NativeBridgeUnavailableException` from any keyboard bridge call | Surfaced the same way `AiReaderNotifier` surfaces it today: `lastError` state, no crash, cues best-effort |

## Testing Strategy

**Dart property tests (`kiri_check`, already a dev dependency, `maxExamples: 100` minimum, the project convention of tagging each test with the feature name and property number and number):**

- `KeyboardPager`: partition and bounds properties (generate random pages 1..11 and random `next`/`previous` sequences).
- `MessageBuffer`: commit/delete/clear invariants, round trip, idempotence (generate random character sequences from `KeyboardCharacterList.characters` and random command sequences).
- `FormatSanitizer`: shape invariant and idempotence (generate arbitrary Unicode strings, including ones built only from supported characters and spaces, as `kiri_check` string/list generators).
- `KeyboardVolumeAction.decide`: ordered-condition property mirroring `VolumeKeyAction`'s existing `volume_key_action_test.dart` structure.
- `KeyboardHapticSignatures`: exact-value example tests (ten fixed assertions) plus one property that pairwise-compares all ten new waveforms against each other and against every existing pattern (`activityStart(1..4)`, `resetSwipeBuzz`, `tryDeepVerifyHint`, `uncertainPrefix`, `pressConfirm`, `busyBuzz`, `readyPattern`, every non-empty `categoryPrefix`, the alignment tick, the lock snap) using the same distinctness rule the Main_Spec's Property 38 test already encodes, generated as a flat list of `(name, HapticWaveform)` pairs so the comparison is one shared helper, not ten hand-written pairs.
- `KeyboardReducer.reduce`: state-machine invariant property — generate random `(KeyboardState, KeyboardEvent)` pairs and assert (a) the result mode/effects match the transition table above, (b) a `StartFormatRequest` effect only ever appears when the prior mode was Compose, (c) no effect ever appears when the event is Ignore-shaped in Review/Formatting per the table.
- `fitShowScreenText`: property that the returned font size is in `[48, 200]`, that the laid-out text at that size fits the box (or size is exactly 48 with `needsScroll = true`), generated over random short/long strings and random box sizes.
- Morse timing parity (requirement 14.11/14.12): property that `MorseCodec.buildSegments`/`toWaveform` called from the keyboard's playback path produces the same sequence as `LiveReaderScreen`'s path for the same text and `MorseTiming` — in practice this asserts both call sites share the one `MorseCodec` function with no keyboard-specific branch, verified by a property over random supported-character strings and random `MorseTiming` values.

**Kotlin property tests (Kotest, already a dev dependency, same `6.2.7` version, `checkAll`/`forAll` with 100+ iterations):**

- `ArgValidator.formatMessage`: property mirroring the existing `ArgValidator` tests' combinatorial-invalid-input style — missing field, wrong type, out-of-range length, unsupported character, bad inference mode each independently produce `Invalid`.
- `ThinkingPolicy.forRequest`: property over arbitrary model name strings, including names that contain the flash-lite marker and names that do not, that `forRequest(RequestPurpose.FormatMessage, name) == forRequest(RequestPurpose.SmartGlance, name)` (requirement 8.4). Two examples back it up: `gemini-3.5-flash-lite` gives thinking level MINIMAL with 256 output tokens and never a `thinkingBudget` of 0, and a non-flash-lite name gives budget 0 with 256 output tokens.
- `KeyboardPrompt.build`: example tests that the four numbered rules are present and the input is truncated to 100 characters (finite, enumerable — not a property).
- `HybridTactileExtractor.formatMessage`: targeted unit tests with `FakeHybridModelGateway` (the same fake pattern `HybridTactileExtractorTest` already uses) for success, cloud-timeout-then-on-device-fallback, `ONLY_ON_DEVICE` failure, and offline pre-flight, each asserting exactly one route event and one `PulseNavHybrid` log line with `purpose=formatMessage` and no leaked message text (reusing the existing `RouteLogFormatterFailureTest` redaction assertions as the template).

**Widget tests (`flutter_test`, fakes from `test/support/fakes.dart`):**

- `CalibrationScreen`: "Tactile keyboard" card renders below the Morse cards, the "Messages" card directly below it (incoming-message-reader requirement 2), and both above the debug card, "Account" card is gone, pushes `TactileKeyboardScreen` once per press within 500 ms, at 360dp width and 200% font scale with no overflow, in Light/Dark/High-Contrast.
- `TactileKeyboardScreen`: gesture-to-event mapping (simulated `onPointerDown/Move/Up` sequences reproduce explore/commit/delete/clear/long-press exactly as the table specifies), semantics labels and live-region announcements, focus order, `setVolumeKeysActive`/`setKeepScreenOn` lifecycle calls using `FakeNativeBridge` (extended with a `formatMessage` stub the same way `runSmartGlance` is stubbed today), layout at 360dp/200% font/portrait+landscape/all three palettes.
- Volume keys on `TactileKeyboardScreen`: using `FakeNativeBridge`, emit volumeKey events (up and down, repeatCount 0) in Compose, Formatting and Review and assert that `runSmartGlance` is never called and its call list stays empty (requirement 4 criterion 3). Also assert: Formatting with repeatCount 0 and otherKeyDown false plays `busyBuzz()` once and changes nothing (9.3); Formatting with repeatCount > 0 plays nothing (9.4); Ignore in Compose or Review plays nothing (4.10); no event while the `ShowScreen` is shown changes anything or plays a pattern (4.13).
- `ShowScreen`: clipboard call (via a fake `Clipboard` handler), Done_Control behavior, orientation/font-scale re-render without re-copying or re-playing `sentShown()`.

**Fakes.** `FakeNativeBridge` in `test/support/fakes.dart` gains a `formatMessageReply` field (default `'HELLO WORLD'`) and a `formatMessageCalls` list, following the exact pattern `glanceReply`/`runSmartGlance` already use, so no new fake infrastructure is introduced. A `FakeTimer`/injectable clock for the page-number debounce follows `aiReaderClockProvider`/`aiReaderSleepProvider`'s existing pattern (new `keyboardClockProvider`/`keyboardTimerFactoryProvider`).

**Device test.** No device test is required for this spec beyond one final manual check after implementation: open the keyboard, type a short phrase across at least two pages, format it on-device and (if configured) via cloud fallback, confirm, and verify `Show_Screen` renders and copies to the clipboard — covering the one path no fake can fully stand in for (the real Firebase AI Logic round trip).

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system — essentially, a formal statement about what the system should do. Properties serve as the bridge between human-readable specifications and machine-verifiable correctness guarantees.*

### Property 1: Pager partition

For all pages 1 through 11, the non-empty Quadrant characters that `KeyboardPager.pageAt` returns are each members of `KeyboardCharacterList.characters` and are each Morse-codec-supported, and the union of all eleven pages' Quadrant characters, taken in page-then-reading order, equals `KeyboardCharacterList.characters` exactly once each (no duplicates, no omissions, only page 11 has empty Quadrants).

**Validates: Requirements 2.6, 2.7**

### Property 2: Pager bounds and limit result

For all starting pages in 1 to 11 and all sequences of `next`/`previous` calls, the page number returned stays within 1 to 11 at every step, and `KeyboardPager.pageAt` applied to any integer outside 1 to 11 returns null and never a `KeyboardPage`.

**Validates: Requirements 2.8, 4.11**

### Property 3: Keyboard volume action decision order

For all combinations of direction, `repeatCount`, `otherKeyDown` and `KeyboardMode`, `KeyboardVolumeAction.decide` returns Ignore when `repeatCount > 0`, else Ignore when `otherKeyDown`, else Ignore when mode is not Compose, else PageNext for "up" and PagePrevious for "down", and the same inputs always produce the same result.

**Validates: Requirements 4.4**

### Property 4: Quick scroll debounce plays the page number exactly once

For all sequences of N accepted presses (N >= 1) where each press's key-down follows the previous one by less than the debounce duration, the page-number playback starts exactly once, after the last press of the sequence, using the page reached by that last press.

**Validates: Requirements 5.5**

### Property 5: Message buffer commit invariant

For all sequences of commits the buffer accepts, the resulting `MessageBuffer.text` equals the committed characters joined in commit order, and `MessageBuffer.length` never exceeds 100; committing onto a full buffer leaves it unchanged.

**Validates: Requirements 6.6, 6.8**

### Property 6: Delete and clear on an empty buffer are no-ops

For all delete or clear operations applied to an empty `MessageBuffer`, the result is an empty `MessageBuffer` identical in content to the input.

**Validates: Requirements 7.2, 7.4**

### Property 7: Clear idempotence

For all `MessageBuffer` contents, clearing leaves the buffer empty, and clearing an already-empty buffer leaves it empty as well, with the same observable result both times.

**Validates: Requirements 7.9**

### Property 8: Commit-then-delete round trip

For all `MessageBuffer` values `b` with fewer than 100 characters and all supported characters `c`, committing `c` to `b` and then deleting the last character returns a buffer equal to `b`.

**Validates: Requirements 7.10**

### Property 9: Format sanitizer invariant and idempotence

For all strings, `FormatSanitizer.sanitize` either returns null or returns a string of 0 to 120 characters containing only supported characters and single spaces with no leading or trailing space, and applying `FormatSanitizer.sanitize` to its own non-null result returns that same result unchanged.

**Validates: Requirements 9.6, 9.7, 9.8**

### Property 10: Keyboard cue builders are exact and mutually distinct

For each of the ten `KeyboardHapticSignatures` builders, the returned waveform's timings and amplitudes match the specified values exactly, calling the same builder twice returns equal waveforms, every pulse amplitude is 1 to 255 and every gap amplitude is 0, and for all pairs drawn from the ten keyboard cues together with every existing app pattern (`activityStart(1..4)`, `resetSwipeBuzz`, `tryDeepVerifyHint`, `uncertainPrefix`, `pressConfirm`, `busyBuzz`, `readyPattern`, every non-empty `categoryPrefix`, the alignment tick, the lock snap), the two waveforms differ in pulse count, or in some pulse/gap duration by at least 10 ms, or in some amplitude by at least 40.

**Validates: Requirements 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.8, 12.9, 12.10, 12.11, 12.15**

### Property 11: Show_Screen auto-fit search

For all non-empty text up to 120 characters and all visible-area sizes, `fitShowScreenText` returns a font size within 48 to 200 at which the text fits the area without overflow, or returns exactly 48 with `needsScroll` true when no size in that range fits.

**Validates: Requirements 11.2, 11.3**

### Property 12: State machine transition and request-gating invariant

For all reachable `KeyboardState`/`KeyboardEvent` pairs, `KeyboardReducer.reduce` produces the mode transition and effect set specified in the transition table (Architecture, "Screen navigation" and the transition table), a `StartFormatRequest` effect is produced only when the prior mode was Compose and the buffer was non-empty, and while the mode is Formatting or Review, no event ever produces a second `StartFormatRequest`, a `MessageBuffer` mutation outside the Review-discard and screen-close cases, or a page change.

**Validates: Requirements 8.1, 9.2, 9.3, 9.5, 10.1, 10.2, 10.3, 10.4, 10.5, 10.7, 10.8**

### Property 13: Morse timing parity with the Reader

For all strings of 1 to 120 supported characters and all `MorseTiming` values, the timing and amplitude sequences `MorseCodec` produces for a keyboard playback are element-by-element equal to those produced for a `LiveReaderScreen` playback of the same text under the same timing settings.

**Validates: Requirements 14.11, 14.12**
