---
id: settings-store
title: Settings persistence store (UserDefaults)
status: inprogress
priority: 1
track: noita
depends: []
blocked-by: []
areas: [app-host]
group: pause-settings-menu
---

## Why

Settings must persist across launches and be applied on launch. `AudioRouter` already persists volumes/mute via `UserDefaultsStorage`, and `GameModel.init` already mirrors persisted audio state. What's missing: a unified settings store for non-audio settings (graphics vsync/FPS cap, controls, accessibility) and a single place to read/write all settings. Serves the settings-audio slice and the applied-on-launch requirement.

## Scope

**Changes:**
- `AppleHost/SettingsStore.swift` (new): `SettingsStore` struct holding audio (delegates to AudioRouter), graphics (vsync, fpsCap, pixelLook), controls (remap map), accessibility (textScale, reducedMotion, highContrast, colorblindMode); persists all to UserDefaults; `apply(on:)` writes values to GameModel/AudioRouter/MetalRenderer
- `AppleHost/GameModel.swift`: expose `settingsStore` or apply graphics settings (vsync → MetalRenderer, fps cap)
- `Tests/AppleHostTests/SettingsStoreTests.swift` — round-trip persistence, defaults, apply-on-launch, audio delegation

**Non-goals:**
- Settings UI (settings-screen-ui)
- Graphics implementation in MetalRenderer beyond vsync flag (future graphics goal)

## Acceptance

- [ ] `SettingsStore` round-trips all values through UserDefaults
- [ ] Default values when no persisted state (fresh install)
- [ ] `apply(on:)` writes audio volumes to AudioRouter and graphics flags to MetalRenderer
- [ ] Applied on launch (GameModel.init reads persisted audio; matches existing mirror behavior)
- [ ] `swift test --parallel -c release` passes