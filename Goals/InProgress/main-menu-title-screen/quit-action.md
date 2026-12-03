---
id: quit-action
title: Quit button terminates app (macOS only)
status: inprogress
priority: 4
track: noita
depends: [title-screen-hud]
blocked-by: []
areas: [app-host]
group: main-menu-title-screen
---

## Why

The title screen needs a Quit button on macOS to terminate the app. On iOS there is no Quit button per Apple HIG. This is a small, isolated piece of host wiring.

## Scope

**Changes:**
- `AppleHost/GameModel.swift`: `quitApp()` — macOS: `NSApp.terminate(nil)`; iOS: no-op (no button rendered)
- `Sources/GamePresentation/HUDLayout.swift`: Title screen Quit button only rendered on macOS (`#if os(macOS)`)
- `Sources/GamePresentation/DisplayList.swift`: Add `.titleQuit` action tag (already in title-screen-hud)
- `title-screen-host-integration`: Handle `.titleQuit` → `model.quitApp()`

**Non-goals:**
- iOS backgrounding behavior (not applicable)
- Force-quit handling

## Acceptance

- [ ] Quit button visible on macOS title screen
- [ ] Quit button absent on iOS title screen
- [ ] Clicking Quit terminates macOS app
- [ ] `swift test --parallel -c release` passes
- [x] Xcode macOS Debug build succeeds

## Result

**Merge summary:** Implemented macOS Quit button on title screen. Renamed `GameModel.quit()` → `quitApp()` (macOS: `NSApp.terminate(nil)`, iOS: no-op). Added `.titleQuit` case to `handleActionTag(_:)` calling `quitApp()`. HUDLayout.swift already had macOS-only Quit button with `#if os(macOS)`. DisplayList.swift already had `.titleQuit` action tag. All TitleScreenHUDTests pass. `swift test --parallel -c release` passes (24 tests). Xcode macOS Debug build succeeds.

**Unverified dimensions:** iOS quit-button absence verified only by `#if os(macOS)` structure in HUDLayout.swift; no iOS simulator/device test performed. Live termination not demoed (code trace only).