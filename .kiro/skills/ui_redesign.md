# PulseNav Flat Editorial Redesign: Working Guide

Spec: `.kiro/specs/pulsenav-tactile-reader` (requirements 2.8, 2.9 and 10.1 to 10.37; design section "Flat Editorial Visual Design"; Properties 40 to 43; task 9.20).

## Rule

Change only presentation: `ThemeData`, text styles, decoration, layout, colors, icons. Do not change OCR, hybrid routing, haptic waveforms, deck persistence or sync, state, providers, callbacks, or `Semantics` labels. The Deafblind user relies on haptics, which stay as they are. The redesign serves caregivers and partially sighted users. Run it after task 9.18 and keep its volume key wiring.

## Style

A flat editorial puzzle style: near-white canvas, flat pastel rounded tiles with dark ink, thin dark outlines, pill buttons, no shadows. Name no third-party app or brand anywhere in code, docs or commits. Never commit the third-party screenshot folder `UI UX -20261123T185914Z-1-001/` (it is gitignored).

## Tokens (Light; `AppColorPalette`, requirement 2.8 and 2.9)

| Token | Value |
|---|---|
| canvas / surface | #F8F9FC / #FFFFFF |
| ink (text, icons, borders) | #1D2226 |
| inkSecondary / inkMuted | #4A4E54 / #8C9196 |
| disabledFill, hairline | #E5E7EB |
| calloutCream | #FFF4DE |
| periwinkle, sky, cyan | #9299F8, #6AC1FA, #35D6F7 |
| mint, lime, amber | #96E08D, #CEDB65, #F0CE54 |
| danger | #B42318 |

- Text on a pastel fill is always ink, never white.
- Dark keeps its colors and darkens the pastels until text on them is 4.5:1 or better.
- High-Contrast keeps #FFD600 on #000000 with 2dp borders and has no pastels.
- Keep all 17 original palette fields and add the 12 new ones, non-null in all three palettes.

## Typography (requirement 10.6 to 10.8)

Plus Jakarta Sans bundled in `pulsenav/assets/fonts/` (500, 600, 700, 800) with its SIL OFL file, declared in `pubspec.yaml` and listed in the README. No runtime font download (no `google_fonts` fetch).

| Style | Spec |
|---|---|
| Screen title | 22 sp, w800, letterSpacing -0.3 |
| Hero readout | 32 sp, w800, tabular figures |
| Card title, section | 18 sp, w700 |
| Body | 15 sp, w500, height 1.35 |
| Pill, badge | 14 sp, w600 |
| Morse strings | monospace, tabular figures |

No overflow at 200% font scale.

## Shapes

Elevation 0 everywhere. Cards radius 14 with a 1 px hairline. Tiles radius 16. Fields radius 12. Morse tiles radius 10. Pad gap 10. Pills use `StadiumBorder`.

## Pill contract (one shared widget; requirements 10.9 to 10.11)

| State | Look | Semantics value |
|---|---|---|
| enabled | surface fill, 1.2 px ink border | existing state word, such as "Ready" |
| selected | periwinkle fill, 1.5 px ink border, leading check icon | "Active", "On" or "Playing" |
| disabled | #E5E7EB fill, no border, muted text | "Disabled" or "Off" |

- Minimum height 56dp, and 72dp for primary edge-anchored actions. The 44 to 48 px of the old draft is rejected (requirement 2.7).
- Hit area at least 56x56dp.
- Replace the "○ Off / ○ Ready / ✓ Active" text. The state word moves into the Semantics value, so TalkBack still announces it. The check icon and border weight are the non-color cue.
- High-Contrast uses 2dp borders.

## Navigation (requirements 10.12, 10.13)

Visible labels Reader, Drill, Tune, Decks on one line, never wrapped. The Semantics labels are the full names (Live Tactile Reader, Learn Morse Drill, Calibration and Sensitivity, Practice Decks and Caregiver Sync). The bar is at least 72dp high with a periwinkle indicator pill. App bar titles use the short names with the full name as the header Semantics label. Activity-Start haptics are unchanged.

## Chips (requirements 10.16, 10.17; pure `ui/chip_style.dart`)

Every chip has an icon and a text label. Color alone never carries meaning.

| Input | Style |
|---|---|
| route ON-DEVICE | mint |
| route CLOUD | white, outlined |
| route DEEP VERIFY | periwinkle |
| route OFFLINE FALLBACK | amber |
| confidence 0.80 or more | mint |
| confidence 0.30 to 0.79 | white, outlined |
| confidence below 0.30, or low-confidence | cream callout "Could not read. Try Deep Verify", amber 1.5 px border, no confidence chip |

## Screens

- **Reader:** Spell | Smart Glance segmented pills; full-width Smart Glance and Deep Verify pills of 72dp or more; hint "Volume Up: Smart Glance · Volume Down: Deep Verify"; white AI card with a hero text, chips and a Replay pill; Routing Inspector with hairline rows and a pill expander.
- **Drill:** segmented progress track (done mint, current amber with a 1.5 px ink ring, upcoming grey, Semantics "Prompt 2 of 6"); block-path row; Morse tiles in a 1.5 px ink ring with an empty placeholder; keypad keeps three full-height columns (DOT sky, SUBMIT/SPACE white with ink border, DASH amber) with a 2dp pressed ring; "Block complete" card using data the session already has.
- **Decks:** stats row (Attempts, Accuracy %, Avg ms, Trend) from the existing weekly summary; Mon to Sun week track from local `drill_attempts` of the current week (practiced amber with a check, other days grey); deck cards by source (caregiver periwinkle or amber, Quickstart sky, sentence mint); prompt-count badge with plural ("1 prompt", "8 prompts"); share code ticket with a "Copy code" pill (`Clipboard`, tactile confirmation, live region "Code copied"); outlined fields; full-width Save deck and Publish pills; cream banner. Investigate and dedupe the duplicate "Deck 01".
- **Tune:** white section cards; ink track, periwinkle active track, 28dp thumb; large tabular value with unit; pill selector for the debug override.
- **Onboarding and initialization:** same tokens.

## Gamification limits (requirements 10.34, 10.35)

Presentation only. No new persisted data, no new providers beyond read-only derivations, no sound, no animation over 300 ms. Disable non-essential animation when `MediaQuery.disableAnimations` is true.

## Order of work

1. Tokens, typography, spacing and `app_theme.dart`.
2. Shared widgets: pill, chips, progress track, week track, and the pure helpers.
3. Screens, one at a time. Keep every callback, provider, Semantics label and haptic call.
4. Tests (contrast, chip mapping, progress segments, week track, widget tests) and a phone check: Reader, Drill, Tune and Decks in Light, Dark and High-Contrast, no overflow at 200% font, TalkBack reads the full destination names.
