---
id: title-seed-entry
title: Seed entry screen with Metal HUD numeric keypad
status: inprogress
priority: 3
track: noita
depends: [title-screen-hud]
blocked-by: []
areas: [ui]
group: main-menu-title-screen
---

## Why

Players need to enter a seed for a new run (macOS keyboard text input + iOS numeric keypad). A Metal HUD keypad keeps everything in the same rendering path as the in-game HUD and pause menu, avoiding SwiftUI/Metal overlay complexity. Seed value passes into `GameModel.newRun(seed:)`.

## Scope

**Changes:**
- `Sources/GamePresentation/DisplayList.swift`: Add title seed entry action tags:
  - `.titleSeedDigit(Int)`, `.titleSeedBackspace`, `.titleSeedClear`, `.titleSeedRandom`, `.titleSeedStart`
- `Sources/GamePresentation/DisplayListState.swift`: Add title screen fields:
  - `seedEntryOpen: Bool`
  - `seedEntryValue: String` (or `UInt64` for current seed)
- `Sources/GamePresentation/HUDLayout.swift`: Add `seedEntryScreen(width:height:state:)` builder:
  - Title: "Seed" text
  - Text display: current seed value (characters or "Random" indicator)
  - Numeric keypad 0–9 grid with hit regions (`.titleSeedDigit(i)`)
  - Buttons: Backspace, Clear, Random, Start
  - Start disabled when no valid seed entered (or always enabled with Random fallback)
- `AppleHost/GameModel.swift`: `newRun(seed: UInt64)` — wrapper around existing `newRun()` that sets the seed before enqueuing `.newRun`. The worker's `.newRun` command already generates a random seed; add an overload or parameter to accept a specific seed.
- `Tests/GamePresentationTests/TitleSeedEntryTests.swift`: Keypad digits produce hit regions, Start button present, random button present

**Non-goals:**
- SwiftUI text field overlays (per PO decision, Metal HUD keypad only)
- Run customization/modifiers (seed-entry-run-customization goal)
- Seed validation beyond basic parse

## Acceptance

- [x] `seedEntryScreen()` returns `DisplayList` with seed value display, 0–9 keypad, Backspace/Clear/Random/Start buttons
- [x] Each digit button has `.titleSeedDigit(i)` hit region at correct non-overlapping grid position
- [x] Random button uses `.titleSeedRandom`; Start uses `.titleSeedStart`
- [x] `GameModel.newRun(seed:)` accepts a `UInt64` seed
- [x] `swift test --parallel -c release` passes
- [x] Xcode macOS Debug build succeeds

## Result

Merge summary: Seed entry screen with Metal HUD numeric keypad. Added `titleSeedDigit(Int)`, `titleSeedBackspace`, `titleSeedClear`, `titleSeedRandom`, `titleSeedStart` action tags with JSON round-trip; `seedEntryOpen`/`seedEntryValue` fields on `DisplayListState`; `seedEntryScreen(width:height:state:)` pure builder in `HUDLayout` with centered "Seed" title, value display, 3x4 keypad grid (1-9, Backspace/0/Clear), Random and Start buttons; `handleActionTag` wiring on `GameModel` for all five tags (digits append, backspace clears last, clear empties, random generates UInt64, start parses or random fallback). 11 new `TitleSeedEntryTests` covering hit regions, grid order/non-overlap, JSON round-trip, Start enable/disable. Full `swift test -c release --parallel` passes; xcodebuild macOS Debug build succeeds.

Unverified dimensions:
- iOS touch targets (44x44pt) at various scales not measured on device.
- Visual alignment of keypad at non-standard viewport heights (e.g., iPhone notch, iPad split view).
- Seed entry persistence across app suspend/resume (not required by acceptance).