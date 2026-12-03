---
id: main-menu-title-screen
title: Main menu / title screen with run start, seed entry, and settings
status: planning
priority: 3
track: noita
depends: [pause-settings-menu]
blocked-by: []
areas: [app-host, ui]
---

## Why

The app launches straight into a Cave Run with a random seed. There is no title screen, no way to pick a seed, and no path to settings or saved runs. A Noita-like roguelite needs a front-end: start new run, continue saved run, enter seed, settings, quit.

## Scope

**Title screen (Metal HUD, builds on `pause-settings-menu` component tree):**
- Game logo / title (procedural text render via BitmapFont)
- Buttons: New Run, Continue (if a save exists), Settings, Quit
- Background: idle animated material vignette or static logo

**New Run flow:**
- Seed field (text input on macOS; numeric keypad on iOS) with "Random" button
- Optional run modifiers staged here (deferred to seed-entry-run-customization)
- Start button → existing `GameModel.newRun(seed:)` path

**Continue flow:**
- Reads save slot metadata (level, biome, depth, gold, time)
- Loads run via `run-save-resume`

**State machine:**
- Add `AppScreen` enum to `GameModel`: `.title`, `.playing`, `.paused`, `.settings`, `.died`
- HostView switches on screen; simulation worker only ticks in `.playing`
- Death summary returns to title / new run

## Acceptance (first cut)

- [ ] `AppScreen` state machine drives HostView; app launches to `.title`
- [ ] Title screen with New Run, Continue, Settings, Quit
- [ ] Seed text entry (macOS keyboard, iOS numeric pad) passes a fixed seed into `newRun`
- [ ] Continue button enabled only when a save exists; loads via run-save-resume
- [ ] Settings button opens pause-settings-menu settings screen
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds; app launches to title, starts a run from it