---
id: settings-dismiss
title: Close Settings with a visible button or Escape, not a click inside it
status: inprogress
priority: 15
track: noita
depends: []
blocked-by: []
areas: [app-host, ui]
complexity: 3
runner: claude
---

## Why

Seen at 0.231.0 (macOS), from the title and from pause:

- Settings has no close or back button;
- Escape does nothing;
- a click on empty space *inside* the panel closes it.

The only intended-looking way out is a click on the surrounding scrim, which
nothing on screen suggests.

Root cause: the only dismissal wired up is the full-canvas `.settingsClose`
hit region in `HUDLayout.settingsScreen`. The panel registers no hit region of
its own, so clicks on its background fall through to the scrim.
`GameModel.handleEscape()` (`AppleHost/GameModel.swift`) has no `.settings`
branch.

## Scope

- A visible Back/Close button in the panel that uses the existing
  `.settingsClose` action.
- Escape closes Settings and returns to the screen it was opened from.
- The panel absorbs clicks and taps on its empty space.
- Scrim click keeps closing Settings.
- Tests for each path, from both origins (title, pause), plus a test that a
  click on empty panel space does not close.

## Acceptance

- Release macOS build, driven by PID, with before/after screenshots for each
  of: close button, Escape, scrim click (all close and land on the screen
  Settings was opened from) and a click on empty panel space (stays open),
  from both title and pause.
- The close button is fully inside the panel and below the title bar in the
  screenshot, and works by tap on iOS (hit region covered by a test).
- Escape from Settings opened over a paused run returns to pause, not to the
  running game.
- Showcase: scenarios render the world, not app menus; unless one can show
  menus, state that in `## Result` and give the screenshot paths as QA
  evidence.
