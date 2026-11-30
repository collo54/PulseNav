# Requirements Document

## Introduction

The Tactile Keyboard lets a Deafblind user write a short message with the phone alone: the screen, the volume keys and the vibration motor. The user finds a character by touch, feels it as vibrotactile Morse, adds it to a message, asks AI to restore spaces and punctuation, confirms the result by feel, and then shows the message to a sighted, hearing person nearby. The full problem statement and the long-term architecture are in [reference-architecture.md](reference-architecture.md).

This spec covers Phase 1 only: an in-app Tactile_Keyboard_Screen inside PulseNav, which can be built in about one day. It reuses the Morse_Codec, the Haptics_Engine, the Haptic_Signatures, the Hybrid_Extractor gateway of Firebase AI Logic (`PREFER_ON_DEVICE` with cloud fallback), App Check and the Flat_Editorial_Style of the main spec. It adds no Firestore data and no Remote Config key.

This spec extends the main spec in `.kiro/specs/pulsenav-tactile-reader` (the Main_Spec) and leaves that spec unchanged. Where this spec and the Main_Spec disagree, this spec says so, and the Main_Spec needs the update listed below.

### Changes Needed in the Main_Spec

1. Main_Spec requirement 1.11 says that only Live_Reader_Screen sets volumeKeysActive to true. Requirement 14 of this spec also activates the volume keys on the Tactile_Keyboard_Screen. Main_Spec 1.11 and the matching text in its design (the "only Live Reader sets it" sentence) and tasks (Calibration_Screen and Live_Reader_Screen tasks) need that exception.
2. Main_Spec requirement 4.6 says account-linking controls appear "only in the Settings screen and the Caregiver Decks screen". Requirement 1 of this spec removes the linking entry from the Calibration_Screen, so linking remains on the Caregiver Decks screen only. Main_Spec 4.6 and its task 3.15 (which says "Show account-linking controls only in Settings and the Caregiver Decks screen") need that wording change.
3. The Calibration_Screen of the Main_Spec gains one card and loses one card (requirement 1 of this spec).

### Open Design Risk

On Android with gesture navigation, a swipe that starts within a few dp of the left or right screen edge can trigger the system back gesture. The design phase has to decide how the delete swipe of requirement 7 avoids this (for example through system gesture exclusion).

### Out of Scope (Future Work, Phase 2)

> **Superseded** by the incoming-message-reader spec: the notification path (`NotificationListenerService`) replaces the AccessibilityService path, which that spec excludes.

Phase 2 is not part of this spec. It would add a system-wide keyboard (`InputMethodService`), an `AccessibilityService` that reads a screenshot or the screen node tree to summarize the latest incoming message, and a `NotificationListenerService` for incoming alerts. On phones without an on-device AI model, Phase 2 would send incoming personal messages to the cloud, which is a privacy concern that needs its own decision before Phase 2 starts. Phase 1 sends only text that the user typed in the app.

### Decisions and Reasons

- Hard stop at the first and last page. A user who cannot see gets no visual wrap-around. A stop with a distinct limit pulse gives a physical landmark, and a rapid burst of presses cannot overshoot silently past the end.
- Silence while formatting. The Reader stays silent during Deep Verify (Main_Spec 7.32), so the motor is not busy, and a pulse could be mistaken for a Morse symbol. The formatted-ready cue marks the end of waiting.
- No new Remote Config keys. The prompt must match the validation code that checks the output, so both ship together in Kotlin. The model name already comes from `cloud_fallback_model`. A new key would also need the allow-list and template changes of Main_Spec requirement 5 for no Phase 1 benefit.
- The message is not stored in Firestore. A typed personal message is private, and the sighted reader only needs to see it once.

## Glossary

The terms below are reused from the Main_Spec glossary and keep their meaning: PulseNav_App, Native_Bridge, Native_Bridge_Service, Main_Activity, Haptics_Engine, Hybrid_Extractor, Morse_Codec, Haptic_Signatures, Design_System, Theme_Provider, Live_Reader_Screen, Calibration_Screen, Three_Zone_Keypad, Flat_Editorial_Style, Pill_Control, Status_Chip, High_Contrast_Theme, Cloud_Fallback_Model, Inference_Mode, On_Device_Model, Press_Confirmation, Firestore_Service, Remote_Config_Service, T and TactilePreferences. A character is supported when the Morse_Codec encodes it (A to Z, 0 to 9 and `. , ? / -`).

- **Main_Spec**: The spec in `.kiro/specs/pulsenav-tactile-reader`. A reference such as "Main_Spec 7.17" means criterion 17 of its requirement 7.
- **Tactile_Keyboard_Screen**: The pushed screen of this spec that shows the four Quadrants, the page status, the Message_Buffer and the Back control, and that handles the keyboard gestures and volume keys.
- **Quadrant**: One of the four large touch regions of the Tactile_Keyboard_Screen: top left, top right, bottom left or bottom right. Each Quadrant shows one character, or is empty.
- **Keyboard_Page**: A group of up to four consecutive characters of the Keyboard_Character_List, assigned in reading order to top left, top right, bottom left and bottom right. Pages are numbered from 1.
- **Keyboard_Character_List**: The 41 supported characters in this order: A to Z, then 0 to 9, then `.`, `,`, `?`, `/`, `-`.
- **Keyboard_Pager**: The pure function that maps a page number and a direction (next or previous) to the new page number or to the limit result, and a page number to its four Quadrant characters.
- **Keyboard_Volume_Action**: The pure function `KeyboardVolumeAction.decide(direction, repeatCount, otherKeyDown, mode)` that maps one volume key event and the current Keyboard_Mode to PageNext, PagePrevious or Ignore.
- **Keyboard_Mode**: The state of the Tactile_Keyboard_Screen: Compose (editing the Message_Buffer), Formatting (a Format_Request is running) or Review (a formatted message waits for confirmation).
- **Message_Buffer**: The in-memory ordered list of committed characters, without spaces, of the current message. The Message_Buffer holds at most 100 characters.
- **Format_Request**: One call that sends the Message_Buffer text to the Hybrid_Extractor gateway to restore spaces, punctuation and small typos.
- **Format_Sanitizer**: The pure function that turns the raw model output of a Format_Request into the Formatted_Message, or reports that the output is unusable.
- **Formatted_Message**: The uppercase text, made only of supported characters and single spaces, of at most 120 characters, that results from a Format_Request, or the raw Message_Buffer text when the fallback applies.
- **Show_Screen**: The full-screen view that displays the confirmed message in very large high-contrast text for a sighted person nearby.
- **Quick_Scroll_Debounce**: The quiet period after the last accepted volume key press, default 400 ms and configurable within 350 ms to 450 ms, after which the page number is pulsed in Morse.
- **Keyboard_Cues**: The ten non-Morse haptic patterns of requirement 12, built by pure functions in the Haptic_Signatures.
- **Keyboard_Prompt**: The text prompt for a Format_Request, kept in Kotlin code next to the Hybrid_Extractor.
- **Format_Purpose**: The explicit request purpose `FormatMessage` that the Hybrid_Extractor passes to the model gateway, next to Smart Glance and Deep Verify.
- **Back_Control**: The Pill_Control on the Tactile_Keyboard_Screen that closes the screen.
- **Done_Control**: The Pill_Control on the Show_Screen that closes the Show_Screen.
- **Effective_Morse_Timing**: The morseUnitMs and interLetterGapMultiplier that the Live_Reader_Screen uses, resolved under Main_Spec 5.9 to 5.13 and clamped under Main_Spec 5.10.

- **Editorial_Ink**: The dark text color of the Flat_Editorial_Style in the Light palette.
- **AppThemeMode**: The theme setting of the PulseNav_App; AppThemeMode.highContrast selects the High_Contrast_Theme.
- **Semantics label**: The text that a screen reader announces for a control, set through the Flutter semantics tree.
- **Morse_Tile**: One small tile in the status header that shows the Morse glyphs of one committed character of the Message_Buffer.

## Requirements

### Requirement 1: Entry Point on the Tune Tab

**User Story:** As a user or caregiver, I want to open the tactile keyboard from the Tune tab, so that I can find it next to the Morse settings and the Account card no longer repeats the Decks tab.

#### Acceptance Criteria

1. THE Calibration_Screen, which the Tune tab shows, SHALL show a card titled "Tactile keyboard" directly below the two Morse cards (Morse unit and Inter-letter gap), with no other card between them. The "Messages" card of the incoming-message-reader spec (requirement 2) follows directly below the "Tactile keyboard" card.
2. THE "Tactile keyboard" card SHALL contain one Pill_Control with the visible text "Open tactile keyboard", a height of at least 56dp and the Semantics label "Open tactile keyboard".
3. WHEN the user presses the Pill_Control of the "Tactile keyboard" card, THE PulseNav_App SHALL play the Press_Confirmation within 50 ms and push the Tactile_Keyboard_Screen as a route within 500 ms, opened on page 1 in Keyboard_Mode Compose with an empty Message_Buffer.
4. IF the user presses the Pill_Control of the "Tactile keyboard" card again within 500 ms of the previous press, THEN THE PulseNav_App SHALL push no second Tactile_Keyboard_Screen.
5. THE Tactile_Keyboard_Screen SHALL show a Back_Control with a height of at least 56dp and a width of at least 56dp that has the Semantics label "Back".
6. WHEN the user presses the Back_Control, THE PulseNav_App SHALL play the Press_Confirmation within 50 ms.
7. WHEN the user presses the Back_Control or uses the system back action while the Tactile_Keyboard_Screen is the top route, THE PulseNav_App SHALL close the Tactile_Keyboard_Screen and show the Calibration_Screen within 300 ms, with the Morse unit and Inter-letter gap values unchanged.
8. THE Calibration_Screen SHALL NOT show the "Account" card and SHALL NOT show any account-linking control.
9. THE Caregiver Decks screen SHALL keep its account-linking entry unchanged, so that account linking is available on the Caregiver Decks screen only.
10. THE Calibration_Screen SHALL render the "Tactile keyboard" card in portrait and in landscape orientation at a font scale of 200 percent, in the Light, Dark and High_Contrast_Theme palettes, with no overflow and with the card title and the Pill_Control text fully visible and not clipped.

### Requirement 2: Character Pages

**User Story:** As a Deafblind user, I want the characters grouped in a fixed order of four per page, so that I can learn where each character is and reach it with few key presses.

#### Acceptance Criteria

1. THE Keyboard_Character_List SHALL contain exactly 41 characters at positions 1 to 41 in this order: positions 1 to 26 are A to Z in alphabetical order, positions 27 to 36 are 0 to 9 in ascending order, and positions 37 to 41 are `.`, `,`, `?`, `/`, `-`.
2. THE Keyboard_Pager SHALL assign the characters to Keyboard_Pages in list order, four per page, in reading order (top left, top right, bottom left, bottom right), so that page 1 holds A, B, C and D, page 2 holds E, F, G and H, and each page up to page 6 holds the next four letters, ending with page 6 holding U, V, W and X.
3. THE Keyboard_Pager SHALL assign Y, Z, 0 and 1 to page 7, 2, 3, 4 and 5 to page 8, and 6, 7, 8 and 9 to page 9.
4. THE Keyboard_Pager SHALL assign `.`, `,`, `?` and `/` to page 10, and only the character `-` to page 11, and SHALL leave the top right, bottom left and bottom right Quadrants of page 11 empty.
5. WHEN the Tactile_Keyboard_Screen is pushed, including each return from the Show_Screen to the Tactile_Keyboard_Screen, THE Tactile_Keyboard_Screen SHALL open on page 1.
6. FOR ALL pages from 1 to 11, THE Keyboard_Pager SHALL return Quadrant characters that are each either supported by the Morse_Codec or empty, so that every non-empty Quadrant character can be pulsed in Morse.
7. FOR ALL characters of the Keyboard_Character_List, THE Keyboard_Pager SHALL place the character on exactly one page and in exactly one Quadrant, so that the 11 pages together hold all 41 characters with no duplicates and only page 11 has empty Quadrants (partition property).
8. IF a page number less than 1 or greater than 11 is given to the Keyboard_Pager, THEN THE Keyboard_Pager SHALL report the limit result and SHALL NOT return Quadrant characters.
9. THE Tactile_Keyboard_Screen SHALL show the current page as the text "Page N of 11", where N is the current page number written in decimal digits without leading zeros, and SHALL update this text in the same frame as the page change.

### Requirement 3: Quadrant Layout and Visual Style

**User Story:** As a caregiver or partially sighted user, I want four large clear quadrants, so that I can see which character is where and the Deafblind user can find the corners by touch.

#### Acceptance Criteria

1. THE Tactile_Keyboard_Screen SHALL show four Quadrants in a two-by-two grid below a status header, each Quadrant taking 50 percent of the screen width and an equal share of the height below the status header (within 1dp), so that the four Quadrants touch the left, right and bottom screen edges and leave no gap between them.
2. THE status header SHALL contain the Back_Control, the "Page N of 11" text, the Message_Buffer as wrapped text, the Message_Buffer as one horizontally scrollable row of Morse_Tiles (one tile per committed character, in commit order), and the Status_Chip of criterion 11, and SHALL NOT take more than 35 percent of the screen height, scrolling its own content beyond that height.
3. WHEN the Message_Buffer is empty, THE status header SHALL show the text "No characters yet" and no Morse_Tiles.
4. THE Tactile_Keyboard_Screen SHALL show in each non-empty Quadrant the character in a type size of at least 64sp at font scale 100 percent, and below it the Morse glyphs of that character as dots and dashes in one row, with the Semantics label of the label format in requirement 13 criterion 2.
5. THE Tactile_Keyboard_Screen SHALL show an empty Quadrant with the text "Empty", no character and no Morse glyphs, with the Semantics label of the label format in requirement 13 criterion 3.
6. THE Tactile_Keyboard_Screen SHALL follow the Flat_Editorial_Style: flat pastel tile fills with no gradient and no elevation, Editorial_Ink text in the Light palette and the palette text color in the Dark palette, 1.2 px dark outlines (1.5 px for the Quadrant that the last tap selected), and no shadows.
7. THE Tactile_Keyboard_Screen SHALL keep a contrast ratio of at least 4.5:1 between every text element and its own fill in the Light and Dark palettes.
8. WHILE AppThemeMode.highContrast is active, THE Tactile_Keyboard_Screen SHALL use the High_Contrast_Theme colors with 2dp borders and a contrast ratio of at least 7:1 for text.
9. THE Tactile_Keyboard_Screen SHALL render without overflow or clipped text at font scales of 100 and 200 percent, in portrait and in landscape orientation, with the status header scrolling or wrapping to absorb the growth and the Quadrants keeping at least 50 percent of the screen height.
10. THE Tactile_Keyboard_Screen SHALL show the Morse glyph rows, the "Page N of 11" text and the Message_Buffer length with tabular figures.
11. WHEN a Format_Request has completed in the current session, THE Tactile_Keyboard_Screen SHALL show in the status header one Status_Chip with an icon, the text "On-device", "Cloud" or "Raw" for the route of the last Format_Request, and a Semantics label that names the route.
12. WHILE no Format_Request has completed in the current session, THE Tactile_Keyboard_Screen SHALL show no route Status_Chip.
13. THE Tactile_Keyboard_Screen SHALL keep the hit area of each Quadrant equal to its visible area, SHALL keep the hit area of the Back_Control at 56x56dp or larger, and SHALL let no decorative element intercept a touch.

### Requirement 4: Volume Key Paging

**User Story:** As a Deafblind user, I want the physical volume keys to change the page, so that I cannot change the page by accident with the touch surface.

#### Acceptance Criteria

1. WHEN the Tactile_Keyboard_Screen is shown, THE PulseNav_App SHALL call `setVolumeKeysActive(true)` within 100 ms, so that the Main_Activity intercepts the volume keys and emits the volumeKey events of Main_Spec 1.25.
2. WHEN the Tactile_Keyboard_Screen is closed by the Back_Control or by the system back action, THE PulseNav_App SHALL call `setVolumeKeysActive(false)` within 100 ms.
3. WHEN a volumeKey event arrives while the Tactile_Keyboard_Screen is shown, THE PulseNav_App SHALL handle it only through the Keyboard_Volume_Action, in every Keyboard_Mode, and SHALL NOT start Smart Glance or Deep Verify.
4. WHEN a volumeKey event arrives, THE Keyboard_Volume_Action SHALL check the following conditions in this order and return the result of the first one that matches: Ignore when repeatCount is greater than 0; Ignore when otherKeyDown is true; Ignore when the Keyboard_Mode is not Compose; PageNext when direction is "down"; PagePrevious when direction is "up"; Ignore for any other direction value.
5. WHEN the Keyboard_Volume_Action returns PageNext and the current page is less than 11, THE Tactile_Keyboard_Screen SHALL show the page with the next higher number (current page plus 1) and SHALL update the visible page number within 100 ms.
6. WHEN the Keyboard_Volume_Action returns PagePrevious and the current page is greater than 1, THE Tactile_Keyboard_Screen SHALL show the page with the next lower number (current page minus 1) and SHALL update the visible page number within 100 ms.
7. WHEN the Keyboard_Volume_Action returns PageNext on page 11 or PagePrevious on page 1, THE Tactile_Keyboard_Screen SHALL keep the current page, SHALL NOT wrap around, and THE PulseNav_App SHALL play the limitPulse() cue within 50 ms of receiving the volumeKey event.
8. WHEN the Keyboard_Volume_Action returns PageNext or PagePrevious and the page changes, THE PulseNav_App SHALL play the scrollTick() cue within 50 ms of receiving the volumeKey event.
9. WHEN the Keyboard_Volume_Action returns PageNext or PagePrevious and a Morse or cue playback is running, THE PulseNav_App SHALL call stopHaptics() within 50 ms of receiving the volumeKey event and before it plays the scrollTick() or limitPulse() cue, so that rapid presses are not queued behind a page number (this differs from the StopPlayback result of Main_Spec 7.28 on purpose).
10. WHEN the Keyboard_Volume_Action returns Ignore while the Keyboard_Mode is Compose or Review, THE PulseNav_App SHALL keep the page, the Message_Buffer and the Keyboard_Mode unchanged, SHALL play no haptic pattern, SHALL NOT call stopHaptics() and SHALL start no request.
11. FOR ALL sequences of PageNext and PagePrevious results, THE Keyboard_Pager SHALL keep the page number within 1 to 11 (invariant).
12. WHILE the volume keys are active on the Tactile_Keyboard_Screen, THE PulseNav_App SHALL keep the key-down and key-up consumption of Main_Spec 1.5 and 1.6, so that the system volume popup stays hidden and the media volume stays unchanged.
13. WHILE the Show_Screen is shown, THE PulseNav_App SHALL ignore volumeKey events, so that the page, the Message_Buffer and the Formatted_Message stay unchanged and no haptic pattern plays.

### Requirement 5: Quick Scroll and Page Number Playback

**User Story:** As a Deafblind user, I want to press the volume keys several times and hear the page number only when I stop, so that vibrations do not overlap while I scroll.

#### Acceptance Criteria

1. WHEN the Keyboard_Volume_Action returns PageNext or PagePrevious (an accepted press), THE Tactile_Keyboard_Screen SHALL show the resulting page within 100 ms of the key-down, and SHALL show the unchanged page when the press ends at page 1 or page 11.
2. WHEN an accepted press happens, THE PulseNav_App SHALL start the Quick_Scroll_Debounce timer, or restart it from zero if it is running, measured from the key-down of that press, and SHALL play no page number while the timer runs.
3. WHEN the Quick_Scroll_Debounce elapses with no further accepted press, THE PulseNav_App SHALL start playing `pageNumberReady()` through `pulseRawWaveform` within 50 ms, and SHALL then pulse the current page number as Morse digits (for example page 11 as the two digits "1" and "1") starting one inter-letter gap after the cue ends, using the Effective_Morse_Timing.
4. THE PulseNav_App SHALL use a Quick_Scroll_Debounce of 400 ms by default, SHALL clamp any other value to the range 350 ms to 450 ms, and SHALL add no Remote Config key for it.
5. FOR ALL sequences of N accepted presses (N ≥ 1) in which each press follows the previous one by less than the Quick_Scroll_Debounce, THE PulseNav_App SHALL start the page number playback exactly once, after the last press of the sequence (idempotent playback).
6. IF the Tactile_Keyboard_Screen closes, the Keyboard_Mode changes from Compose, or the Main_Activity enters onPause() or onDestroy() before the Quick_Scroll_Debounce elapses, THEN THE PulseNav_App SHALL cancel the pending page number playback and SHALL play no page number cue or digit for that sequence.
7. WHEN the page number playback finishes or is stopped, THE PulseNav_App SHALL keep the current page unchanged.
8. WHEN the Quick_Scroll_Debounce elapses with no further accepted press, THE Tactile_Keyboard_Screen SHALL announce "Page N of 11", where N is the current page number, to assistive technology through a semantics live region within 500 ms.
9. WHEN the Keyboard_Volume_Action returns Ignore, THE PulseNav_App SHALL NOT start or restart the Quick_Scroll_Debounce timer and SHALL NOT stop a page number playback that is already running.
10. WHEN an accepted press happens while the page number playback is running, THE PulseNav_App SHALL call stopHaptics() within 50 ms under requirement 4 criterion 9, SHALL restart the Quick_Scroll_Debounce, and SHALL NOT resume the stopped playback.

### Requirement 6: Explore and Commit Gestures

**User Story:** As a Deafblind user, I want to feel a character before I add it, so that I only type the character I mean.

#### Acceptance Criteria

1. WHILE the Keyboard_Mode is Compose, WHEN the user single-taps a non-empty Quadrant (one finger down and up within 800 ms, moving at most 18dp) and no second tap on the same Quadrant follows within the double-tap window of 300 ms, THE PulseNav_App SHALL start the Morse pulse of that Quadrant's character with the Effective_Morse_Timing within 50 ms after the double-tap window expires, and SHALL NOT change the Message_Buffer.
2. WHILE the Keyboard_Mode is Compose, WHEN the user double-taps a non-empty Quadrant (two single taps on the same Quadrant, the second starting within 300 ms after the first ends), THE PulseNav_App SHALL append that Quadrant's character to the Message_Buffer, play the committed cue within 50 ms of the second tap and SHALL NOT pulse the character in Morse.
3. WHEN the user taps a Quadrant that differs from the Quadrant of the previous tap within 300 ms, THE PulseNav_App SHALL treat the second tap as a new first tap and SHALL NOT commit a character for the first tap or the second tap.
4. WHILE Morse playback is running and the Keyboard_Mode is Compose, WHEN the user taps anywhere, THE PulseNav_App SHALL call stopHaptics() within 50 ms, SHALL start no new explore pulse for that tap (Main_Spec 7.17), and SHALL still treat a second tap on the same Quadrant within 300 ms as a commit under criterion 2.
5. WHILE the Keyboard_Mode is Compose, WHEN the user taps or double-taps an empty Quadrant, THE PulseNav_App SHALL play the empty cue within 50 ms of the tap (for a double tap, within 50 ms of the second tap) and SHALL NOT change the Message_Buffer.
6. IF the Message_Buffer holds 100 characters and the user double-taps a non-empty Quadrant, THEN THE PulseNav_App SHALL keep the Message_Buffer unchanged and play the limit cue within 50 ms of the second tap.
7. WHEN the Message_Buffer changes, THE Tactile_Keyboard_Screen SHALL update the Message_Buffer text and Morse_Tiles within 100 ms.
8. FOR ALL sequences of commits that the Message_Buffer accepts, THE Message_Buffer SHALL equal the committed characters in commit order and SHALL hold at most 100 characters (model-based property).

### Requirement 7: Delete and Clear Gestures

**User Story:** As a Deafblind user, I want to remove a wrong character or start over by touch, so that I can correct mistakes without a visible backspace key.

#### Acceptance Criteria

1. WHEN the user performs a delete swipe and the Keyboard_Mode is Compose and the Message_Buffer is not empty, THE PulseNav_App SHALL remove exactly the last character of the Message_Buffer, play the deleted cue within 50 ms of the swipe being recognized, and update the Message_Buffer text and Morse_Tiles within 100 ms. A delete swipe is one touch with one finger that begins anywhere on the Quadrants (including a Quadrant that is empty), moves leftward by at least 64dp, and has a horizontal travel of at least twice its vertical travel at the moment the 64dp is reached.
2. IF the user performs a delete swipe while the Message_Buffer is empty and the Keyboard_Mode is Compose, THEN THE PulseNav_App SHALL play the empty cue and SHALL NOT change the Message_Buffer.
3. WHEN the user taps with exactly two fingers and the Keyboard_Mode is Compose and the Message_Buffer is not empty, THE PulseNav_App SHALL remove all characters from the Message_Buffer, play the cleared cue within 50 ms of the second finger lifting, and update the Message_Buffer text and Morse_Tiles within 100 ms. A two-finger tap is a touch in which the second finger goes down within 150 ms of the first, both fingers lift within 300 ms of the first touch-down, and neither finger moves more than 18dp.
4. IF the user taps with two fingers while the Message_Buffer is empty and the Keyboard_Mode is Compose, THEN THE PulseNav_App SHALL play the empty cue and SHALL NOT change the Message_Buffer.
5. WHEN a delete swipe or a two-finger tap is recognized, THE PulseNav_App SHALL NOT treat the same touch as a tap, a double tap, a commit, an explore pulse or a long press, and SHALL apply at most one delete (one character) per delete swipe touch.
6. WHILE the Keyboard_Mode is Formatting or Review, THE PulseNav_App SHALL NOT apply the delete swipe or the two-finger tap of this requirement to the Message_Buffer, and the behavior of those gestures in these modes SHALL follow requirement 9 criterion 3 and requirement 10 criteria 2 and 5.
7. WHEN a delete swipe begins within 40dp of the left or right screen edge, THE PulseNav_App SHALL still recognize it under criterion 1 and SHALL NOT trigger the system back action, so that the Tactile_Keyboard_Screen stays open. The design phase decides the mechanism (see Open Design Risk).
8. IF the delete swipe is not reliably recognized within 40dp of a screen edge on a device, THEN THE Tactile_Keyboard_Screen SHALL still offer the "Delete last character" and "Clear message" semantics actions of requirement 13 criterion 6, which apply the same rules and cues as criteria 1 to 4.
9. FOR ALL Message_Buffer contents, THE PulseNav_App SHALL leave the Message_Buffer empty after the clear gesture, and a second clear gesture SHALL leave it empty and play the empty cue (idempotence).
10. FOR ALL Message_Buffers b with fewer than 100 characters and all supported characters c, THE Message_Buffer SHALL equal b after committing c and then applying one delete swipe (round trip).

### Requirement 8: Format and Send Request

**User Story:** As a Deafblind user, I want to hold my finger down to turn my spaceless letters into a clean message, so that I do not need space and punctuation keys.

#### Acceptance Criteria

1. WHEN the user presses and holds one finger anywhere on the Quadrants for at least 800 ms without moving more than 18dp, and the Keyboard_Mode is Compose and the Message_Buffer is not empty, THE PulseNav_App SHALL, within 100 ms after the 800 ms mark and while the finger is still down, call stopHaptics() when any playback is running, switch the Keyboard_Mode to Formatting and start exactly one Format_Request.
2. WHEN a Format_Request starts, THE Native_Bridge_Service SHALL call the MethodChannel command `formatMessage` with the Message_Buffer text, the Cloud_Fallback_Model name from Remote_Config_Service key `cloud_fallback_model`, and the Inference_Mode resolved under criteria 4 and 5.
3. IF the `formatMessage` command receives a missing parameter, a parameter of the wrong type, an empty text, a text longer than 100 characters, a text with a character that the Morse_Codec does not support, or an Inference_Mode value that Main_Spec 1.12 rejects, THEN THE Native_Bridge_Service SHALL complete the Future with a PlatformException indicating invalid arguments, SHALL start no model request, and SHALL leave the Message_Buffer unchanged.
4. THE Hybrid_Extractor SHALL send the Format_Request through the same model gateway as Smart Glance, with the Inference_Mode PREFER_ON_DEVICE, the same App Check handling, and the per-model thinking configuration of Main_Spec 6.56 to 6.60 applied to the Format_Purpose in the same way as for Smart Glance.
5. WHERE enable_cloud_fallback is false, THE Hybrid_Extractor SHALL send the Format_Request with Inference_Mode ONLY_ON_DEVICE and SHALL make no cloud call, as for Smart Glance in Main_Spec 5.8.
6. THE Hybrid_Extractor SHALL send a single-turn text request with no image, with temperature 0.1 and an answer budget of 256 output tokens, and SHALL add the thinking budget of the configuration in criterion 4 to maxOutputTokens as in Main_Spec 6.44.
7. THE Keyboard_Prompt SHALL instruct the model to restore spaces, punctuation and small typos of the spaceless text, to add no new words, to keep the meaning, to output plain uppercase text in the supported character set, and to output at most 120 characters.
8. THE Hybrid_Extractor SHALL keep the Keyboard_Prompt in Kotlin code, and THE PulseNav_App SHALL add no new Remote Config key for the Keyboard_Prompt or any other keyboard setting.
9. IF the cloud attempt of a Format_Request fails or takes longer than 10000 ms, THEN THE Hybrid_Extractor SHALL return the on-device result when one exists, and otherwise SHALL report that no formatted text is available.
10. IF Inference_Mode is ONLY_ON_DEVICE and the On_Device_Model fails or is unavailable, THEN THE Hybrid_Extractor SHALL report that no formatted text is available.
11. WHEN a Format_Request completes or fails, THE Hybrid_Extractor SHALL emit one route event with the fields of Main_Spec 6.9 and the purpose `formatMessage`, and SHALL write one Logcat line with tag PulseNavHybrid with the same route fields.
12. THE Hybrid_Extractor SHALL NOT write the message text, the raw model output or the prompt text to Logcat or to any route event.
13. WHEN the Tactile_Keyboard_Screen is closed while a Format_Request runs, THE PulseNav_App SHALL discard the result of that request, and SHALL play no cue and change no state for it.
14. IF the finger lifts, moves more than 18dp, or a second finger touches before 800 ms of the hold have elapsed, THEN THE PulseNav_App SHALL start no Format_Request and SHALL handle the touch under the gestures of requirements 6 and 7.
15. WHEN a Format_Request ends, THE Native_Bridge_Service SHALL complete the `formatMessage` Future with the raw model output text when the model returned text, and with a distinct "no formatted text available" result, not a PlatformException, when criterion 9 or 10 reports that no formatted text is available.
16. THE Hybrid_Extractor SHALL pass the Format_Purpose `FormatMessage` to the model gateway and SHALL report it in the route event of criterion 11 as the purpose `formatMessage`.

### Requirement 9: Formatting Result, Silence and Fallback

**User Story:** As a Deafblind user, I want the app to stay quiet while it works and to tell me clearly when it could not format, so that I always know what I will send.

#### Acceptance Criteria

1. WHEN the Keyboard_Mode changes to Formatting, THE PulseNav_App SHALL call stopHaptics() within 50 ms.
2. WHILE the Keyboard_Mode is Formatting, THE PulseNav_App SHALL play no haptic pattern from the moment of the change to Formatting until the Keyboard_Mode changes to Review, other than the busy buzz of criterion 3.
3. WHILE the Keyboard_Mode is Formatting, WHEN the user taps, double-taps, taps with two fingers, swipes, long-presses, or a volumeKey event arrives with repeatCount 0, THE PulseNav_App SHALL play busyBuzz() once for that input within 50 ms, SHALL start no second Format_Request, and SHALL change neither the Message_Buffer, the page nor the Keyboard_Mode. For volumeKey events this criterion takes precedence over the Ignore result of requirement 4 criterion 4.
4. WHILE the Keyboard_Mode is Formatting, WHEN a volumeKey event arrives with repeatCount greater than 0, THE PulseNav_App SHALL play no haptic pattern for that event.
5. WHILE the Keyboard_Mode is Formatting, THE Back_Control and the system back action SHALL stay active and follow requirement 8 criterion 13.
6. THE Format_Sanitizer SHALL process the raw model output in this order: convert to uppercase, remove every character that is neither a supported character nor a space, collapse each run of spaces to one space, trim leading and trailing spaces, keep only the first 120 characters, and trim trailing spaces again.
7. IF the Format_Sanitizer result is empty, THEN THE Format_Sanitizer SHALL report the output as unusable.
8. FOR ALL strings, THE Format_Sanitizer SHALL return a result of 0 to 120 characters that contains only supported characters and single spaces, with no leading or trailing space, and applying the Format_Sanitizer to its own result SHALL return the same result (idempotence).
9. WHEN a Format_Request returns an output that the Format_Sanitizer does not report as unusable, THE PulseNav_App SHALL, within 100 ms of the result, set the Formatted_Message to the sanitized result, switch the Keyboard_Mode to Review, show the route Status_Chip of requirement 3 criterion 11 as on-device or cloud, play the formatted-ready cue, and then, after one inter-letter gap, pulse the Formatted_Message in Morse with the Effective_Morse_Timing.
10. IF the device has no network connection and the On_Device_Model is not available when a Format_Request would start, THEN THE PulseNav_App SHALL start no network request, and within 1000 ms SHALL set the Formatted_Message to the raw Message_Buffer text, show the route Status_Chip of requirement 3 criterion 11 as raw, play the offline fallback cue and switch the Keyboard_Mode to Review.
11. IF a Format_Request fails, returns an output that the Format_Sanitizer reports as unusable, or has returned no result 12000 ms after it started, THEN THE PulseNav_App SHALL cancel the request, ignore any later result of that request, and within 100 ms SHALL set the Formatted_Message to the raw Message_Buffer text, show the route Status_Chip of requirement 3 criterion 11 as raw, play the offline fallback cue (the same cue as for offline, because the user needs the same information: no AI result) and switch the Keyboard_Mode to Review. A failure includes the case where enable_cloud_fallback is false and the On_Device_Model returns no usable result.
12. WHEN the Keyboard_Mode changes to Review, THE Tactile_Keyboard_Screen SHALL show the Formatted_Message as text, show the Keyboard_Mode text "Review", and announce through a semantics live region within 500 ms "Formatted message ready" after criterion 9, or "Formatting unavailable, raw message ready" after criterion 10 or 11.
13. IF the user presses and holds one finger anywhere on the Quadrants for at least 800 ms without moving more than 18dp while the Message_Buffer is empty and the Keyboard_Mode is Compose, THEN THE PulseNav_App SHALL play the empty cue within 50 ms and start no Format_Request.
14. WHEN the user lifts the finger that started a Format_Request, THE PulseNav_App SHALL NOT treat that touch as a tap or a double tap and SHALL NOT play busyBuzz() for it.
15. WHEN the Keyboard_Mode changes to Review after criterion 10 or 11, THE PulseNav_App SHALL NOT pulse the raw Message_Buffer text in Morse automatically, so that the user can replay it with a single tap under requirement 10 criterion 4.

### Requirement 10: Confirm Before Send

**User Story:** As a Deafblind user, I want to check the formatted message by feel before it is shown, so that I do not send something I did not intend.

#### Acceptance Criteria

1. WHILE the Keyboard_Mode is Review, WHEN the user double-taps (two taps within 300 ms, anywhere on the Quadrants, on the same or on different Quadrants, empty or not), THE PulseNav_App SHALL call stopHaptics() when Morse playback is running, confirm the Formatted_Message and open the Show_Screen within 500 ms of the second tap, with the single shown cue of requirement 11 criterion 13 and no additional cue.
2. WHILE the Keyboard_Mode is Review, WHEN the user swipes left under the rule of requirement 7 criterion 1, THE PulseNav_App SHALL call stopHaptics() when Morse playback is running, discard the Formatted_Message, return the Keyboard_Mode to Compose with the Message_Buffer unchanged (no character removed), and play the deleted cue within 50 ms.
3. WHILE the Keyboard_Mode is Review and Morse playback is running, WHEN the user taps anywhere, THE PulseNav_App SHALL call stopHaptics() within 50 ms and SHALL start no new Morse pulse for that tap, and SHALL still treat a second tap within 300 ms as a confirmation under criterion 1.
4. WHILE the Keyboard_Mode is Review and no playback is running, WHEN the user single-taps anywhere and no second tap follows within 300 ms, THE PulseNav_App SHALL pulse the whole Formatted_Message in Morse again from its first character with the Effective_Morse_Timing, and SHALL NOT change the Keyboard_Mode or the Formatted_Message.
5. WHILE the Keyboard_Mode is Review, WHEN the user presses a volume key, taps with two fingers, swipes right or swipes vertically, THE PulseNav_App SHALL change nothing, play no cue and start no request, and the Keyboard_Volume_Action SHALL return Ignore for every volumeKey event. A long press in Review enters Destination_Mode (requirement 9 of the incoming-message-reader spec).
6. WHILE the Keyboard_Mode is Review, THE Tactile_Keyboard_Screen SHALL show the Keyboard_Mode text "Review", the Formatted_Message as text and the instruction text "Double tap to show. Hold to send. Swipe left to edit."
7. WHILE the Keyboard_Mode is Review, THE PulseNav_App SHALL stay in Review with no time limit until the user confirms under criterion 1, swipes left under criterion 2 or closes the Tactile_Keyboard_Screen.
8. WHEN the Show_Screen is open after a confirmation, THE PulseNav_App SHALL keep the Keyboard_Mode at Review, and SHALL accept no second confirmation, until the Show_Screen closes under requirement 11 criterion 9.

### Requirement 11: Show Screen and Clipboard

**User Story:** As a Deafblind user, I want my message shown in big letters to the person next to me, so that I can talk face to face without help from a reader.

#### Acceptance Criteria

1. WHEN the user confirms the Formatted_Message under requirement 10 criterion 1, THE PulseNav_App SHALL open the Show_Screen with the Formatted_Message (1 to 120 characters, uppercase) as its only message text.
2. WHILE the Show_Screen is shown, THE Show_Screen SHALL display the Formatted_Message at the largest font size from 48sp to 200sp at which the whole text fits the visible area without scrolling and without clipped text.
3. IF the Formatted_Message does not fit the visible area at 48sp, THEN THE Show_Screen SHALL display it at 48sp and SHALL scroll vertically so that every character can be reached.
4. WHILE AppThemeMode.highContrast is not active, THE Show_Screen SHALL display the text in Editorial_Ink on the canvas color with a text contrast of at least 7:1 in the Light and Dark palettes.
5. WHILE AppThemeMode.highContrast is active, THE Show_Screen SHALL display the text in #FFD600 on a #000000 background.
6. WHEN the Show_Screen opens, THE PulseNav_App SHALL copy exactly the Formatted_Message (no added characters) to the system clipboard once and, if the copy succeeds, announce "Message copied" through a semantics live region within 500 ms.
7. IF copying to the clipboard fails, THEN THE PulseNav_App SHALL keep showing the Formatted_Message, announce "Copy failed" through a semantics live region within 500 ms, and SHALL NOT announce "Message copied".
8. THE Show_Screen SHALL contain a Done_Control with a minimum height of 72dp and a minimum width equal to the screen width, anchored to the bottom edge, with the Semantics label "Done".
9. WHEN the user presses the Done_Control or uses the system back action, THE PulseNav_App SHALL close the Show_Screen, clear the Message_Buffer and the Formatted_Message, set the Keyboard_Mode to Compose, show page 1 on the Tactile_Keyboard_Screen, and emit a tactile confirmation within 50 ms of a Done_Control press (Main_Spec 2.19).
10. WHILE the Show_Screen is shown, THE PulseNav_App SHALL call `setKeepScreenOn(true)`, so that the keep-screen-on state of requirement 14 criterion 1 stays in effect when the Show_Screen opens and closes.
11. WHEN the device orientation or the font scale changes while the Show_Screen is shown, THE PulseNav_App SHALL keep the same Formatted_Message, SHALL NOT copy it again and SHALL NOT play the sentShown() cue again.
12. THE Show_Screen SHALL render without overflow or clipped text at a font scale of 200 percent, in portrait and in landscape orientation, in the Light, Dark and High_Contrast_Theme palettes.
13. WHEN the Show_Screen opens, THE PulseNav_App SHALL play sentShown() of requirement 12 criterion 8 exactly once through pulseRawWaveform within 50 ms, and requirement 10 criterion 1 SHALL NOT play a second cue.

### Requirement 12: Haptic Cues

**User Story:** As a Deafblind user, I want every keyboard event to have its own vibration that cannot be mistaken for Morse or for another event, so that I always know what happened.

#### Acceptance Criteria

1. THE Haptic_Signatures SHALL provide the pure builder `pageNumberReady()` producing the timings [200, 100, 80] and the amplitudes [200, 0, 200].
2. THE Haptic_Signatures SHALL provide the pure builder `scrollTick()` producing the timings [30] and the amplitudes [120].
3. THE Haptic_Signatures SHALL provide the pure builder `limitPulse()` producing the timings [400] and the amplitudes [255].
4. THE Haptic_Signatures SHALL provide the pure builder `committed()` producing the timings [25, 40, 25] and the amplitudes [255, 0, 255].
5. THE Haptic_Signatures SHALL provide the pure builder `deleted()` producing the timings [250] and the amplitudes [100].
6. THE Haptic_Signatures SHALL provide the pure builder `cleared()` producing the timings [80, 60, 80, 60, 80] and the amplitudes [255, 0, 180, 0, 100].
7. THE Haptic_Signatures SHALL provide the pure builder `formattedReady()` producing the timings [120, 80, 300] and the amplitudes [150, 0, 255].
8. THE Haptic_Signatures SHALL provide the pure builder `sentShown()` producing the timings [40, 40, 40, 40, 40, 40, 200] and the amplitudes [200, 0, 200, 0, 200, 0, 255].
9. THE Haptic_Signatures SHALL provide the pure builder `offlineFallback()` producing the timings [120, 200, 120, 200, 120] and the amplitudes [120, 0, 120, 0, 120].
10. THE Haptic_Signatures SHALL provide the pure builder `emptyBuffer()` producing the timings [90] and the amplitudes [60].
11. THE Haptic_Signatures SHALL keep each of the ten Keyboard_Cues and the six Message_Cues of requirement 8 of the incoming-message-reader spec (sixteen cues in total) distinct from each other, from every activityStart pattern (1 to 4 pulses), from resetSwipeBuzz(), from the haptic error pattern, from every categoryPrefix pattern that is not empty, from tryDeepVerifyHint(), from uncertainPrefix(), from pressConfirm(), from busyBuzz(), from readyPattern(), from the alignment tick (20 ms at amplitude 60) and from the lock snap (50 ms at amplitude 160). Two patterns are distinct when they differ in pulse count, or when, at the same index, a pulse or gap duration differs by at least 10 ms, or a pulse amplitude differs by at least 40 (the rule of Main_Spec 2.39). A pulse is an entry at an even index of the timings and a gap is an entry at an odd index.
12. THE PulseNav_App SHALL play every Keyboard_Cue through `pulseRawWaveform`, and SHALL NOT build any Keyboard_Cue from Morse dots and dashes.
13. IF haptic hardware is unavailable, THEN THE PulseNav_App SHALL complete every keyboard action without raising an error, SHALL apply the same page, Message_Buffer and Keyboard_Mode change as when haptics work, and SHALL show that change on screen within 100 ms.
14. THE Haptic_Signatures SHALL provide no cue for a running Format_Request, as stated in requirement 9 criterion 2.
15. FOR ALL ten Keyboard_Cues, THE Haptic_Signatures SHALL return a waveform whose timings and amplitudes lists have equal length and an odd number of entries (pulse, then alternating gap and pulse), whose timings are all greater than 0 ms, whose gap amplitudes are 0 and whose pulse amplitudes are within 1 to 255, and SHALL return an equal waveform on every call with the same input and no side effects.
16. THE PulseNav_App SHALL play these Keyboard_Cues for these events, and no other cue for them:
    - the scroll tick cue (`scrollTick()`) for a page change (requirement 4 criterion 8);
    - the limit cue (`limitPulse()`) for a press at a page limit (requirement 4 criterion 7) and for a commit into a full Message_Buffer (requirement 6 criterion 6);
    - the page number ready cue (`pageNumberReady()`) before the page number playback (requirement 5 criterion 3);
    - the committed cue (`committed()`) for a commit;
    - the deleted cue (`deleted()`) for a delete swipe and for discarding the Formatted_Message in Review;
    - the cleared cue (`cleared()`) for a clear gesture;
    - the empty cue (`emptyBuffer()`) for an empty Quadrant and for a delete, clear or long press on an empty Message_Buffer;
    - the formatted-ready cue (`formattedReady()`) for a usable Format_Request result;
    - the offline fallback cue (`offlineFallback()`) for the offline case and the failed, timed-out or unusable Format_Request case;
    - the sent cue and the shown cue (`sentShown()`) as one cue played once when the user confirms and the Show_Screen opens (requirement 10 criterion 1 and requirement 11 criterion 13).

### Requirement 13: Accessibility Without Audio

**User Story:** As a Deafblind user or a TalkBack user, I want the keyboard to work without sound or speech input, so that nothing depends on hearing or voice.

#### Acceptance Criteria

1. THE Tactile_Keyboard_Screen and the Show_Screen SHALL play no sound (no tone, no spoken output of their own, no system click or key sound) and SHALL NOT open the microphone or accept voice input. Speech that the screen reader produces from semantics labels and live regions is outside this criterion.
2. THE Tactile_Keyboard_Screen SHALL give each non-empty Quadrant a Semantics label in the form "<character>, <Morse words>, <position>", where the Morse words are "dot" and "dash" separated by single spaces and the position is one of "top left", "top right", "bottom left" or "bottom right", for example "A, dot dash, top left".
3. THE Tactile_Keyboard_Screen SHALL label an empty Quadrant "Empty, <position>", for example "Empty, top right".
4. THE Tactile_Keyboard_Screen SHALL expose the activate action of each non-empty Quadrant as commit.
5. THE Tactile_Keyboard_Screen SHALL expose the custom semantics action "Explore" on each non-empty Quadrant.
6. THE Tactile_Keyboard_Screen SHALL expose the custom semantics actions "Format and send", "Delete last character", "Clear message", "Next page" and "Previous page" on the screen.
7. WHEN a semantics action runs, THE PulseNav_App SHALL apply the same Keyboard_Mode conditions, limits, state changes and cues as the matching gesture or volume key: commit as in requirement 6 criterion 2, "Explore" as in requirement 6 criterion 1, "Format and send" as in requirement 8 criterion 1 (without the 800 ms hold), "Delete last character" as in requirement 7 criterion 1 (without the swipe), "Clear message" as in requirement 7 criterion 3 (without the two-finger tap), and "Next page" and "Previous page" as PageNext and PagePrevious in requirement 4 (without the repeatCount and otherKeyDown conditions).
8. WHEN the Message_Buffer changes through a commit, a delete or a clear, THE Tactile_Keyboard_Screen SHALL announce the change through a semantics live region within 500 ms, using the texts "Added <character>", "Deleted <character>" and "Message cleared", where <character> is the character that was added or removed.
9. WHEN an action leaves the Message_Buffer unchanged, THE Tactile_Keyboard_Screen SHALL make no announcement for that action.
10. THE Tactile_Keyboard_Screen SHALL give every interactive control, including each Quadrant and the Back_Control, a hit area of at least 56 x 56dp.
11. THE Tactile_Keyboard_Screen SHALL show the state of every control that has a state (the current Keyboard_Mode and the pressed state of each Pill_Control) with text or an icon in addition to color.
12. WHEN the user presses any Pill_Control of the keyboard flow, THE PulseNav_App SHALL emit a tactile confirmation within 50 ms (Main_Spec 2.19).
13. THE Tactile_Keyboard_Screen SHALL show the Keyboard_Mode as the visible text "Compose", "Formatting" or "Review", and SHALL update that text within 100 ms of each Keyboard_Mode change, so that a caregiver can see the state.
14. THE Tactile_Keyboard_Screen SHALL set the screen reader focus order to this sequence: Back_Control, "Page N of 11" text, Keyboard_Mode text, Message_Buffer text, then the Quadrants in reading order (top left, top right, bottom left, bottom right).
15. WHEN the Keyboard_Mode changes to Formatting or to Compose, THE Tactile_Keyboard_Screen SHALL announce the new Keyboard_Mode name through a semantics live region within 500 ms. The announcement for the change to Review is the one in requirement 9 criterion 12.

### Requirement 14: Lifecycle, Privacy and Resource Use

**User Story:** As a user and a caregiver, I want the keyboard to keep the phone ready while it is open, to release the hardware keys when it closes, and to keep my message private, so that the rest of PulseNav and my data stay safe.

#### Acceptance Criteria

1. WHILE the Tactile_Keyboard_Screen or the Show_Screen is shown, THE PulseNav_App SHALL keep `setKeepScreenOn(true)` in effect, including when the Show_Screen opens from the Tactile_Keyboard_Screen and when the Done_Control returns to it.
2. WHEN the Tactile_Keyboard_Screen is closed by the Back_Control, by the system back action or by any other removal of the route, THE PulseNav_App SHALL, within 100 ms, call `setKeepScreenOn(false)`, call `setVolumeKeysActive(false)` and call stopHaptics().
3. WHEN the Tactile_Keyboard_Screen is closed, THE PulseNav_App SHALL cancel any running Format_Request, discard its result under requirement 8 criterion 13, and discard the Message_Buffer and the Formatted_Message, so that a newly opened Tactile_Keyboard_Screen starts in Keyboard_Mode Compose on page 1 with an empty Message_Buffer.
4. WHEN the Tactile_Keyboard_Screen opens, THE PulseNav_App SHALL play readyPattern() once through `pulseRawWaveform` within 100 ms of the screen being shown, and SHALL play it exactly once per opening, including when it opens again after a close.
5. WHEN the Main_Activity enters onPause() or onDestroy(), THE PulseNav_App SHALL call stopHaptics() under Main_Spec 1.4, SHALL start no keyboard haptic pattern until the Tactile_Keyboard_Screen is shown again, and SHALL NOT clear the Message_Buffer on onPause().
6. WHEN the device orientation or the screen size changes, THE PulseNav_App SHALL keep the current page number, the Message_Buffer, the Keyboard_Mode, the Formatted_Message and the Show_Screen state, SHALL rebuild the layout within 200 ms, and SHALL NOT restart, duplicate or cancel a running Format_Request (Main_Spec 1.21).
7. THE PulseNav_App SHALL keep the Message_Buffer and the Formatted_Message in memory only, and SHALL NOT write either of them to Firestore, to local storage or to a ScanSessionRecord.
8. THE PulseNav_App SHALL NOT write the Message_Buffer, the Formatted_Message, the raw model output or the Keyboard_Prompt to Logcat, to any route event or to any other log.
9. THE PulseNav_App SHALL make no network request for the keyboard other than the single Firebase AI Logic request of each Format_Request under requirement 8, and SHALL make no such request while exploring, committing, deleting, clearing or paging.
10. THE PulseNav_App SHALL keep volumeKeysActive true only while the Live_Reader_Screen, the Message_Reader_Screen, the Tactile_Keyboard_Screen (including its Destination_Mode and Contact_Page_Mode) or the Show_Screen opened from it is shown, and false on every other screen (Main_Spec 1.11 with the exception listed in this spec).
11. THE PulseNav_App SHALL use the Effective_Morse_Timing for every Morse playback of the keyboard, so that the keyboard and the Live_Reader_Screen produce identical timing and amplitude sequences for the same text under the same settings.
12. FOR ALL strings of 1 to 120 supported characters, THE Morse_Codec SHALL produce a timing sequence and an amplitude sequence for a keyboard playback that are equal, element by element, to those for a Live_Reader_Screen playback with identical morseUnitMs and interLetterGapMultiplier.
