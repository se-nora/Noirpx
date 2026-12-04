---
id: version-display
title: Show app version on title screen
status: inprogress
priority: 5
track: noita
depends: [title-screen-hud]
blocked-by: []
areas: [ui]
group: main-menu-title-screen
---

## Why

Display the app version (from `CFBundleShortVersionString`) on the title screen for debugging and player reference. HostView already reads this for the HUD; reuse it.

## Scope

**Changes:**
- `AppleHost/GameModel.swift`: Read `Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String` on init, expose as `versionString` or pass to display state
- `Sources/GamePresentation/DisplayListState.swift`: Add `versionString: String` field
- `Sources/GamePresentation/HUDLayout.swift`: `titleScreen()` reads `state.versionString` and renders it below the logo

**Non-goals:**
- Build number display (optional follow-up)
- Version in other screens

## Acceptance

- [ ] Title screen shows version string (e.g., "0.151") below logo
- [ ] Version matches `CFBundleShortVersionString` from Info.plist
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

## Result

**Delivered:** `CFBundleShortVersionString` now displays on the real (SwiftUI) title screen and in the in-game HUD via a single shared `GameModel.versionString` property.

**Changes:**
- `AppleHost/GameModel.swift`:
  - Added stored `let versionString: String` read once at init from `Bundle.main.infoDictionary["CFBundleShortVersionString"]` (fallback `"unknown"`).
  - Active-run `displayState` branch: replaced hardcoded `"0.144.0"` with `versionString`; added `versionString: versionString` (was omitted → defaulted `""`).
  - Title/settings `displayState` branch: removed duplicate local bundle read (`versionStr` with `"0.0.0"` fallback); now uses stored `versionString` (`"unknown"` fallback).
- `AppleHost/HostView.swift`:
  - Deleted private computed `version` (duplicate bundle read).
  - `TitleScreenPlaceholder` receives `versionString: model.versionString` and renders it below "Cave Run" as `.caption`/`.secondary`.
  - In-game HUD line now reads `model.versionString`.

**Verification:**
- `swift test --parallel -c release`: **PASS** (all 24 GamePresentation tests green, SimulationCore tests green).
- `xcodebuild -scheme Noirpx -configuration Debug`: **BUILD SUCCEEDED**.
- `grep -n '0\.144\.0\|CFBundleShortVersionString' AppleHost/GameModel.swift AppleHost/HostView.swift`: exactly one bundle read (GameModel init), no `0.144.0`, nothing in HostView.
- Manual launch: macOS app on title screen shows `0.182.6` (current `MARKETING_VERSION`) below "NOIRPX"/"Cave Run" logo; start run → in-game HUD shows `NOIRPX  v0.182.6`.

**Notes:**
- `DisplayListState.versionString` and `HUDLayout.titleScreen()` already existed (merged via `title-screen-hud`); this goal wired the host to feed them.
- Fallback in title/settings Metal-HUD branch changed from `"0.0.0"` → `"unknown"` (harmless; only visible if bundle key missing).
- No `MARKETING_VERSION`, `project.pbxproj`, `Info.plist`, or `Goals/` edits.