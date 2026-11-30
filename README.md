# PulseNav Tactile Reader

<img width="1584" height="672" alt="banner_v2" src="https://github.com/user-attachments/assets/3f4f5fc2-846b-47bc-8a5f-6b972f9b2ab1" />

PulseNav is a text reader for people who are deafblind, including people who also cannot speak. Point the phone camera at the text. Press Volume Up or Volume Down. Feel a short summary as vibrotactile Morse code. The user needs no sight, no hearing and no speech, and works alone. The input is the volume keys and simple touch gestures, and the output is vibration. The app has no audio output and no voice input.

The user can also answer. The tactile keyboard has four large touch quadrants, one character each. The volume keys change the page, and every character can be felt in Morse before it is typed. Firebase AI Logic then adds the spaces and punctuation, and the phone shows the message in large print to a hearing or sighted person.

The Message Reader reads incoming WhatsApp, SMS, Telegram and Signal messages by touch. Each message arrives as a short vibration cue and a summary of up to five words in Morse. The user can reply from the same tactile keyboard, straight into the messaging app.

## Main features

- **Smart Glance (Volume Up).** A fast check for clear printed text, such as packaging and signs. It reads the whole camera frame. A finger is optional. If a finger is in view, it reads the label-sized area above the fingertip instead. It sums up the text in one to three short words and delivers them as Morse. If the result is unclear, it plays two long pulses instead of Morse. This is a hint to try Deep Verify.
- **Deep Verify (Volume Down).** A slower read for text that is hard to read, such as handwriting, small or dense print, or a page with several columns. It sends the whole camera frame to a stronger model and takes a few seconds longer.
- **Which to use.** Start with Smart Glance. If the result is unclear or the text is handwritten, use Deep Verify.
- **Tactile keyboard.** Opened from the Calibration screen with **Open tactile keyboard**. It shows four quadrants, one character each, on 11 pages that hold A to Z, 0 to 9 and `. , ? / -`.
  - Volume Down goes to the next page and Volume Up to the previous one. The page number plays in Morse once the user stops paging.
  - A single tap plays the character in Morse without typing it. A double tap types it. Swipe left deletes the last character and a two-finger tap clears the message.
  - A long press sends the spaceless text to Firebase AI Logic, which restores spaces and punctuation. For example, `HELLOHOWAREYOU` becomes `HELLO, HOW ARE YOU?`. Offline, or when the AI gives no usable answer, the raw text is kept.
  - The user feels the result in Morse and confirms with a double tap, or swipes left to edit. The Show screen then displays the message as large as it fits and copies it to the clipboard.
  - Each step has its own vibration cue, separate from Morse, for example a page change, a typed character or a sent message.
- **Message Reader.** Opened from the **Messages** card on the Calibration screen.
  - It reads notifications from an allow-list of messaging apps: Google Messages, Samsung and Xiaomi Messages, WhatsApp, WhatsApp Business, Telegram and Signal. It needs Notification access and asks for no SMS or call-log permission.
  - Messages are kept in the phone's memory only, at most 20, and never stored or sent to a server.
  - A new message plays the message-ready cue. The reader then picks the newest unread message and plays its summary of up to five words in Morse.
  - Volume Down moves to the next older message and Volume Up to the next newer one. A single tap replays or stops the summary.
  - Summaries are optional. On the setup screen the user chooses **Use AI summaries** or **Keep messages on this phone**. With AI off, or offline with no on-device model, the first words of the message are used.
  - A double tap or the large **Reply** half at the bottom of the screen opens the tactile keyboard for that message. **Clear messages** fills the other half.
- **Reply, SMS, Share or Contact.** After formatting, a long press in Review opens the destination options. Volume keys step through them and a double tap selects one.
  - **Reply** sends the text through the messaging app's own reply action, with no app switch.
  - **Message sender** opens the SMS app with the number and text filled in. **Share** opens the share sheet.
  - **Choose contact** shows the user's contacts four to a page on the same quadrants, starred and recent senders first. It needs the Contacts permission, and the system contact picker is the fallback.
  - Each outcome has its own cue: reply sent, hand-off started, back from the other app, or failed.
- **Privacy pages and website.** A public [privacy policy](https://pulse-nav.web.app/privacy) and [terms](https://pulse-nav.web.app/terms) on Firebase Hosting, with a bundled offline copy shown in an in-app viewer from the Calibration screen and the Message Reader setup screen. The project website is at https://pulse-nav.web.app.
- **Slow Morse defaults.** New users get a 250 ms unit and a 6.0 inter-letter gap. Existing users keep their stored settings.
- **Learning drills and cheat sheet.** Practice decks and drills that track which letters the user confuses.
- **Caregiver decks.** A caregiver can write practice decks for the user.

## Firebase AI Logic hybrid inference

Smart Glance goes through the Firebase AI Logic hybrid model with `PREFER_ON_DEVICE`. Deep Verify uses `gemini-4-hydrogen` with `PREFER_IN_CLOUD` and the full camera frame. The Firebase SDK decides where each request runs.

The tactile keyboard reuses the same hybrid model and routing code for a text-only `FormatMessage` request. It uses the Inference_Mode and `cloud_fallback_model` from Remote Config, temperature 0.1, and a 12 s deadline after which the raw text is used. The prompt is in [`KeyboardPrompt.kt`](pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/KeyboardPrompt.kt).

Message summaries use the same hybrid model with a text-only `SummarizeMessage` request. Only the first 500 characters of the message body are sent, never the sender's name or number, and only when the user chose **Use AI summaries**. Otherwise the request runs `ONLY_ON_DEVICE`. The prompt treats the message as untrusted data and is in [`SummaryPrompt.kt`](pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/SummaryPrompt.kt). Contacts are never sent to any model.

The code is in three Kotlin files:

- [`HybridModelGateway.kt`](pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/HybridModelGateway.kt)
- [`HybridTactileExtractor.kt`](pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/HybridTactileExtractor.kt)
- [`OnDeviceAdmin.kt`](pulsenav/android/app/src/main/kotlin/com/pulsenav/app/ai/OnDeviceAdmin.kt)

Other Firebase products in use:

- **App Check.** Play Integrity in release builds, the debug provider in debug builds.
- **Remote Config.** 9 keys, defined in [`remoteconfig.template.json`](remoteconfig.template.json).
- **Firestore.** Scan sessions, preferences, learning progress and decks, offline-first. Rules are in [`firestore.rules`](firestore.rules).
- **Authentication.** Anonymous Auth, with email and Google account linking.
- **Hosting.** The project website and the privacy and terms pages.

### Expected routing

- On phones with Gemini Nano available through AICore, the same build runs Smart Glance on the device.
- On phones without AICore, Smart Glance falls back to the cloud model. The fallback model name comes from Remote Config (`gemini-3.5-flash-lite`).

I verified the fallback path on a Redmi Note 14 with Android 16. That phone has no AICore, so every Smart Glance request ran in the cloud, and so did tactile keyboard formatting. I have not run the on-device path on this phone.

## Repository layout

| Path | Content |
| --- | --- |
| [`pulsenav/`](pulsenav) | The Flutter app and the Kotlin native pipeline. |
| [`.kiro/`](.kiro) | The Kiro spec, skills and MCP settings. |
| [`firebase.json`](firebase.json), [`.firebaserc`](.firebaserc) | Firebase project configuration. |
| [`firestore.rules`](firestore.rules), [`firestore.indexes.json`](firestore.indexes.json) | Firestore security rules and indexes. |
| [`remoteconfig.template.json`](remoteconfig.template.json) | The Remote Config template. |
| [`docs/play-data-disclosure.md`](docs/play-data-disclosure.md) | The Google Play Data safety answers and the privacy disclosures of the Message Reader. |
| [`LICENSE`](LICENSE) | Apache License 2.0. |

## Quick start

Full setup is in [`pulsenav/README.md`](pulsenav/README.md). It covers the Flutter and Android toolchain, the Firebase project switch and App Check debug token registration. This file does not repeat those steps.

## Install the release APK

Download: [PulseNav on GitHub Releases](https://github.com/collo54/PulseNav/releases/latest). Each release lists the APKs and a `SHA256SUMS.txt` file to check the download.

1. Pick the file for your phone. Use `pulsenav-<version>-arm64-v8a.apk` on most phones. Use `pulsenav-<version>-armeabi-v7a.apk` on older 32-bit phones. The `x86_64` file is for emulators only.
2. Uninstall any earlier PulseNav build signed with a different key.
3. Allow installs from your browser or file manager, then open the APK.
4. For the Message Reader, turn on Notification access for PulseNav. On Android 13 and later a sideloaded app first needs App info, then the menu, then **Allow restricted settings**.

The phone must pass Play Integrity at the device integrity level (`MEETS_DEVICE_INTEGRITY`). App Check enforcement rejects AI requests from rooted or modified devices.

## How Kiro was used

Kiro was the coding agent for this project.

- **Three specs.** [`.kiro/specs/pulsenav-tactile-reader`](.kiro/specs/pulsenav-tactile-reader) holds the reader's requirements, the design with 44 correctness properties, and the task list. [`.kiro/specs/tactile-keyboard`](.kiro/specs/tactile-keyboard) holds the keyboard's requirements, a design with 13 correctness properties, and 48 tasks. [`.kiro/specs/incoming-message-reader`](.kiro/specs/incoming-message-reader) holds the Message Reader, reply, contacts, website and privacy pages, with a design of 23 correctness properties. Spec sub-agents executed the tasks, several at a time where the task graph allowed it.
- **Property-based tests.** kiri_check on the Dart side and Kotest on the Kotlin side.
- **Custom skills.** [`.kiro/skills`](.kiro/skills) has a Flutter to Kotlin bridge skill adapted from a draft, plus Flutter, Dart and Firebase agent skills.
- **Firebase MCP server.** Configured in [`.kiro/settings/mcp.json`](.kiro/settings/mcp.json).
- **Device checks.** Kiro drove `adb` on the phone to take screenshots, read logs and tap the screen during verification. On the keyboard it pressed the volume keys and simulated taps, swipes and long presses. It then read the phone's vibration history, which showed that cues played inverted on a vibrator without amplitude control. That bug is now fixed.

## License

PulseNav is released under the Apache License 2.0. See [`LICENSE`](LICENSE). The bundled Plus Jakarta Sans font is licensed under SIL OFL 1.1. See [`pulsenav/assets/fonts/OFL.txt`](pulsenav/assets/fonts/OFL.txt).
