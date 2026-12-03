---
id: pause-settings-menu
title: Pause overlay and settings screen (audio, graphics, controls)
status: planning
priority: 2
track: noita
depends: []
blocked-by: []
areas: [app-host, ui]
---

## Why

The app has no pause menu, no settings screen, no title screen. Metal HUD framework (`GameUI`, `HudBar`, component tree) landed in 0.151 (custom-ingame-ui) — we have the UI primitives. Pause + settings are basic game functionality and unblock accessibility, seed entry, and main menu.

## Scope

**Pause overlay (Metal HUD):**
- Semi-transparent full-screen overlay triggered by Escape (macOS) / gesture+button (iOS)
- Buttons: Resume, Settings, Save & Quit (deferred to run-save-resume), Restart, New Run, Quit to Menu
- Pauses simulation tick (worker respects pause flag); input consumed by overlay
- Uses `GameUI` component tree for hit-test + rendering

**Settings screen (push from pause / main menu):**
- Audio: master volume, SFX volume, music volume, spatial toggle (uses AudioEngine bus API)
- Graphics: vsync, FPS cap, texture quality (atlas mip bias), pixel look toggle
- Controls: remap keyboard/mouse (macOS), touch layout preview (iOS), gamepad bindings
- Accessibility: colorblind modes, text scale, reduced motion, high contrast — stubs here, full impl in accessibility-options goal
- Persisted to `UserDefaults` (or app sandbox plist); applied on launch

## Acceptance (first cut)

- [ ] Pause overlay renders via Metal HUD (`GameUI`), blocks input to game, shows Resume/Settings/Restart/New Run
- [ ] Escape (macOS) / pause button (iOS) toggles pause; simulation stops ticking
- [ ] Settings screen with Audio/Graphics/Controls/Accessibility tabs
- [ ] Volume sliders control AudioEngine bus gains in real time
- [ ] Control remap persists to UserDefaults and applies on next launch
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds