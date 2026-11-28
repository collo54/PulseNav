# Implementation Plan: Tactile Keyboard

## Overview

Implementation is bottom-up. Pure Dart units come first (character list, pager, buffer, sanitizer, volume action, haptic cues, auto-fit), then the Kotlin side (`FormatMessage` purpose, prompt, validator, extractor, bridge commands), then the Dart bridge methods and the `KeyboardReducer`/`KeyboardNotifier`, then the screens and the Tune tab entry point. The last task records the wording changes in the Main_Spec.

Languages: Dart (Flutter, `kiri_check` for property tests) in `pulsenav/` and Kotlin (Kotest) in `pulsenav/android`.

Commands:
- Dart: `flutter analyze` and `flutter test` from `pulsenav/`.
- Kotlin: `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`.

Bridge rules (pulsenav-flutter-kotlin-bridge skill): channel names are defined once per side, both sides validate arguments, only `NativeBridgeService` touches the channels, every call gets exactly one reply, and typed exceptions are thrown instead of raw `PlatformException`.

## Tasks

- [x] 1. Pure Dart core units
  - [x] 1.1 Create `KeyboardCharacterList` and `KeyboardPager`
    - Add `lib/core/keyboard_character_list.dart`: 41 characters in the fixed order, built from `MorseCodec.table` keys, with a debug length assertion.
    - Add `lib/core/keyboard_pager.dart`: `KeyboardPage`, `PageStepResult`, `pageAt`, `next`, `previous`, `firstPage = 1`, `lastPage = 11`.
    - Page 11 holds only `-` and pads the other quadrants with `''`. `pageAt` returns null outside 1 to 11.
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.6, 2.7, 2.8_

  - [x]* 1.2 Write property test for pager partition
    - File: `test/core/keyboard_pager_partition_property_test.dart`
    - **Property 1: Pager partition**
    - **Validates: Requirements 2.6, 2.7**

  - [x]* 1.3 Write property test for pager bounds
    - File: `test/core/keyboard_pager_bounds_property_test.dart`
    - **Property 2: Pager bounds and limit result**
    - **Validates: Requirements 2.8, 4.11**

  - [x] 1.4 Create immutable `MessageBuffer`
    - Add `lib/core/message_buffer.dart` with `commit`, `deleteLast`, `clear`, `text`, `length`, `isEmpty`, `isFull`, `maxLength = 100`.
    - A full buffer ignores `commit`. An empty buffer ignores `deleteLast` and `clear`.
    - _Requirements: 6.6, 6.8, 7.2, 7.4, 7.9, 7.10_

  - [x] 1.5 Write property test for buffer commit invariant
    - File: `test/core/message_buffer_commit_property_test.dart`
    - **Property 5: Message buffer commit invariant**
    - **Validates: Requirements 6.6, 6.8**

  - [x] 1.6 Write property test for delete and clear on an empty buffer
    - File: `test/core/message_buffer_empty_noop_property_test.dart`
    - **Property 6: Delete and clear on an empty buffer are no-ops**
    - **Validates: Requirements 7.2, 7.4**

  - [x] 1.7 Write property test for clear idempotence
    - File: `test/core/message_buffer_clear_property_test.dart`
    - **Property 7: Clear idempotence**
    - **Validates: Requirements 7.9**

  - [x] 1.8 Write property test for commit-then-delete round trip
    - File: `test/core/message_buffer_roundtrip_property_test.dart`
    - **Property 8: Commit-then-delete round trip**
    - **Validates: Requirements 7.10**

  - [x] 1.9 Create `FormatSanitizer`
    - Add `lib/core/format_sanitizer.dart` with the six ordered steps of requirement 9.6. Return null when the result is empty.
    - _Requirements: 9.6, 9.7, 9.8_

  - [x] 1.10 Write property test for sanitizer invariant and idempotence
    - File: `test/core/format_sanitizer_property_test.dart`
    - Generate arbitrary Unicode strings plus strings built only from supported characters and spaces.
    - **Property 9: Format sanitizer invariant and idempotence**
    - **Validates: Requirements 9.6, 9.7, 9.8**

- [x] 2. Mode, volume action, haptic cues and auto-fit
  - [x] 2.1 Create `KeyboardMode` and `KeyboardVolumeAction`
    - Add `lib/core/keyboard_mode.dart` (`compose`, `formatting`, `review`).
    - Add `lib/core/keyboard_volume_action.dart`: `decide` checks repeatCount, otherKeyDown, mode, then direction, in that order, mirroring `VolumeKeyAction`.
    - _Requirements: 4.4_

  - [x]* 2.2 Write property test for volume action decision order
    - File: `test/core/keyboard_volume_action_property_test.dart`
    - **Property 3: Keyboard volume action decision order**
    - **Validates: Requirements 4.4**

  - [x] 2.3 Create `KeyboardHapticSignatures`
    - Add `lib/ui/keyboard_haptic_signatures.dart` with the ten builders and exact values of requirement 12.1 to 12.10, using the existing `HapticWaveform`.
    - _Requirements: 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.8, 12.9, 12.10, 12.12, 12.15_

  - [x]* 2.4 Write property test for keyboard cue builders
    - File: `test/ui/keyboard_haptic_signatures_property_test.dart`
    - Include the exact-value checks and the pairwise distinctness check against all existing patterns, using the shared helper of the Main_Spec distinctness test.
    - **Property 10: Keyboard cue builders are exact and mutually distinct**
    - **Validates: Requirements 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.8, 12.9, 12.10, 12.11, 12.15**

  - [x] 2.5 Create `fitShowScreenText`
    - Add the pure auto-fit function (binary search over 48 to 200 sp with `TextPainter`, `needsScroll` at 48 sp) in `lib/core/show_screen_fit.dart`.
    - _Requirements: 11.2, 11.3_

  - [x]* 2.6 Write property test for auto-fit search
    - File: `test/core/show_screen_fit_property_test.dart`
    - **Property 11: Show_Screen auto-fit search**
    - **Validates: Requirements 11.2, 11.3**

- [x] 3. Kotlin: FormatMessage purpose, prompt, validator, extractor and bridge commands
  - [x] 3.1 Add `FormatMessage` purpose, `KeyboardCharacterSet` and `KeyboardPrompt`
    - Add `FormatMessage` to `RequestPurpose` in `HybridModelGateway.kt`. Leave `ThinkingPolicy` unchanged (it falls through to the Smart Glance mapping).
    - Add `KeyboardCharacterSet.chars` (the same 41 characters as the Dart list).
    - Add `ai/KeyboardPrompt.kt` with `build(rawText)`, input capped at 100 characters, output limit 120.
    - Keep the prompt in Kotlin only. Add no Remote Config key.
    - _Requirements: 8.4, 8.6, 8.7, 8.8, 8.16_

  - [x] 3.2 Add `ArgValidator.formatMessage`
    - Validate `text` (String, 1 to 100 characters, all in `KeyboardCharacterSet`), `cloudModel` (String) and `inferenceMode` (one of the accepted modes).
    - Add validation for `setGestureExclusionRects` (list of maps with non-negative integer `left`, `top`, `right`, `bottom`, `right > left`, `bottom > top`, bounded list length).
    - Invalid input replies `invalid_arguments` before any side effect.
    - _Requirements: 8.3, 7.7_

  - [x] 3.3 Add `FormatResult` and `HybridTactileExtractor.formatMessage`
    - Add sealed `FormatResult` with `Ok(text)` and `NoResult`.
    - Text-only path that reuses `preflight`, `clampMode`, `attempt`, `generateWithThinkingRetry`, the route event and `RouteLogFormatter`. It does not call `ResponseParser`.
    - Use temperature 0.1, 256 output tokens, a 10000 ms cloud limit, on-device fallback, `ONLY_ON_DEVICE` handling when `enable_cloud_fallback` is false, and purpose `formatMessage` in the route event.
    - Emit exactly one route event and one `PulseNavHybrid` log line per call. Log no message text, raw output or prompt.
    - _Requirements: 8.4, 8.5, 8.6, 8.9, 8.10, 8.11, 8.12, 8.15, 8.16, 14.8_

  - [x] 3.4 Wire `AiDelegate.formatMessage` and the two bridge commands
    - Add `suspend fun formatMessage(...)` to `AiDelegate`, implemented by `HybridAiDelegate` and `NoOpAiDelegate` (returns `NoResult`).
    - Add `formatMessage` to `PulseNavBridge.dispatch`. It runs off the main thread, replies `{status: "ok", text}` or `{status: "noResult"}`, and replies once on the main thread. A cancelled coroutine rethrows after replying.
    - Add `setGestureExclusionRects`, which applies `ViewCompat.setSystemGestureExclusionRects` on the main thread, replies once, and is a no-op below API 29.
    - Cancel in-flight format coroutines in `shutdownHardware()`.
    - _Requirements: 7.7, 8.2, 8.3, 8.13, 8.15, 14.2, 14.3_

  - [x]* 3.5 Write Kotlin tests for `ArgValidator.formatMessage` and the rect validator
    - Property-style tests: each of missing field, wrong type, empty text, text over 100 characters, unsupported character and bad mode independently gives `Invalid`. Add valid-case examples and rect bounds.
    - _Requirements: 8.3_

  - [x]* 3.6 Write Kotlin tests for `ThinkingPolicy`, `KeyboardPrompt` and character-set parity
    - Property: `forRequest(FormatMessage, name) == forRequest(SmartGlance, name)` for arbitrary names. Examples: `gemini-3.5-flash-lite` gives level MINIMAL with 256 tokens and never budget 0, and a non-flash-lite name gives budget 0 with 256 tokens.
    - `KeyboardPrompt.build` contains the four rules and truncates input to 100 characters.
    - `KeyboardCharacterSet.chars` equals the Dart list literal and the `MorseWaveform` table keys.
    - _Requirements: 8.4, 8.7_

  - [x]* 3.7 Write Kotlin tests for `HybridTactileExtractor.formatMessage`
    - Use `FakeHybridModelGateway`. Cover success, cloud timeout then on-device fallback, `ONLY_ON_DEVICE` failure and offline pre-flight.
    - Assert exactly one route event and one log line with `purpose=formatMessage`, and no message text in either.
    - _Requirements: 8.9, 8.10, 8.11, 8.12, 9.10_

  - [x]* 3.8 Write Kotlin tests for the bridge commands
    - `PulseNavBridge` with fake results: `formatMessage` invalid arguments, ok reply, noResult reply and exactly one reply per call. `setGestureExclusionRects` invalid and valid paths.
    - _Requirements: 8.3, 8.15, 7.7_

- [x] 4. Checkpoint - Kotlin and pure Dart units
  - Run `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android` and `flutter analyze; flutter test` from `pulsenav`. Ensure all tests pass, ask the user if questions arise.

- [x] 5. Dart bridge, state machine and notifier
  - [x] 5.1 Add `formatMessage` and `setGestureExclusionRects` to `NativeBridgeService` and the fake
    - Define the new command names once as constants beside the existing ones.
    - `formatMessage` returns `Future<String?>` (null for `noResult`), validates arguments in Dart first, and maps `PlatformException` and `MissingPluginException` to typed exceptions (`InvalidArgumentsException`, `NativeBridgeUnavailableException`).
    - `setGestureExclusionRects` fails soft on `MissingPluginException`.
    - Extend `FakeNativeBridge` with `formatMessageReply` (default `'HELLO WORLD'`), `formatMessageCalls` and a rect call list.
    - _Requirements: 8.2, 8.3, 8.15, 7.7_

  - [x] 5.2 Create `KeyboardState` and `KeyboardReducer`
    - Add `lib/datamodels/keyboard_state.dart` and `KeyboardEvent`, `KeyboardEffect` and `KeyboardReducer.reduce` (pure, no Flutter imports) following the transition table, including the Formatting busy-buzz rule and the Review ignore rules.
    - Emit `StartFormatRequest` only from Compose with a non-empty buffer.
    - _Requirements: 4.5, 4.6, 4.7, 4.8, 4.9, 4.10, 6.1, 6.2, 6.5, 6.6, 7.1, 7.2, 7.3, 7.4, 7.6, 8.1, 9.1, 9.2, 9.3, 9.4, 9.5, 9.9, 9.10, 9.11, 9.13, 9.15, 10.1, 10.2, 10.3, 10.4, 10.5, 10.7, 10.8_

  - [x] 5.3 Write property test for the state machine
    - File: `test/providers/keyboard_reducer_property_test.dart`
    - Generate random reachable state and event pairs. Assert the transition table, that `StartFormatRequest` appears only from Compose with a non-empty buffer, and that Formatting and Review never produce a second request, a buffer mutation (except Review discard) or a page change.
    - **Property 12: State machine transition and request-gating invariant**
    - **Validates: Requirements 8.1, 9.2, 9.3, 9.5, 10.1, 10.2, 10.3, 10.4, 10.5, 10.7, 10.8**

  - [x] 5.4 Create `KeyboardNotifier` and its providers
    - Add `providers/keyboard_provider.dart` with `KeyboardNotifier`, `keyboardClockProvider` and `keyboardTimerFactoryProvider`, injectable like the `aiReader` equivalents.
    - Turn effects into bridge and haptic calls. Wrap every haptic call so a failure never blocks the state change (12.13).
    - Volume handling: ignore while `showScreenOpen`, busy-buzz in Formatting for repeatCount 0 before `decide`, call `stopHaptics()` before page cues, and run the 400 ms debounce clamped to 350 to 450 ms (page number via `pageNumberReady()` then Morse digits).
    - Format flow: connectivity pre-flight within 1000 ms, `Future.timeout(12000 ms)`, `FormatSanitizer`, fallback to raw text with the "Raw" chip and `offlineFallback()`, and a generation counter that discards late replies.
    - Lifecycle: `readyPattern()` once on open, `setVolumeKeysActive` and `setKeepScreenOn` on open and close, `stopHaptics()` on close and on app pause, buffer kept on pause, and a fresh state on every open.
    - Announcements through semantics live regions as specified in 5.8, 9.12, 13.8, 13.9 and 13.15.
    - _Requirements: 4.1, 4.2, 4.3, 4.9, 4.12, 4.13, 5.1, 5.2, 5.3, 5.4, 5.6, 5.8, 5.9, 5.10, 8.1, 8.2, 8.13, 9.9, 9.10, 9.11, 9.12, 12.13, 12.16, 13.8, 13.9, 13.15, 14.1, 14.2, 14.3, 14.4, 14.5, 14.7, 14.9, 14.11_

  - [x]* 5.5 Write property test for quick scroll debounce
    - File: `test/providers/keyboard_debounce_property_test.dart`
    - Use the injected fake timer and clock. N accepted presses, each less than the debounce apart, start page number playback exactly once, after the last press, for the last page.
    - **Property 4: Quick scroll debounce plays the page number exactly once**
    - **Validates: Requirements 5.5**

  - [x]* 5.6 Write property test for Morse timing parity
    - File: `test/providers/keyboard_morse_parity_property_test.dart`
    - **Property 13: Morse timing parity with the Reader**
    - **Validates: Requirements 14.11, 14.12**

  - [x]* 5.7 Write unit tests for the notifier and `NativeBridgeService`
    - Notifier with `FakeNativeBridge`: busy-buzz in Formatting, ignored volume keys in Compose, Review and Show_Screen, late reply discarded after close, 12000 ms timeout fallback, offline fallback, no Smart Glance call from volume keys.
    - `NativeBridgeService` with `setMockMethodCallHandler`: success payload, `noResult`, `invalid_arguments` mapping and a missing plugin.
    - _Requirements: 4.3, 4.10, 4.13, 8.3, 8.13, 9.3, 9.4, 9.10, 9.11_

- [x] 6. Checkpoint - state machine and bridge
  - Ensure all tests pass, ask the user if questions arise.

- [x] 7. Screens and entry point
  - [x] 7.1 Create the gesture surface
    - Add `ui/widgets/tactile_keyboard_surface.dart`: a `Listener` with `HitTestBehavior.opaque` and `_PointerTrack` tracking, producing exactly one `KeyboardEvent` per touch for single tap (300 ms explore timer), double tap on the same quadrant, delete swipe (64 dp leftward, `|dx| >= 2 * |dy|`), two-finger tap, and 800 ms long press (18 dp slop).
    - Contains no business rules. A claimed touch produces no other event.
    - Review mode: double tap anywhere confirms, swipe left discards.
    - _Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 7.1, 7.3, 7.5, 8.1, 8.14, 9.14, 10.1, 10.2, 10.3, 10.4_

  - [x] 7.2 Create `TactileKeyboardScreen`
    - Four quadrants (50% width each, at least 50% of the height, 64 sp characters with Morse glyph rows), status header of at most 35% height (Back_Control, "Page N of 11", mode text, buffer text, Morse tiles, route chip), "No characters yet" and "Empty" texts, and the Review instruction text.
    - Flat_Editorial_Style, 4.5:1 contrast in Light and Dark, `highContrast` palette with 2 dp borders, tabular figures, and no overflow at 200% font scale in portrait and landscape.
    - Semantics: quadrant labels, activate as commit, custom actions ("Explore", "Format and send", "Delete last character", "Clear message", "Next page", "Previous page") mapped to the same reducer events, focus order, 56 dp hit areas, and live regions.
    - Subscribe to `volumeKeyEvents` and route them as in design "Volume Key Handling". After first layout and on layout change, call `setGestureExclusionRects` for the two 40 dp edge strips and ignore failures.
    - Back_Control and system back close the screen. Press confirmation within 50 ms on Pill_Controls.
    - _Requirements: 1.5, 1.6, 1.7, 2.5, 2.9, 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.8, 3.9, 3.10, 3.11, 3.12, 3.13, 7.7, 7.8, 9.12, 10.6, 13.1, 13.2, 13.3, 13.4, 13.5, 13.6, 13.7, 13.10, 13.11, 13.12, 13.13, 13.14, 14.6_

  - [x] 7.3 Create `ShowScreen`
    - Display the Formatted_Message with `fitShowScreenText` (scroll at 48 sp), Editorial_Ink on canvas at 7:1, `#FFD600` on `#000000` in high contrast, and a Done_Control of at least 72 dp height, full width, anchored at the bottom.
    - On open: copy exactly the message to the clipboard once, announce "Message copied" or "Copy failed", and play `sentShown()` once. Rotation and font scale changes do not recopy or replay.
    - Keep `setKeepScreenOn(true)`. Done and system back clear the buffer and message, return to Compose on page 1, and emit a tactile confirmation.
    - _Requirements: 11.1, 11.2, 11.3, 11.4, 11.5, 11.6, 11.7, 11.8, 11.9, 11.10, 11.11, 11.12, 11.13, 14.1_

  - [x] 7.4 Update `CalibrationScreen` entry point
    - Remove the "Account" `EditorialCard` and `AccountLinkingEntry` from the Tune tab. Leave the Caregiver Decks account-linking entry untouched.
    - Add the "Tactile keyboard" card directly below the Morse unit and Inter-letter gap cards, with an "Open tactile keyboard" Pill_Control (56 dp minimum) that pushes `TactileKeyboardScreen`, with a 500 ms double-push guard using an injected clock.
    - `CalibrationScreen` itself must never set `volumeKeysActive`.
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.8, 1.9, 1.10, 14.10_

  - [x]* 7.5 Write widget tests for the gesture surface
    - Simulated pointer sequences for explore, commit, different-quadrant taps, delete swipe, two-finger tap, long press, early lift and edge-start swipe. Each produces exactly one event.
    - _Requirements: 6.1, 6.2, 6.3, 7.1, 7.3, 7.5, 8.14_

  - [x]* 7.6 Write widget tests for `TactileKeyboardScreen`
    - Semantics labels and actions, focus order, live-region announcements, lifecycle calls (`setVolumeKeysActive`, `setKeepScreenOn`, `stopHaptics`) through `FakeNativeBridge`, volume keys never calling `runSmartGlance`, layout at 360 dp and 200% font scale in portrait and landscape across three palettes.
    - _Requirements: 3.9, 4.3, 4.10, 4.13, 13.2, 13.3, 13.14, 14.2_

  - [x]* 7.7 Write widget tests for `ShowScreen` and the Tune tab card
    - `ShowScreen`: clipboard success and failure through a fake handler, Done_Control reset, no recopy or replay on rotation.
    - `CalibrationScreen`: card order, Account card gone, one push per 500 ms, no overflow at 360 dp and 200% font scale across three palettes.
    - _Requirements: 1.1, 1.3, 1.4, 1.8, 11.6, 11.7, 11.9, 11.11_

- [x] 8. Checkpoint - full feature
  - Run `flutter analyze; flutter test` from `pulsenav` and `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`. Ensure all tests pass, ask the user if questions arise.

- [x] 9. Update the Main_Spec wording
  - [x] 9.1 Edit `.kiro/specs/pulsenav-tactile-reader` documents
    - requirements.md 1.11 and the matching design text ("only Live Reader sets it") and tasks: add the exception that `TactileKeyboardScreen`, and the `ShowScreen` it opens, also set `volumeKeysActive`, and that `CalibrationScreen` still never does. The Reader remains the only screen where a volume key starts Smart Glance or Deep Verify.
    - requirements.md 4.6 and tasks.md task 3.15: replace "Settings screen and the Caregiver Decks screen" with the Caregiver Decks screen only, since the Tune tab Account card is removed.
    - Add `formatMessage` and `setGestureExclusionRects` to the command list of requirements 1.7 to 1.11 and the design bridge section, and note the new Tune tab "Tactile keyboard" card in the Calibration_Screen text. Update the command list in the bridge skill file `.kiro/skills/pulsenav-flutter-kotlin-bridge/SKILL.md` section 1 so the two stay consistent.
    - Change no other requirement.
    - _Requirements: 1.8, 1.9, 4.1, 14.10 (tactile-keyboard); records Main_Spec changes 1, 2 and 3 of the tactile-keyboard Introduction_

## Notes

- Tasks marked with `*` are optional and can be skipped for the deadline. Required property tests: Property 1 and 2 (pager), 5 to 8 (buffer), 9 (sanitizer) and 12 (reducer). Properties 3, 4, 10, 11 and 13 are optional.
- `kiri_check` property tests use at least 100 examples. Kotlin property tests use Kotest with at least 100 iterations.
- Requirements and design documents are final and must not be edited.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.4", "1.9", "2.1", "2.3", "2.5", "3.1", "5.1"] },
    { "id": 1, "tasks": ["1.2", "1.3", "1.5", "1.6", "1.7", "1.8", "1.10", "2.2", "2.4", "2.6", "3.2", "3.3", "5.2"] },
    { "id": 2, "tasks": ["3.4", "3.5", "3.6", "3.7", "5.3", "5.4"] },
    { "id": 3, "tasks": ["3.8", "5.5", "5.6", "5.7", "7.1", "7.3"] },
    { "id": 4, "tasks": ["7.2", "7.5"] },
    { "id": 5, "tasks": ["7.4", "7.6"] },
    { "id": 6, "tasks": ["7.7"] },
    { "id": 7, "tasks": ["9.1"] }
  ]
}
```
