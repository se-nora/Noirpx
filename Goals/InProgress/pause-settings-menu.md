---
id: pause-settings-menu
title: Pause overlay and settings screen (audio, graphics, controls)
status: inprogress
priority: 2
track: noita
depends: [pause-worker-flag, pause-overlay-hud, pause-host-integration, settings-store, settings-screen-ui]
blocked-by: []
areas: [app-host, ui]
group: pause-settings-menu
---

## Why

The app has no pause menu and no settings screen. The Metal HUD framework (`GameUI`, `HudBar`, component tree) landed in v0.151 (custom-ingame-ui) — we have the UI primitives and hit-test infrastructure. Audio bus volumes (sfx, ambient, music, voice → master) with UserDefaults persistence landed in audio-bus-model (v0.141.0). Pause + settings are basic game functionality: they unblock accessibility, seed entry, run save/resume, and main menu. Serves PLAN.md's Noita pillars of a playable, polished cave-run experience.

## Scope

**In scope (delivered by sub-goals):**
- Pause overlay rendered via Metal HUD (`GameUI`), blocks game input, shows Resume/Settings/Save&Quit/Restart/New Run/Quit to Menu
- Pause toggled by Escape (macOS) / gesture+button (iOS); simulation worker stops ticking; input consumed by overlay
- Settings screen with tabs: Audio (real), Graphics (stub), Controls (stub), Accessibility (stub)
- Audio sliders control AudioRouter bus gains in real time; persisted to UserDefaults; applied on launch
- Save & Quit and Quit to Menu are disabled placeholders until run-save-resume and main-menu-title-screen deliver

**Out of scope:**
- Full save/load run state (run-save-resume goal)
- Main menu / title screen (main-menu-title-screen goal)
- Full controls remap, gamepad bindings (future controls goal)
- Full accessibility implementation (accessibility-options goal)
- Cross-device sync / iCloud

## Acceptance

- [ ] Pause overlay renders via Metal HUD (`GameUI`); blocks HUD/game input; shows Resume/Settings/Restart/New Run (Save&Quit, Quit to Menu present but disabled)
- [ ] Escape (macOS) / pause trigger (iOS) toggles pause; simulation worker stops ticking
- [ ] Settings screen opens from pause Settings button; Audio/Graphics/Controls/Accessibility tabs present
- [ ] Volume sliders control AudioEngine bus gains in real time
- [ ] Settings persist to UserDefaults and apply on launch
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds