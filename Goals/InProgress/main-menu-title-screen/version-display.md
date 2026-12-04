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