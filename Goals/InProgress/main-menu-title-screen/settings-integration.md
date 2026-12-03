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