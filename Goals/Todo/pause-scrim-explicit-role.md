---
id: pause-scrim-explicit-role
title: Give the pause scrim its own role and stop panel presses from resuming
status: todo
priority: 50
epic: interface
depends: [settings-scrim-explicit-role]
blocked-by: []
areas: [app-host, ui]
runner: claude
complexity: 3
---

## Why

The pause overlay has the two faults that Settings had:

- The full-canvas scrim and the Resume button both carry `.pauseResume`, so
  `HUDAccessibility.elementSpecs` builds two "Resume" elements, one covering
  the whole canvas. Seen in the headless `ui` list at 0.467.0.
- The panel has no hit region, so a press on its empty space (the title row,
  the gaps between buttons) falls through to the scrim and resumes the run. In
  a hardcore run the greyed Save & Quit button has no hit region either, so by
  the code pressing it resumes the game instead of doing nothing.

## Scope

- `HUDLayout.pauseOverlay`: the scrim carries its own tag, `.pauseScrim`, and
  the panel gets a `.hudPanel` region between the scrim and the buttons.
- `GameModel.handleActionTag`: `.pauseScrim` resumes, like the Resume button.
- `HUDAccessibility.elementSpecs`: no element for `.pauseScrim`, by tag.
- Every exhaustive switch, JSON round trip and tag list covers the new tag.
- Tests that find the pause scrim by its size or by being the first region use
  the tag instead (`PauseOverlayTests`, `PauseIntegrationTests`,
  `PauseSaveSlotsLayoutTests`, `StatusErrorLayoutTests`).
- `docs/interfaces/hud.md` describes the pause scrim and panel regions.

Out of scope: the look and layout of the pause menu, Escape, the save picker
and its dialogs, and accessibility elements of the HUD under the overlay.

## Acceptance

- No production or test code tells the pause scrim from the Resume button by
  geometry or by position in the list.
- A test asserts, on every canvas in `PauseSaveSlotsLayoutTests` and on
  480x270, with Save & Quit enabled and greyed: one full-canvas `.pauseScrim`
  region, exactly one "Resume" element at the button's rect, and no element
  for the scrim or the panel.
- A test asserts that a hit on the panel's title row, on a gap between two
  buttons and on the greyed Save & Quit returns `.hudPanel`. The same test
  fails on `main`.
- Hosted tests dispatch the hit tag to `GameModel`: a scrim press and the
  Resume button resume the run; a press on empty panel space and on the greyed
  Save & Quit leave it paused.
- While the save picker or its confirmation is open, the pause overlay still
  adds no hit regions.
- Release macOS app, headless and muted: a click on a gap between buttons
  stays paused with the tick unchanged, the same holds for the greyed
  Save & Quit in a hardcore run, and a click on the dimmed area resumes.
  Capture paths are in the QA evidence.
- The `ui` command on the pause screen lists `pauseResume` once, at the button.
- The pause pictures from `HUDRender --catalog` are unchanged against `main`.
- Showcase: scenarios render the world, not app menus; state that in
  `## Result`.

## Result

Written at delivery.
