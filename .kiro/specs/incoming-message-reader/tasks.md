# Implementation Plan: Incoming Message Reader

## Overview

The plan is ordered so the MVP is usable early and the cut order of requirements.md works (cut first: requirements 18 to 20, then 13, then the Contact page before the system picker fallback; the feature pages of the Project_Website go before the Policy_Pages and the Policy_Viewer_Screen).

1. Policy-safe manifest, bridge contract, and the pure Kotlin and Dart cores with their property tests (tasks 1 to 4).
2. `MessageListenerService`, `MessageStore`, the message bridge commands and events, and the summary path (task 5).
3. Notification setup with the two-choice AI consent, the Messages card and the Message_Reader_Screen with automatic summary (tasks 6 and 7).
4. Keyboard Destination_Mode: Reply through RemoteInput, SMS compose hand-off, Share (task 9).
5. Tactile Contact page and the `ACTION_PICK` fallback (task 10).
6. Policy pages, `docs/play-data-disclosure.md`, Firebase Hosting, deploy check, Project_Website, and the in-app Policy_Viewer_Screen (task 12).
7. Spec updates (task 14).
8. STRETCH: AI recipient assist (requirement 13) and the Tactile IME (requirements 18 to 20), last and optional (task 16).

Languages: Dart (Flutter, Riverpod, `kiri_check` for property tests) in `pulsenav/` and Kotlin (Kotest) in `pulsenav/android`.

Commands:
- Dart: `flutter analyze` and `flutter test` from `pulsenav/`.
- Kotlin: `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`.

Bridge rules (pulsenav-flutter-kotlin-bridge skill): channel names and command names are defined once per side, both sides validate arguments, only `NativeBridgeService` touches the channels, every call gets exactly one reply, typed exceptions replace raw `PlatformException`, and no message body, phone number or contact name goes into an event, a log line or a route event.

Test marking: property tests are optional (`*`), as in the tactile-keyboard list. Unit, widget and repository tests that the design's Testing Strategy calls for are required.

## Tasks

- [x] 1. Policy-safe manifest, dependencies and bridge contract
  - [x] 1.1 Add the `READ_CONTACTS` permission and the `webview_flutter` dependency
    - Add exactly one new `uses-permission` entry, `android.permission.READ_CONTACTS`, to the app manifest. Declare no other permission, no accessibility service and no foreground service type.
    - Add `webview_flutter: ^4.14.1` to `pulsenav/pubspec.yaml` and run `flutter pub get`. Do not add the notification listener service yet (task 5.3).
    - _Requirements: 1.1, 1.2, 1.4, 1.5, 1.7, 23.17_

  - [x] 1.2 Write the merged-manifest JVM test
    - Add a test under `pulsenav/android/app/src/test` that parses the merged manifest of the debug and release builds.
    - Fail, naming the entry, when any permission of requirement 1 criterion 1 or any accessibility service is present, when `READ_CONTACTS` is not declared exactly once, or when any `uses-permission` entry exists beyond the pre-feature set plus `READ_CONTACTS`.
    - Re-run this test after every task that adds a dependency or a manifest entry.
    - _Requirements: 1.1, 1.2, 1.3, 1.4, 1.6, 1.9, 23.17_

  - [x] 1.3 Define the bridge command, event and result constants on both sides
    - Dart: add all new command names, the three event types (`messagePosted`, `messageRemoved`, `listenerState`) and the result string constants to `core/app_constants.dart`.
    - Kotlin: add the same constants beside the existing command constants. No inline channel strings anywhere.
    - Commands: `getNotificationAccessState`, `openNotificationAccessSettings`, `openAppInfoSettings`, `rebindListener`, `getAllowedApps`, `setAllowedApps`, `listMessages`, `getMessageText`, `markRead`, `clearMessages`, `summarizeMessage`, `sendReply`, `launchSmsCompose`, `shareText`, `pickContact`, `getContactPermissionState`, `requestContactPermission`, `listContactPage`, `clearContactList`.
    - _Requirements: 14.1, 14.4, 14.5, 14.17_

  - [x] 1.4 Add the new `ArgValidator` functions
    - Add `getMessageText`, `markRead`, `summarizeMessage`, `sendReply`, `launchSmsCompose`, `shareText`, `listContactPage` and `setAllowedApps`, each returning `Invalid` for a missing key, wrong type or out-of-range value before any side effect. Use the existing `noArgs(raw)` helper for the argument-free commands.
    - Limits: `id` 1 to 64 characters, `text` 1 to 120 supported characters, `confirmationId` 0 to `Int.MAX_VALUE`, `recipient.kind` in `messageId`, `contactToken`, `contactEntry`, `page` at least 1, `setAllowedApps` at most 30 entries with a package-name pattern.
    - _Requirements: 14.3, 14.6, 14.10_

  - [x]* 1.5 Write Kotlin property test for `ArgValidator` error conditions
    - File: `ArgValidatorMessageCommandsPropertyTest.kt`
    - **Property 14: ArgValidator error-condition property**
    - **Validates: Requirements 14.10**

- [x] 2. Pure Kotlin cores
  - [x] 2.1 Create `SenderNumberDeriver`
    - Add `notifications/SenderNumberDeriver.kt`: `derive(senderUri, notificationTitle)` takes a `tel:` URI first, else a title made only of `+`, digits, spaces, dashes and parentheses with 5 to 20 digits. Normalize to an optional `+` followed by digits. Return null otherwise.
    - _Requirements: 11.2_

  - [x]* 2.2 Write Kotlin property test for sender number derivation
    - File: `SenderNumberDeriverPropertyTest.kt`
    - **Property 20: Sender number derivation shape**
    - **Validates: Requirements 11.2**

  - [x] 2.3 Create `NotificationParser` and `ParsedNotificationInput`
    - Add `notifications/NotificationParser.kt` with immutable `ParsedNotificationInput` and `ParsedNotification` types. `parse(input, allowListEnabled, ownPackage)` returns null for a non-allow-listed package, the own package, summary or ongoing flags, a non-message notification, or a blank body.
    - Select MessagingStyle fields first, else the title and text fields. Truncate the body to 500 characters and the sender to 64, use "Unknown" when the sender is missing, pass a redacted placeholder through as ordinary text, and drop a notification (never throw) when a field cannot be read.
    - _Requirements: 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 4.10, 4.15, 4.18, 7.22_

  - [x] 2.4 Write unit tests for `NotificationParser`
    - Example tests for MessagingStyle versus fallback field selection, "Unknown" sender, 500 and 64 character truncation, own-package rejection, flag rejection, blank body, redacted placeholder, and an unreadable field.
    - _Requirements: 4.4, 4.5, 4.6, 4.7, 4.8, 4.9, 4.10, 4.15, 4.18, 7.22_

  - [x] 2.5 Create `MessageStore`
    - Add `notifications/MessageStore.kt`: a process-lifetime `object` with a lock, newest-first list capped at 20, de-duplication by (key, timestamp, body), unique Message_Id per process, `list`, `getText`, `markRead`, `clear`, `dropReplyActionsForKey` (keeps the entries), `onNotificationAccessRevoked`, a summary cache, and a `connected` flag.
    - Keep the Reply_Action and the derived sender number in Kotlin memory only. Neither appears in any Dart-facing map.
    - _Requirements: 4.11, 4.12, 5.1, 5.2, 5.3, 5.4, 5.5, 5.6, 5.7, 5.8, 5.10, 5.12_

  - [x]* 2.6 Write Kotlin property test for store de-duplication and capacity
    - File: `MessageStoreCapacityPropertyTest.kt`
    - **Property 3: Message store de-duplication and capacity invariant**
    - **Validates: Requirements 4.11, 4.12, 5.2, 5.3**

  - [x]* 2.7 Write Kotlin property test for store ordering
    - File: `MessageStoreOrderingPropertyTest.kt`
    - **Property 4: Message store ordering invariant**
    - **Validates: Requirements 5.1, 5.12**

  - [x] 2.8 Create `ConfirmationLedger`
    - Add `notifications/ConfirmationLedger.kt` with a thread-safe set and `tryAccept(confirmationId)` that returns true only on first use.
    - _Requirements: 10.7, 10.8, 11.16, 11.17, 12.17, 12.30_

  - [x]* 2.9 Write Kotlin property test for at-most-once acceptance
    - File: `ConfirmationLedgerPropertyTest.kt`
    - **Property 13: At-most-once send per Confirmation_Id**
    - **Validates: Requirements 10.7, 10.8, 11.16, 11.17, 12.17, 12.30**

  - [x] 2.10 Create `ContactOrdering`, `ContactPaging` and `ContactLabel`
    - Add the three pure objects over `RawContact(id, displayName, starred, phoneDigits)` and `ContactEntry`. Order starred first, then senders of recent Incoming_Messages that match a contact, then the rest A to Z, no duplicates, at most 200. Page size 4. `ContactLabel.labelFor` reduces the name to supported characters and single spaces, cuts it to 20 characters, and falls back to the phone digits (no `+`, at most 20) when the result is empty.
    - _Requirements: 12.5, 12.7, 12.14, 12.28, 12.29, 12.31_

  - [x]* 2.11 Write Kotlin property test for contact paging
    - File: `ContactPagingPropertyTest.kt`
    - **Property 10: Contact paging partition invariant**
    - **Validates: Requirements 12.7, 12.28**

  - [x]* 2.12 Write Kotlin property test for contact ordering
    - File: `ContactOrderingPropertyTest.kt`
    - **Property 11: Contact ordering invariant**
    - **Validates: Requirements 12.5, 12.29**

  - [x]* 2.13 Write Kotlin property test for contact labels
    - File: `ContactLabelPropertyTest.kt`
    - Include names that reduce to empty (CJK, Arabic, emoji only).
    - **Property 12: Contact label idempotence and determinism**
    - **Validates: Requirements 12.14, 12.31**

- [x] 3. Pure Dart cores and data models
  - [x] 3.1 Create `SummarySanitizer` and `SummaryFallback`
    - Add `core/summary_sanitizer.dart`: NFD decompose and strip combining marks, uppercase, drop unsupported characters, collapse spaces, trim, keep the first 5 words, keep the first 40 characters, trim; null when empty. `SummaryFallback.fallback(body)` returns the sanitized body or `NEW MESSAGE`.
    - Factor the "drop everything outside the Keyboard_Character_List plus space" step into a private helper shared with `FormatSanitizer` without changing `FormatSanitizer`'s public behavior.
    - _Requirements: 7.9, 7.10, 7.11, 7.12, 7.13_

  - [x]* 3.2 Write property test for the summary sanitizer
    - File: `test/core/summary_sanitizer_property_test.dart`
    - **Property 1: Summary sanitizer invariant and idempotence**
    - **Validates: Requirements 7.9, 7.11**

  - [x]* 3.3 Write property test for summary fallback determinism
    - File: `test/core/summary_fallback_property_test.dart`
    - **Property 2: Summary fallback determinism**
    - **Validates: Requirements 7.12, 7.13**

  - [x] 3.4 Create `ReaderVolumeAction` and a clamped index stepper
    - Add `core/reader_volume_action.dart` with `ReaderMode` and `decide` checking repeatCount, otherKeyDown, mode Summarizing, then direction, in that order.
    - Add `core/clamped_index.dart` with a pure `step(index, length, delta)` that never leaves 0 to length-1 and does not wrap. Return an absent index for an empty list.
    - _Requirements: 6.12, 6.15_

  - [x]* 3.5 Write property test for the reader volume action
    - File: `test/core/reader_volume_action_property_test.dart`
    - **Property 5: Reader volume action decision order**
    - **Validates: Requirements 6.12**

  - [x]* 3.6 Write property test for reader selection index
    - File: `test/core/reader_selection_index_property_test.dart`
    - **Property 6: Reader selection index invariant**
    - **Validates: Requirements 6.15**

  - [x] 3.7 Create `DestinationVolumeAction` and `ContactVolumeAction`
    - Add `core/destination_volume_action.dart` (repeat, otherKeyDown, direction) and `core/contact_volume_action.dart` (repeat, otherKeyDown, mode other than Contact_Page_Mode, direction). Reuse `core/clamped_index.dart` for option stepping.
    - _Requirements: 9.9, 9.20, 12.9_

  - [x]* 3.8 Write property test for the destination volume action
    - File: `test/core/destination_volume_action_property_test.dart`
    - **Property 7: Destination volume action decision order**
    - **Validates: Requirements 9.9**

  - [x]* 3.9 Write property test for the destination option index
    - File: `test/core/destination_option_index_property_test.dart`
    - **Property 8: Destination option index invariant**
    - **Validates: Requirements 9.20**

  - [x]* 3.10 Write property test for the contact volume action
    - File: `test/core/contact_volume_action_property_test.dart`
    - **Property 9: Contact volume action decision order**
    - **Validates: Requirements 12.9**

  - [x] 3.11 Create `MessageHapticSignatures`
    - Add `ui/message_haptic_signatures.dart` with `messageReady`, `destinationOpened`, `replySent`, `handoffLaunched`, `handoffReturned` and `actionFailed`, using the exact arrays of requirements 8.1 to 8.6 and the existing `HapticWaveform`.
    - _Requirements: 8.1, 8.2, 8.3, 8.4, 8.5, 8.6, 8.8_

  - [x] 3.12 Add the Kotlin `messageReady` cue constants
    - Add `MESSAGE_READY_TIMINGS` and `MESSAGE_READY_AMPLITUDES` (`[60, 50, 60, 50, 350]` and `[255, 0, 255, 0, 160]`) next to `HapticPatterns`, identical to the Dart builder.
    - _Requirements: 8.1, 8.11_

  - [x]* 3.13 Write property test for message cue distinctness
    - File: `test/ui/message_haptic_distinctness_property_test.dart`
    - Extend the shared distinctness helper of `keyboard_haptic_signatures_property_test.dart` to all sixteen cues and every existing pattern named in the design.
    - **Property 17: Message cue distinctness by timing alone**
    - **Validates: Requirements 8.7**

  - [x]* 3.14 Write property test for message cue shape
    - File: `test/ui/message_haptic_shape_property_test.dart`
    - Include the six exact-value assertions and the Kotlin-parity check of the `messageReady` arrays.
    - **Property 18: Message cue shape invariant**
    - **Validates: Requirements 8.8**

  - [x] 3.15 Create the message data models and `DestinationLabel`
    - Add `datamodels/incoming_message.dart` (no body field) and `datamodels/contact_entry.dart` (no phone number field), each with a strict non-throwing `tryParse` and `toJson`.
    - Add `datamodels/destination_option.dart` with `DestinationOptionKind` and a pure label builder: the option letter, plus the sender name reduced to supported characters and cut to 12 characters for Reply and Message_Sender.
    - _Requirements: 5.10, 9.12, 12.25, 14.11_

  - [x]* 3.16 Write property test for the Incoming_Message round trip
    - File: `test/datamodels/incoming_message_roundtrip_property_test.dart`
    - Malformed maps must return null and never throw.
    - **Property 15: Incoming_Message round trip**
    - **Validates: Requirements 14.11**

  - [x]* 3.17 Write property test for the contact page round trip
    - File: `test/datamodels/contact_entry_roundtrip_property_test.dart`
    - **Property 16: Contact page round trip**
    - **Validates: Requirements 12.32**

  - [x]* 3.18 Write property test for the destination label
    - File: `test/datamodels/destination_label_property_test.dart`
    - Generate empty, non-Latin and over-length sender names.
    - **Property 19: Destination label composition**
    - **Validates: Requirements 9.12**

  - [x] 3.19 Create `PolicyNavigationFilter`, `LegalUrls` and `DownloadUrls`
    - Add `core/policy_navigation_filter.dart`: parse with `Uri.tryParse`, deny on a parse failure or missing scheme, allow only scheme `https` and a host that equals (`==`, never `contains`) `pulse-nav.web.app` or `pulse-nav.firebaseapp.com`.
    - Add `core/legal_urls.dart` (`privacyPolicy`, `terms`) and `core/download_urls.dart` (`externalDownload` with the `[[OWNER: external_download_url]]` placeholder).
    - _Requirements: 21.10, 21.11, 22.16, 23.8, 23.9_

  - [x]* 3.20 Write property test for the policy navigation filter
    - File: `test/core/policy_navigation_filter_property_test.dart`
    - Include adversarial hosts (`pulse-nav.web.app.evil.example`, `evilpulse-nav.web.app`, upper-case host, port suffix) and the `http`, `javascript`, `file`, `intent` and `mailto` schemes.
    - **Property 22: Policy navigation filter allow-list**
    - **Validates: Requirements 23.8, 23.9**

  - [x] 3.21 Write the legal URL single-definition test
    - File: `test/website/legal_urls_usage_test.dart`. List `lib/**/*.dart` outside `core/legal_urls.dart` and fail, naming file and line, when either literal URL appears.
    - _Requirements: 22.16_

- [x] 4. Checkpoint - policy-safe base and pure cores
  - Run `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android` and `flutter analyze; flutter test` from `pulsenav`. Ensure all tests pass, ask the user if questions arise.

- [x] 5. Listener service, message bridge commands and summary path
  - [x] 5.1 Add the `SummarizeMessage` purpose, `SummaryPrompt` and `HybridTactileExtractor.summarizeMessage`
    - Add `SummarizeMessage` to `RequestPurpose`. Leave `ThinkingPolicy` unchanged so it falls through like Smart Glance.
    - Add `ai/SummaryPrompt.kt` (input capped at 500 characters, the message framed as untrusted data, output limit 64 tokens as a new constant).
    - Add `summarizeMessage(rawBody, cloudModel, mode)` to `HybridTactileExtractor`, reusing `preflight`, `clampMode`, `attempt`, `generateWithThinkingRetry`, the route event and `RouteLogFormatter` as `formatMessage` does. Return the raw model text or `NoResult`. Emit one route event and one log line with `purpose=summarizeMessage`, and no message text, sender or number in either. Wire it into `AiDelegate`, `HybridAiDelegate` and `NoOpAiDelegate`.
    - _Requirements: 7.1, 7.2, 7.3, 7.4, 7.5, 7.6, 7.7, 7.14, 7.15, 15.3_

  - [x] 5.2 Write Kotlin tests for the summary path
    - `HybridTactileExtractor.summarizeMessage` with `FakeHybridModelGateway`: success, cloud timeout then on-device fallback, `ONLY_ON_DEVICE` failure, offline pre-flight. Assert exactly one route event and one log line with `purpose=summarizeMessage` and no leaked text.
    - `SummaryPrompt.build` truncates to 500 characters and contains the untrusted-data rule. `ThinkingPolicy.forRequest(SummarizeMessage, name)` equals the Smart Glance result.
    - _Requirements: 7.3, 7.4, 7.14, 7.15, 15.3_

  - [x] 5.3 Create `AllowListStore`, `MessageListenerService` and the manifest entry
    - Add `notifications/AllowListStore.kt` with the default allow-list and the on/off states in shared preferences.
    - Add `notifications/MessageListenerService.kt`: on posted, parse, `MessageStore.addOrDedupe`, best-effort `messageReady` cue through `TactileReaderHaptics` built from `applicationContext` (try/catch, no bridge dependency), then an emit through a late-bound bridge hook that is a no-op when no sink exists. On removed, drop reply actions and emit `messageRemoved`. On connect and disconnect, set `MessageStore.connected` and emit `listenerState`.
    - Declare exactly one service with `android:permission="android.permission.BIND_NOTIFICATION_LISTENER_SERVICE"`, `exported`, `enabled` and the single intent filter. Re-run the task 1.2 test.
    - _Requirements: 1.3, 4.1, 4.2, 4.3, 4.4, 4.14, 5.7, 8.11, 14.2, 16.4_

  - [x] 5.4 Add the message commands to `PulseNavBridge`
    - Add `getNotificationAccessState`, `openNotificationAccessSettings`, `openAppInfoSettings`, `rebindListener`, `getAllowedApps`, `setAllowedApps`, `listMessages`, `getMessageText`, `markRead`, `clearMessages` and `summarizeMessage` to `dispatch`, each validated by `ArgValidator`, run off the main thread where needed, and replied to exactly once.
    - `BridgeFactory` wires them to the `MessageStore` singleton, so a backlog collected while the engine was detached is visible at once. `summarizeMessage` reads the body from the store, replies `{summary, route}` within 12000 ms, and cancels in `shutdownHardware()`. Emit the three event types with no body, number or name.
    - Call `MessageStore.onNotificationAccessRevoked()` when access is revoked.
    - _Requirements: 4.13, 5.7, 5.9, 5.10, 7.2, 7.8, 7.16, 14.2, 14.4, 14.5, 14.6, 14.7, 14.12, 14.13, 16.2_

  - [x] 5.5 Write Kotlin tests for the message bridge commands
    - Invalid arguments, one reply per call, unknown id behaviors (`getMessageText` null, `markRead` false, `summarizeMessage` `{summary: null}`), event payloads without text, and the store backlog visible after a bridge is constructed.
    - _Requirements: 5.10, 14.2, 14.6, 14.10, 14.12, 14.13_

  - [x] 5.6 Add the message methods to `NativeBridgeService` and `FakeNativeBridge`
    - Add typed methods for every command of task 5.4, validating arguments in Dart first and mapping `PlatformException` and `MissingPluginException` to the existing typed exceptions. Parse results with the strict `tryParse` models.
    - Add a typed stream for `messagePosted`, `messageRemoved` and `listenerState` beside `volumeKeyEvents`.
    - Extend `FakeNativeBridge` with `listMessagesReply`, `getMessageTextReply`, `summarizeMessageReply`, call lists and a controllable event stream, in the `formatMessageReply` style.
    - _Requirements: 14.1, 14.3, 14.4, 14.8, 14.9_

  - [x] 5.7 Write unit tests for the message methods of `NativeBridgeService`
    - With `setMockMethodCallHandler`: success payloads, `invalid_arguments` mapping, a missing plugin, malformed result maps returning null, and the event stream parsing.
    - _Requirements: 14.3, 14.8, 14.9_

- [x] 6. Checkpoint - listener, store and bridge
  - Run `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android` and `flutter analyze; flutter test` from `pulsenav`. Ensure all tests pass, ask the user if questions arise.

- [x] 7. Setup, consent and reader screens
  - [x] 7.1 Create `MessageConsentNotifier` and the disclosure constants
    - Add `providers/message_consent_provider.dart`: `AiSummaryConsent { unanswered, on, off }` in `SharedPreferences`, stored with the `disclosureVersion` hash of the compiled Prominent_Disclosure string. A version mismatch resets consent to unanswered and the recipient-assist switch to off. Add `inferenceModeFor(consent)` (`on` gives `PREFER_ON_DEVICE`, otherwise `ONLY_ON_DEVICE`).
    - Add the Prominent_Disclosure and Contacts_Disclosure strings as constants with the exact text of requirement 15.
    - _Requirements: 3.7, 3.14, 3.15, 3.8, 15.8, 15.10, 15.14_

  - [x] 7.2 Create `MessageReaderNotifier` and `MessageReaderState`
    - Add `providers/message_reader_provider.dart`: `open` and `close` manage `setVolumeKeysActive`, `setKeepScreenOn` and the `volumeKeyEvents` subscription; volume keys use `ReaderVolumeAction.decide`, the clamped index and the Quick_Scroll_Debounce through the existing `keyboardTimerFactoryProvider` and `keyboardClockProvider`.
    - Opening selects the newest unread message and, after `readyPattern()` and one inter-letter gap, summarizes it with no tap. Summaries use `summarizeMessage` with the consent-derived mode, a 12000 ms deadline, `SummarySanitizer`, a generation counter that discards late replies, `SummaryFallback` plus `offlineFallback()` on failure, and a per-message cache cleared on `clearMessages` and eviction. Mark messages read after playback and refresh through `listMessages` on resume and on events.
    - Wrap every haptic call so a failure never blocks a state change.
    - _Requirements: 6.1, 6.2, 6.3, 6.5, 6.9, 6.10, 6.11, 6.12, 6.15, 6.18, 7.2, 7.8, 7.15, 7.16, 7.18, 7.25, 8.10, 8.13_

  - [x] 7.3 Write unit tests for the consent and reader notifiers
    - Tri-state persistence across restart, reset on a disclosure version change, mode derivation, volume keys while Summarizing, debounce start, cached summary replay with no request, late reply discarded, fallback paths, no summary request on arrival, and revocation handling.
    - _Requirements: 3.8, 3.14, 6.5, 6.9, 6.12, 7.2, 7.15, 7.16, 7.18, 15.10, 16.2_

  - [x] 7.4 Create `NotificationSetupScreen`
    - Add `ui/screens/notification_setup_screen.dart` in the reading order of the design: Prominent_Disclosure, the two consent Pill_Controls ("Use AI summaries" with a Recommended marker, "Keep messages on this phone"; neither preselected nor focused), the "AI summaries" switch after an answer, access state with "Open settings", restricted-settings help with "Open App info", Xiaomi/Redmi help, the allow-list switches, and no "Done" control.
    - A consent press writes the notifier within 500 ms. When Notification_Access is on, pop and push `MessageReaderScreen` within 500 ms. When it is off, stay, announce "AI summaries: on" or "off" in a live region and move focus to "Open settings". Back records no answer. Refresh state on app resume.
    - Leave the Contacts section and the policy Pill_Controls to tasks 10.6 and 12.7.
    - _Requirements: 3.1, 3.2, 3.3, 3.4, 3.5, 3.6, 3.7, 3.9, 3.10, 3.11, 3.12, 3.13, 3.14, 3.15, 4.2, 4.16, 15.8, 15.11_

  - [x] 7.5 Create `MessageReaderScreen`
    - Add `ui/screens/message_reader_screen.dart`: message rows, selection, "Unread: N", "Clear messages", the revocation text with "No messages yet", the "Reader is not connected" state with a "Reconnect" control calling `rebindListener`, `readyPattern()` on open, a double tap or "Reply" opening `TactileKeyboardScreen` with the Reply_Target, a Back_Control, semantics labels, live-region announcements, and a 360 dp / 200% font layout across three palettes.
    - Never set `volumeKeysActive` except while this screen is shown.
    - _Requirements: 6.1, 6.2, 6.4, 6.6, 6.7, 6.8, 6.13, 6.14, 6.16, 6.17, 6.18, 16.1, 16.2, 16.3, 16.4, 16.5, 17.1, 17.2, 17.3, 17.4, 17.5_

  - [x] 7.6 Add the "Messages" card to `CalibrationScreen`
    - Insert the card directly below the "Tactile keyboard" card with an "Access on" or "Access off" Status_Chip, "Unread: N", and an "Open messages" Pill_Control (56 dp minimum) guarded by the 500 ms double-push rule. Refresh on app resume within 1000 ms through a `messagesCardStateProvider`.
    - Route to `NotificationSetupScreen` when access is off or consent is unanswered, otherwise to `MessageReaderScreen`.
    - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.10, 2.11_

  - [x] 7.7 Write widget tests for the setup screen, reader screen and Messages card
    - `NotificationSetupScreen`: the disclosure text equals `docs/play-data-disclosure.md` character for character, no preselection, Back records no answer, either choice pops to the reader when access is on, and stays with focus on "Open settings" when it is off, the switch appears only after an answer, no "Done" control.
    - `MessageReaderScreen`: row rendering, volume keys with the debounce, double tap navigation with the Reply_Target, "Clear messages", semantics and live regions, layout at 360 dp and 200% font in portrait and landscape across three palettes.
    - `CalibrationScreen`: card order, chip and unread refresh, gating, one push per 500 ms.
    - _Requirements: 2.1, 2.4, 2.10, 2.11, 3.7, 3.14, 6.4, 6.5, 6.9, 6.13, 15.9, 17.1_

- [x] 8. Checkpoint - MVP read path
  - Run `flutter analyze; flutter test` from `pulsenav` and `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`. Ensure all tests pass, ask the user if questions arise.

- [x] 9. Keyboard Destination_Mode: Reply, SMS compose, Share
  - [x] 9.1 Create `ReplySender` and `HandOffLauncher`
    - Add `notifications/ReplySender.kt`: build the `RemoteInput` result intent and call `PendingIntent.send`, returning `Handed`, `NoReplyAction`, `Expired` (on `PendingIntent.CanceledException`) or `Failed` (other exception or over 1500 ms). Never throw past the boundary.
    - Add `notifications/HandOffLauncher.kt`: `launchSmsCompose` with `ACTION_SENDTO` `smsto:<number>` and `sms_body`, and `shareText` with an `ACTION_SEND` chooser. Return `Launched`, `NoApp` or `Failed`. Use a small seam for `PendingIntent` and `startActivity` so both are testable.
    - _Requirements: 10.1, 10.2, 10.3, 10.4, 10.5, 10.12, 11.3, 11.4, 11.5, 11.6, 11.7, 11.8_

  - [x] 9.2 Add `sendReply`, `launchSmsCompose` and `shareText` to `PulseNavBridge`
    - Dispatch the three commands behind `ArgValidator` and one shared `ConfirmationLedger`, replying `duplicate` to a repeated id with no side effect. Resolve the SMS recipient from `messageId` (the stored derived number), `contactToken` or `contactEntry`, replying `no_number` when none resolves.
    - Reply `{result}` within 2000 ms with the values of the contract table. Log no text or number. Add the `MainActivity` resume hook that lets Dart play `handoffReturned()` when the app returns to the foreground after a hand-off.
    - _Requirements: 10.5, 10.6, 10.7, 10.8, 10.12, 11.1, 11.5, 11.15, 11.16, 11.17, 14.4, 14.12, 14.13_

  - [x] 9.3 Write Kotlin tests for reply and hand-off
    - `ReplySender` and `HandOffLauncher` with fake seams for every result. Bridge tests for invalid arguments, `duplicate`, `no_reply_action`, `no_number`, one reply per call, and no logged text or number.
    - _Requirements: 10.5, 10.7, 10.12, 11.5, 11.6, 11.16, 14.12_

  - [x] 9.4 Add `sendReply`, `launchSmsCompose` and `shareText` to `NativeBridgeService` and the fake
    - Typed result enums, Dart-side argument validation and typed exceptions. Extend `FakeNativeBridge` with `sendReplyReply`, `launchSmsComposeReply`, `shareTextReply` and call lists.
    - _Requirements: 10.6, 11.15, 14.1, 14.3, 14.8_

  - [x] 9.5 Extend `KeyboardMode`, `KeyboardState` and `KeyboardReducer` for Destination_Mode
    - Add `destination` to `KeyboardMode`. Add `replyTarget`, `destinationOptions`, `currentOptionIndex` and a monotonically increasing `confirmationId` to `KeyboardState`.
    - Add the destination events and effects from the design. `_review` gains the long-press branch to `destination` with the `destinationOpened()` cue, and a new `_destination` function handles option stepping with `DestinationVolumeAction`, swipe left back to Review, single tap replay of the Destination_Label, and double tap producing one Send_Attempt effect with a fresh Confirmation_Id.
    - Build options by the availability rules (Reply only with a Reply_Action, Message_Sender only with a derived number, the newest can-reply message when there is no preset target, Contact and Share always) with the Destination_Label of task 3.15. Every existing Compose, Formatting and Review transition keeps its current behavior.
    - _Requirements: 9.1, 9.2, 9.3, 9.4, 9.5, 9.6, 9.7, 9.8, 9.9, 9.10, 9.11, 9.12, 9.13, 9.14, 9.15, 9.16, 9.17, 9.18, 9.19, 9.20, 9.21, 9.22, 9.23_

  - [x]* 9.6 Write property test for the Destination_Mode state machine
    - File: `test/providers/keyboard_destination_reducer_property_test.dart`
    - Assert no format request outside Compose, a Send_Attempt effect only on a double tap with a non-empty option list, and the option index never leaving its range.
    - **Property 8: Destination option index invariant** (applied through the reducer)
    - **Validates: Requirements 9.13, 9.20, 9.23**

  - [x] 9.7 Extend `KeyboardNotifier` with the Destination_Mode flow
    - Accept an optional Reply_Target when `TactileKeyboardScreen` opens from the reader. Show "Replying to <sender>" or "No message to reply to".
    - Turn the Send_Attempt effect into `sendReply`, `launchSmsCompose` or `shareText`. Play `handoffLaunched()` and start the Intent after the cue ends (within 1000 ms). On `handed` play `replySent()` and return to Compose with a cleared buffer. On `launched` wait for resume, play `handoffReturned()` and return to Review with the Formatted_Message unchanged. On `failed`, `duplicate`, `expired`, `no_reply_action`, `no_number` or `no_app` play `actionFailed()`, keep the buffer and message, and remove an expired Reply option for the session.
    - Call `stopHaptics()` before each cue and announce state changes through live regions.
    - _Requirements: 2.12, 9.2, 9.13, 9.14, 9.15, 9.16, 9.17, 9.18, 9.19, 9.21, 9.22, 10.6, 10.8, 10.9, 10.10, 10.11, 10.13, 11.9, 11.13, 11.14, 11.15, 11.18, 11.19, 16.10_

  - [x] 9.8 Update the gesture surface and `TactileKeyboardScreen` for Destination_Mode
    - In `TactileKeyboardSurface`, route single tap, double tap and swipe left in `destination` through the Review-shaped callbacks, renamed by the screen. Add no new pointer or timer logic.
    - In `TactileKeyboardScreen`, show the option list with the current option highlighted, the Destination_Label as Morse tiles, the Review instruction text "Double tap to show. Hold to send. Swipe left to edit.", and the semantics labels ("Reply to <sender>", "Message <sender>", "Choose contact", "Share"). Handle the 800 ms long press in Review.
    - _Requirements: 9.1, 9.2, 9.3, 9.9, 9.12, 9.19, 17.1, 17.2, 17.6, 17.7_

  - [x] 9.9 Write unit and widget tests for Destination_Mode
    - Notifier tests with `FakeNativeBridge`: each Send_Attempt result, the Confirmation_Id increment, expired Reply removal, the hand-off cue ordering and the return to Review.
    - Widget tests: long press in Review opens Destination_Mode, double tap selects, swipe left returns, option availability rules, volume keys step options, semantics labels, and the two-finger tap and volume keys stay ignored in Review.
    - _Requirements: 9.1, 9.2, 9.9, 9.12, 9.13, 9.16, 9.18, 9.21, 10.9, 11.9_

- [x] 10. Tactile Contact page and system picker fallback
  - [x] 10.1 Create `ContactDirectory`, the permission and pick coordinators, and the contact bridge commands
    - Add `notifications/ContactDirectory.kt`: build once per list lifetime with a `ContactsContract` query (names, starred flag, phone numbers), order with `ContactOrdering` using the senders of recent messages, cap 200, page of 4 with an opaque `Contact_Token` per entry. Names and numbers stay in Kotlin memory.
    - Add a contact permission coordinator (one pending request, a second caller gets `denied` with no second dialog) and a pick coordinator wired to an `ActivityResultLauncher` in `MainActivity` for `ACTION_PICK` (one-row read, 5 minute Recipient_Token, `failed` on an empty row, a second caller gets `cancelled`).
    - Add `getContactPermissionState`, `requestContactPermission`, `listContactPage` (`no_permission` and `failed` as statuses, `invalid_arguments` for an out-of-range page), `pickContact` and `clearContactList` to `PulseNavBridge`. Log no name, label or number.
    - _Requirements: 1.7, 1.10, 11.9, 11.10, 11.11, 11.12, 11.22, 12.1, 12.2, 12.3, 12.4, 12.5, 12.6, 12.7, 12.10, 12.21, 14.14, 14.15, 14.16, 14.17_

  - [x] 10.2 Write Kotlin tests for the contact bridge commands
    - Fake `ContentResolver` and coordinators: permission states, page results and the `no_permission` status, directory built once per list lifetime, `clearContactList`, the second concurrent `pickContact` and `requestContactPermission`, an expired Recipient_Token, and no logged names or numbers.
    - _Requirements: 11.22, 12.2, 12.10, 12.21, 14.14, 14.15, 14.16, 14.17_

  - [x] 10.3 Add the contact methods to `NativeBridgeService` and the fake
    - Typed methods and result models for `getContactPermissionState`, `requestContactPermission`, `listContactPage`, `pickContact` and `clearContactList`. Extend `FakeNativeBridge` with the matching replies and call lists.
    - _Requirements: 12.32, 14.1, 14.3, 14.8_

  - [x] 10.4 Extend the reducer and notifier with `ContactPageMode`
    - Add `contactPage` to `KeyboardMode` and the contact fields and events of the design. A double tap on Contact in Destination_Mode with READ_CONTACTS granted loads page 1 and plays its Morse after an inter-letter gap. Without the permission, call `pickContact` and use its Recipient_Token for `launchSmsCompose`.
    - Page with `ContactVolumeAction` and the Quick_Scroll_Debounce, single tap on a quadrant replays that entry label, empty quadrant tap replays nothing, double tap sends with a fresh Confirmation_Id, swipe left returns to Destination_Mode. On revocation (`no_permission` or a failed `getContactPermissionState` on resume) return to Destination_Mode within 500 ms, clear the list, play `actionFailed()` and use the picker next time.
    - Call `clearContactList` when the screen closes, with `stopHaptics()` and the debounce cancelled.
    - _Requirements: 11.9, 12.8, 12.9, 12.11, 12.12, 12.13, 12.15, 12.16, 12.17, 12.18, 12.19, 12.20, 12.21, 12.22, 16.12, 16.13, 16.14_

  - [x] 10.5 Update `TactileKeyboardScreen` for Contact_Page_Mode
    - Show four Contact_Entries per page in the quadrants with name text and Morse label tiles, the page indicator, and the semantics labels "<name>, contact <n> of <total>" with live-region announcements on mode start, page change and mode end. Add "Contacts could not be read" and "No contacts with phone numbers" states.
    - _Requirements: 12.7, 12.23, 12.24, 12.26, 12.27, 17.13_

  - [x] 10.6 Add the Contacts section to `NotificationSetupScreen`
    - Show the Contacts_Disclosure as a focusable text read before "Allow contacts", the "Allow contacts" Pill_Control that requests READ_CONTACTS only after the press (the only place that requests it), the granted, denied and blocked states with an "Open App info" path when blocked, independent of the AI summary consent.
    - _Requirements: 1.10, 3.16, 3.17, 3.18, 3.19, 3.20, 3.21, 3.22, 3.23, 3.24, 3.25, 15.14_

  - [x] 10.7 Write unit and widget tests for the contact flow
    - Reducer and notifier tests with `FakeNativeBridge`: paging, send, revocation, picker fallback and the `clearContactList` call on close.
    - Widget tests: Contact page layout and semantics at 360 dp and 200% font scale, and the Contacts section permission-state transitions and disclosure order.
    - _Requirements: 3.16, 3.17, 3.22, 12.9, 12.18, 12.22, 12.23, 16.14_

- [x] 11. Checkpoint - Send paths and Contact page
  - Run `flutter analyze; flutter test` from `pulsenav` and `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`. Ensure all tests pass, ask the user if questions arise.

- [x] 12. Policy pages, hosting, Project_Website and in-app Policy_Viewer_Screen
  - [x] 12.1 Write the static Policy_Pages
    - Add `pulsenav/web/privacy/index.html` and `pulsenav/web/terms/index.html`: plain semantic HTML, no `<script>`, no external link, font or analytics tag, inline styles only, the three palettes by `prefers-color-scheme` and `prefers-contrast` with `max-width: 42rem` reflow.
    - Privacy: identification and `[[OWNER: contact_email]]`, the Prominent_Disclosure and Contacts_Disclosure character for character, the plain-language summary, the existing app data with purpose and retention, one deletion method, and the data-safety block between `data-safety-answers:start` and `end` comments. Terms: acceptable use, not a medical or safety device, AI output can be wrong, no uptime guarantee, and the `[[OWNER: ...]]` placeholders.
    - _Requirements: 22.1, 22.2, 22.3, 22.4, 22.5, 22.6, 22.7, 22.8, 22.9, 22.17_

  - [x] 12.2 Write `docs/play-data-disclosure.md`
    - Document each data type the feature touches with destination, purpose and retention, the Prominent_Disclosure and Contacts_Disclosure texts, the Data safety answers table, the contact names and numbers as processed on the device only, the same `data-safety-answers` block as the policy page, and the Play Console privacy policy URL.
    - _Requirements: 15.1, 15.2, 15.8, 15.9, 15.14, 15.19, 22.5, 22.16_

  - [x] 12.3 Add the `hosting` section to `firebase.json`
    - Add `public: pulsenav/build/web`, `cleanUrls`, `trailingSlash: false`, a catch-all rewrite to `/index.html` (no rewrite whose source matches `/privacy` or `/terms`), the cache headers and the security headers with the Content-Security-Policy of the design. Leave the `firestore`, `remoteconfig` and `auth` keys unchanged and add no `predeploy` hook.
    - _Requirements: 22.10, 22.11, 22.12, 22.13, 22.14_

  - [x] 12.4 Create the deploy check script
    - Add `pulsenav/tool/check_web_build.dart`: walk `build/web` and exit nonzero, printing the path, when any `.apk` or `.aab` exists or when any file under `privacy/` or `terms/` contains `[[OWNER:`. Document the build, check, deploy sequence (`flutter build web -t lib/main_web.dart --release --no-web-resources-cdn`, `dart run tool/check_web_build.dart`, `firebase deploy --only hosting`) in `pulsenav/README.md`.
    - _Requirements: 22.14, 22.15, 22.17_

  - [x] 12.5 Create the Web_Entry_Point and the Project_Website
    - Add `lib/main_web.dart` (calls `usePathUrlStrategy()` and `runApp(const WebsiteApp())`, nothing from `lib/services`, bridge-backed providers, Firebase or camera). Add `website/website_app.dart`, `website/router.dart` (unknown routes show Home), `website/footer.dart` (exactly the two `LegalUrls` links on every page) and pages Home, Features, How it works, Privacy summary and Download (external link only, no APK).
    - Write `test/website/claims.txt` with the reviewed claims. Add the `kIsWeb` guard at the top of `main()` in `lib/main.dart` that runs `WebsiteApp` and returns before `Firebase.initializeApp`. The Android startup path is unchanged.
    - _Requirements: 21.1, 21.2, 21.3, 21.4, 21.5, 21.6, 21.7, 21.8, 21.9, 21.10, 21.11, 21.15, 21.16_

  - [x] 12.6 Create `PolicyViewerScreen`
    - Add `ui/screens/policy_viewer_screen.dart` with `PolicyDocument`, an injectable `WebViewControllerFactory`, `JavaScriptMode.disabled`, `clearCookies` and `clearLocalStorage` before the first load and in `dispose`, `setTextZoom` from the text scaler, `onNavigationRequest` calling `PolicyNavigationFilter`, an offline pre-check through `connectivityCheckProvider`, an 8000 ms fallback `Timer`, and one idempotent `_fallbackToBundled()` that loads `web/<document>/index.html` through `loadFlutterAsset` and announces "Showing offline copy".
    - Show "This document is unavailable" with a working Back_Control when the bundled copy also fails. Add a `PopScope` and a 56 dp Back_Control. The screen never sets `volumeKeysActive` or calls other bridge commands.
    - Declare `web/privacy/index.html` and `web/terms/index.html` directly as Flutter assets in `pubspec.yaml` (no copy step).
    - _Requirements: 23.3, 23.4, 23.5, 23.6, 23.7, 23.8, 23.9, 23.10, 23.11, 23.12, 23.13, 23.14, 23.15, 23.19_

  - [x] 12.7 Add the policy entry points
    - Add the "Privacy and terms" card as the last card of the Tune tab (after "Messages", before the debug card, independent of `kDebugMode`) with full-width "Privacy policy" and "Terms and conditions" controls and the 500 ms double-push guard using the injected clock.
    - Add a "Read the privacy policy" Pill_Control to `NotificationSetupScreen` directly after the Prominent_Disclosure and directly after the Contacts_Disclosure without changing the TalkBack order or touching consent or permission state.
    - _Requirements: 23.1, 23.2, 23.18_

  - [x] 12.8 Write the policy page disclosure test
    - File: `test/website/policy_pages_disclosure_test.dart`. Read both HTML files as text. Assert both disclosures appear character for character after entity decoding and whitespace normalization, and the `data-safety-answers` block equals the one in `docs/play-data-disclosure.md`.
    - _Requirements: 15.9, 22.4, 22.5_

  - [x] 12.9 Write the hosting and deploy check tests
    - `test/hosting/firebase_json_test.dart`: assert `public`, `cleanUrls`, `trailingSlash` and `ignore`, no rewrite source matching `/privacy` or `/terms`, no `predeploy`, and (when a build exists) both policy files under `build/web`.
    - `tool/check_web_build_test.dart`: the two failure conditions against a scratch directory fixture.
    - _Requirements: 22.10, 22.11, 22.14, 22.15, 22.17_

  - [x]* 12.10 Write the web entry point import graph test
    - File: `test/website/import_graph_test.dart`. Walk the transitive imports of `lib/main_web.dart` with a regex walker and assert no path or import string matches `native_bridge_service`, `firebase_`, `cloud_firestore`, `package:camera`, `dart:io`, `webview_flutter` or `lib/services/`.
    - **Property 21: Web entry point import graph exclusion**
    - **Validates: Requirements 21.2**

  - [x]* 12.11 Write the bundled policy copy byte-identity test
    - File: `test/website/policy_bundle_identity_test.dart`. For privacy and terms, compare the bytes loaded through `rootBundle` with the repository source file (a plain equality assertion over the two documents).
    - **Property 23: Bundled policy copy byte-identity**
    - **Validates: Requirements 23.6**

  - [x] 12.12 Write the Project_Website tests
    - `claims_test.dart` (every visible sentence must be in `claims.txt`), `pages_render_test.dart` (five pages at 360, 768 and 1280 dp, 100% and 200% text scale, three palettes, no overflow, 48 dp hit areas, keyboard reachability), and `footer_links_test.dart` (exactly the two `LegalUrls` links per page).
    - _Requirements: 21.9, 21.12, 21.13, 21.14, 21.16_

  - [x] 12.13 Write widget tests for `PolicyViewerScreen`
    - With a fake `WebViewPlatform` and `fake_async`: the 8000 ms timer versus `onPageFinished` versus `onWebResourceError` race, the offline-at-open shortcut, the live-region texts, the bundled copy failure state, Back_Control and `PopScope`, and `JavaScriptMode.disabled`.
    - _Requirements: 23.5, 23.7, 23.10, 23.12, 23.19_

  - [x] 12.14 Write widget tests for the policy entry points
    - "Privacy and terms" card position and semantics, the 500 ms guard, and the setup screen "Read the privacy policy" placement without any effect on consent or permission state.
    - _Requirements: 23.1, 23.2, 23.18_

- [x] 13. Checkpoint - policy pages and website
  - Run `flutter analyze; flutter test` from `pulsenav`, `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`, and `dart run tool/check_web_build.dart` after `flutter build web -t lib/main_web.dart --release --no-web-resources-cdn`. Ensure all tests pass, ask the user if questions arise.

- [x] 14. Update the existing specs and the bridge skill
  - [x] 14.1 Apply the "Changes Needed in Existing Specs" edits
    - Edit `.kiro/specs/tactile-keyboard` requirements and design: 10.5 and 10.6 (long press in Review enters Destination_Mode, new instruction text), 12 (six Message_Cues, sixteen-cue distinctness), 14.10 and 1.1 (Messages card below "Tactile keyboard"). Mark the Phase 2 AccessibilityService paragraph as superseded.
    - Edit `.kiro/specs/pulsenav-tactile-reader`: 1.11 (Message_Reader_Screen sets `volumeKeysActive`), 1.7 to 1.11 (new commands and events), permission lists gain the optional READ_CONTACTS exception, `lib/main.dart` gains the `kIsWeb` guard, and the "Privacy and terms" card is last on the Tune tab.
    - Add the new commands and events to section 1 of `.kiro/skills/pulsenav-flutter-kotlin-bridge/SKILL.md` so both lists stay consistent. Change no other requirement.
    - _Requirements: 14.1, 14.4, 14.5, 23.1 (Changes Needed in Existing Specs items 1 to 10)_

- [x] 15. Final checkpoint - MVP complete
  - Run `flutter analyze; flutter test` from `pulsenav` and `.\gradlew.bat :app:testDebugUnitTest` from `pulsenav\android`, then the manual device check on the test phone listed in the design Testing Strategy. Ensure all tests pass, ask the user if questions arise.

- [ ] 16. STRETCH (optional, cut first): AI recipient assist and Tactile IME
  - [ ]* 16.1 Add the Kotlin recipient assist
    - Add `RequestPurpose.ResolveRecipient`, `ai/RecipientPrompt.kt` (numbered sender names, untrusted-data framing), a pure `RecipientAssistValidator` (an index 1 to 5 that exists, or `NONE`), `ArgValidator.resolveRecipient` (`text` 1 to 100) and the `resolveRecipient` command with a 12000 ms limit. It uses only sender names from notifications, never contacts-provider data, and never blocks the deterministic Destination_Mode paths.
    - _Requirements: 13.1, 13.2, 13.3, 13.4, 13.5, 13.12, 13.14_

  - [ ]* 16.2 Write Kotlin tests for the recipient assist
    - Validator index-or-`NONE` behavior and idempotence, prompt framing, extractor cases with `FakeHybridModelGateway`, and bridge argument validation.
    - _Requirements: 13.4, 13.5, 13.12, 13.14_

  - [ ]* 16.3 Add the Dart recipient assist and its switch
    - Add `resolveRecipient` to `NativeBridgeService` and the fake, the "AI recipient assist" switch (default off, shown with its own consent text, reset on a disclosure version change) on `NotificationSetupScreen`, and the optional step in `KeyboardNotifier` that preselects a Reply_Target without delaying Destination_Mode.
    - _Requirements: 13.6, 13.7, 13.8, 13.9, 13.10, 13.11, 13.12, 15.10_

  - [ ]* 16.4 Add the Tactile IME service
    - Add `TactileIme : InputMethodService` with `BIND_INPUT_METHOD`, the `android.view.im` meta-data resource and an `IME_Input_View` of four Quadrants. Reuse the pager, character list, gesture rules, Format_Request, Format_Sanitizer and Keyboard_Cues with its own separate buffer instances. Commit through `InputConnection.commitText` and send through `IME_ACTION_SEND`, guarded by `EditorInfo` password and incognito flags. No Destination_Mode, Show_Screen or Hand_Off, no audio, no microphone.
    - _Requirements: 18.1, 18.2, 18.3, 19.1, 19.2, 19.7, 19.8, 19.10, 20.1, 20.3, 20.5, 20.8_

  - [ ]* 16.5 Write tests for the Tactile IME
    - A fake `InputConnection` test for commit, send, the empty, over-120 and unsupported-character rejections, and the password-field guard. A parity assertion with the in-app keyboard timing arrays, a privacy test that no text leaves the process except through Format_Request, and the merged-manifest test re-run.
    - _Requirements: 19.8, 19.10, 20.3, 20.5, 20.8, 20.9_

## Notes

- Tasks marked with `*` are optional and can be skipped. Task 16 (STRETCH) is optional as a whole and is cut first (requirements 18 to 20, then 13). Requirement 12 (Contact page) is cut before the `ACTION_PICK` fallback of requirement 11.
- Every correctness property of the design has its own `*` sub-task: Properties 1 to 23 map to tasks 3.2, 3.3, 2.6, 2.7, 3.5, 3.6, 3.8, 3.9 and 9.6, 3.10, 2.11, 2.12, 2.13, 2.9, 1.5, 3.16, 3.17, 3.13, 3.14, 3.18, 2.2, 12.10, 3.20 and 12.11.
- `kiri_check` and Kotest property tests use at least 100 examples.
- Re-run the merged-manifest test (task 1.2) after tasks 5.3, 12.6 and 16.4.
- The requirements and design documents are final and must not be edited.
- This workflow only creates planning artifacts. Start tasks by opening this file and choosing "Start task" next to a task item.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1.1", "1.3", "2.1", "2.3", "2.5", "2.8", "2.10", "3.1", "3.4", "3.11", "3.12", "3.19", "12.3", "12.4"] },
    { "id": 1, "tasks": ["1.2", "1.4", "2.2", "2.4", "2.6", "2.7", "2.9", "2.11", "2.12", "2.13", "3.2", "3.3", "3.5", "3.6", "3.7", "3.13", "3.14", "3.15", "3.20", "3.21", "12.5", "12.9"] },
    { "id": 2, "tasks": ["1.5", "3.8", "3.9", "3.10", "3.16", "3.17", "3.18", "5.1", "5.3", "5.6", "9.5", "12.10", "12.12"] },
    { "id": 3, "tasks": ["5.2", "5.4", "5.7", "7.1", "9.1", "9.4", "9.6"] },
    { "id": 4, "tasks": ["5.5", "7.2", "7.4", "9.2", "9.7", "10.3", "12.2"] },
    { "id": 5, "tasks": ["7.3", "7.5", "9.3", "9.8", "10.1", "10.4", "10.6", "12.1"] },
    { "id": 6, "tasks": ["7.6", "9.9", "10.2", "10.5", "12.6", "12.8"] },
    { "id": 7, "tasks": ["7.7", "10.7", "12.7", "12.11", "12.13", "16.1"] },
    { "id": 8, "tasks": ["12.14", "14.1", "16.2", "16.3"] },
    { "id": 9, "tasks": ["16.4"] },
    { "id": 10, "tasks": ["16.5"] }
  ]
}
```
