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

- [ ] `seedEntryScreen()` returns `DisplayList` with seed value display, 0–9 keypad, Backspace/Clear/Random/Start buttons
- [ ] Each digit button has `.titleSeedDigit(i)` hit region at correct position
- [ ] Random button uses `.titleSeedRandom`; Start uses `.titleSeedStart`
- [ ] `GameModel.newRun(seed:)` accepts a `UInt64` seed
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds