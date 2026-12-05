---
id: main-menu-title-screen
title: Main menu / title screen with run start, seed entry, and settings
status: inprogress
priority: 3
track: noita
depends: [app-screen-state-machine, title-screen-hud, title-seed-entry, newrun-seed-command, title-continue-flow, settings-integration, quit-action, version-display, title-death-return, pause-settings-menu, save-load-game-model, save-slot-metadata, save-store-io]
blocked-by: []
areas: [app-host, ui]
group: main-menu-title-screen
---

## Why

The app launches straight into a Cave Run with a random seed. There is no title screen, no way to pick a seed, and no path to settings or saved runs. A Noita-like roguelite needs a front-end: start new run, continue saved run, enter seed, settings, quit. This parent goal groups the sub-goals that deliver the complete title screen flow.

## Scope

This is a parent/index goal. The actual work is in its sub-goals:

- **app-screen-state-machine**: AppScreen enum (.title, .playing, .paused, .settings, .died) in GameModel; HostView switches on screen; simulation worker only ticks in .playing
- **title-screen-hud**: Metal HUD component tree for title screen (logo, New Run, Continue, Settings, Quit, version, static BitmapFont background)
- **title-seed-entry**: Metal HUD custom numeric keypad for seed entry (both platforms), Random button, Start button
- **newrun-seed-command**: `newRun(seed: UInt64)` command path through `RunControlRequest` → `SimulationWorker` → simulation core
- **title-continue-flow**: Read save slot metadata for Continue button; load via run-save-resume
- **settings-integration**: Settings button opens pause-settings-menu settings screen (reuses tabbed UI)
- **quit-action**: Quit button terminates app on macOS only; omitted on iOS
- **version-display**: Show `CFBundleShortVersionString` below logo on title screen
- **title-death-return**: Modify summaryOverlay buttons to go to title screen instead of direct restart/new run

## Acceptance

- [ ] All sub-goals merged and validated
- [ ] App launches to title screen with logo, buttons, version
- [ ] New Run opens seed entry; seed passes to newRun()
- [ ] Continue loads saved run when saves exist (disabled otherwise)
- [ ] Settings opens pause-settings-menu settings screen
- [ ] Quit terminates app (macOS only)
- [ ] Death summary returns to title screen
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds; app launches to title, starts a run from it