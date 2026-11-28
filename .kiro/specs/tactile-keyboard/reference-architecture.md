# PulseNav: Assistive Tactile Keyboard & Message Reader Architecture

## 1. Problem Statement
Individuals who are **DeafBlind** (and/or non-speaking) face severe barriers when using modern touchscreen smartphones:
* **Output Barrier:** Standard screen readers (e.g., Android TalkBack) rely on synthesized speech, while physical refreshable Braille displays are costly, bulky, and require external hardware. Reading long messages character-by-character in Morse code is also slow and cognitively exhausting.
* **Input Barrier:** Conventional QWERTY touch keyboards have small, densely packed keys that require visual confirmation and fine spatial targeting, making independent text entry nearly impossible without sight or audio feedback.

**Objective:** Expand the existing **PulseNav** Flutter + Kotlin application (which already features functional VibroMorse haptics, learner decks, and Firebase Remote Config) into a complete, low-latency, two-way communication system using only a smartphone's built-in screen, volume buttons, and vibration motor.

---

## 2. Core System Design

### A. Four-Quadrant Spatial VibroMorse Keyboard (Input)
* **Spatial Layout:** The keyboard surface is divided into **4 large, edge-to-edge touch regions**:
  1. Top-Left
  2. Top-Right
  3. Bottom-Left
  4. Bottom-Right
  *(Using the four corners of the screen gives DeafBlind users unmistakable physical landmarks via the phone's bezel/edges.)*
* **Paged Character Map:** Each page holds 4 distinct characters (letters, numbers, or punctuation).
* **Hardware Volume Button Navigation & Quick Scroll:**
  * Pages are changed using physical **Volume Up** and **Volume Down** buttons rather than touch swipes, preventing accidental touches on the 4-quadrant touch surface.
  * **Quick Scroll (Debounced Haptics):** Users can press Volume Up/Down multiple times rapidly to jump across pages; the Morse code page number only vibrates once the user pauses scrolling (~350–450 ms debounce), avoiding overlapping vibration queues.
* **Explore-by-Touch vs. Commit & Send Gestures:**
  * **Single Tap (Explore):** Vibrates the quadrant's character in Morse code so the user can verify the key before typing.
  * **Double-Tap (Commit):** Inserts the verified character into the active text field.
  * **Hold / Long Press (Format & Send):** Sends the accumulated spaceless/raw character buffer through the native Kotlin **Firebase AI Logic** pipeline to reconstruct spaces, punctuation, and minor typos into a clean readable message, then commits and submits it—eliminating the need for Space and Backspace keys.

### B. Incoming Message Reader via Firebase AI Logic (Output)
When a user opens a messaging app (e.g., WhatsApp, SMS, Telegram) and triggers the "Read Last Message" action:
1. The system captures the active chat screen or message content.
2. The capture is passed directly to **Firebase AI Logic on the Kotlin side** (multimodal/text inference).
3. Firebase AI Logic identifies the latest incoming message and condenses it into an **ultra-concise summary of no more than 5 words (optimally 3 words)** so DeafBlind users receive the core meaning rapidly and accurately via Morse haptics without fatigue.

---

## 3. Technical Implementation Avenues (Flutter + Kotlin)

### Part 1: System-Wide Keyboard (`InputMethodService`) & Haptics Bridge
* **Native Kotlin `InputMethodService`:**
  * Registers PulseNav as a system-wide Android keyboard selectable in Settings so users can type inside any messaging app.
  * Intercepts `onKeyDown` for `KEYCODE_VOLUME_UP` and `KEYCODE_VOLUME_DOWN` while the keyboard view is active to drive Quick Scroll page navigation.
  * Uses `currentInputConnection.commitText(...)` and `performEditorAction(...)` to insert the AI-formatted message and trigger send.
* **Haptics Engine Reuse:**
  * Shares PulseNav's existing reliable haptic engine / low-latency native Kotlin `Vibrator` (`VibrationEffect`) pipeline directly inside the Kotlin service layer so both the Flutter learner decks and the system IME share identical Morse timing and responsiveness.

---

### Part 2: Native Kotlin Firebase AI Logic Pipeline (Prefer On-Device + Remote Config)
All AI message formatting (outgoing) and multimodal screen extraction/summarization (incoming) runs directly in **Kotlin** using the **Firebase AI Logic Android SDK**:
* **Hybrid Inference (`PREFER_ON_DEVICE`):**
  * Configured with inference mode set to **prefer on-device** execution (Gemini Nano via AICore where supported on device) with automatic cloud fallback via Firebase AI Logic when on-device inference is unavailable or unsupported.
  * **Benefits:** Near-instant latency for DeafBlind real-time conversation, offline resilience for keyboard text formatting, and enhanced privacy for screen captures and personal messages.
* **Integration with Existing Firebase Remote Config:**
  * Uses the **existing Firebase Remote Config** setup already integrated in PulseNav to dynamically control model names, prompt templates (e.g., tuning the 3–5 word summary constraint or outgoing text cleanup prompt), inference mode flags, and fallback thresholds without requiring app store updates.

---

### Part 3: Screen Capture & Message Extraction Avenues (Kotlin)
To feed the latest incoming message into the Kotlin Firebase AI Logic multimodal/text pipeline:

#### Avenue 1: `AccessibilityService.takeScreenshot()` + Multimodal Firebase AI Logic (Recommended Primary Path)
* **How it works:**
  1. User presses a dedicated trigger (e.g., dual-volume hold or a dedicated trigger bar above the 4-quadrant keyboard).
  2. Kotlin invokes `AccessibilityService.takeScreenshot()` (Android 11+ / API 30+—no repeated permission dialogs once Accessibility is granted).
  3. The cropped screenshot `Bitmap` (excluding the keyboard area) is passed directly into Kotlin's **Firebase AI Logic** (`PREFER_ON_DEVICE`), which simultaneously reads the latest incoming chat bubble and outputs a **3–5 word summary**—replacing traditional OCR completely.
  4. The 3–5 word result is immediately played via PulseNav's VibroMorse haptic engine.

#### Avenue 2: `AccessibilityService` UI Node Tree + Text Firebase AI Logic (Fastest Text-Only Path)
* **How it works:**
  1. Traverses `rootInActiveWindow` (`AccessibilityNodeInfo`) to extract the bottom-most message text node directly as a `String`.
  2. Passes the extracted text string to Kotlin's **Firebase AI Logic** to condense it to **3–5 words** before vibrating in Morse.
* **Benefit:** Even faster than bitmap capture when standard text views are exposed; Avenue 1 acts as a seamless visual fallback for custom canvases or image-heavy chats.

#### Avenue 3: `NotificationListenerService` (Background Incoming Alert Path)
* **How it works:**
  1. Listens to `onNotificationPosted` for messaging notifications and extracts `MessagingStyle` text.
  2. Pre-summarizes the message to 3–5 words via Kotlin Firebase AI Logic and triggers a subtle "New Message Ready" haptic pulse so the user can play it on demand.

---

## 4. Recommended UX Safeguards for DeafBlind Usability
* **Distinct Non-Morse System Cues:** Use sharp, unmistakable `VibrationEffect` pulses for system states (*Quick Scroll Tick*, *Page Number Ready*, *Character Committed*, *AI Processing*, *Message Sent*, *Error/Offline Fallback*) so they are never confused with Morse dots and dashes.
* **Emergency Clear / Undo Gesture:** Provide a deliberate multi-finger tap or simultaneous Volume Up + Down hold to clear the current unformatted buffer if a user makes multiple accidental double-taps before holding to send.
* **Playback Controls:** During incoming summary playback, allow a single tap anywhere to pause/replay the 3–5 word summary so the user can verify every word comfortably.