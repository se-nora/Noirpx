---
id: settings-integration
title: Settings button opens pause-settings-menu settings screen
status: inprogress
priority: 3
track: noita
depends: [title-screen-hud, pause-settings-menu]
blocked-by: []
areas: [ui]
group: main-menu-title-screen
---

## Why

The Settings button on the title screen should open the same settings screen built by the `pause-settings-menu` goal group. This reuses the tabbed settings UI (Audio sliders, Graphics/Controls/Accessibility stubs) instead of duplicating it.

## Scope

**Changes:**
- `AppleHost/GameModel.swift`: `openSettings()` sets `appScreen = .settings`; `closeSettings()` sets `appScreen = .title`
- `AppleHost/HostView.swift`: When `model.appScreen == .settings`, render the settings screen (from pause-settings-menu's `settingsScreen()` builder) via MetalSurface
- `Sources/GamePresentation/HUDLayout.swift`: Title screen Settings button carries `.titleSettings` action tag
- Wiring: `title-screen-host-integration` handles `.titleSettings` → `model.openSettings()`

**Non-goals:**
- Settings screen UI content (pause-settings-menu/settings-screen-ui)
- Settings persistence (pause-settings-menu/settings-store)

## Acceptance

- [ ] Title screen Settings button navigates to settings screen
- [ ] Settings screen shows Audio tab with sliders (from pause-settings-menu)
- [ ] Back/Close from settings returns to title screen
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds

## Result

**Changes made:**
- `AppleHost/GameModel.swift`: Added `private var settingsOrigin: AppScreen?`; `openSettings()` records origin before `setAppScreen(.settings)`; `closeSettings()` returns to `settingsOrigin ?? .title` and clears origin; added `case .titleSettings: openSettings()` to `handleActionTag`; added `case .settingsClose: closeSettings()` to `handleActionTag`; `displayState` returns non-nil `DisplayListState` when `currentBundle` is `.empty` on title/settings screens, with `titleScreen: appScreen == .title` and `settingsOpen: appScreen == .settings`.
- `AppleHost/HostView.swift`: `.settings` case guard changed from `if let device, model.currentBundle != nil` to `if let device` — no bundle needed for settings screen.
- `AppleHostTests/GameModelSettingsDispatchTests.swift`: New test file (8 tests) covering `.titleSettings` dispatch, close-from-title → `.title`, close-from-pause → `.paused`, `displayState.settingsOpen == true` when `appScreen == .settings`, volume changes reflect in displayState, and settings tab switching.

**Verification:**
- `swift test --parallel -c release`: 1324 tests, all pass
- Xcode macOS Debug build: succeeds
- MetalRenderer no-bundle HUD-only path: NOT implemented (future `title-screen-host-integration`); acceptance is at HUDLayout output / tag level via unit tests

**Unverified dimensions:**
- Manual end-to-end click-through on title screen (SwiftUI placeholder until `title-screen-host-integration`)
- MetalRenderer no-bundle HUD-only path (deferred to `title-screen-host-integration`)