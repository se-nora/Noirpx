---
id: brush-radius-preview
title: Show the brush radius at the cursor
status: inprogress
priority: 14
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [hud, app-host]
runner: claude
---

## Why

The brush radius goes up to 128 cells and also sizes painted explosions. The
only readout is the material picker header (`Sand r3`), and nothing shows the
size or the brush once the picker is closed. So a player cannot see how big a
stroke or blast will be before committing it.

## Scope

- macOS: while the paint tool is the active pointer action and the pointer is
  over the world, draw a thin outline of the brush footprint (`BrushShape` at
  the current radius) centred on the cursor cell. It is tinted by the selected
  brush: the material colour, Erase, or an explosion tint. Not drawn while the
  pointer is over a HUD element or outside the world view.
- iOS: no hover, so the outline shows only while a paint touch is down, at the
  touch cell.
- The outline is presentation only: it reads host input state and the camera,
  is built in `GamePresentation`'s display list, and never touches the
  simulation. It follows radius steps immediately. A radius larger than the
  view is clipped, not skipped.
- Add a `Sources/HUDRender/UICatalog.swift` entry with the outline at a small
  and a large radius. Add a headless route in `scripts/headless-states/` and a
  line in `docs/game-states.md`, using the pointer command the headless session
  offers (add a pointer-move command if none exists, documented with the
  route).
- Non-goals: a text label at the cursor, gameplay changes, the radius steps,
  touch gesture changes.

## Acceptance

- Presentation test: with the paint tool active and the pointer at a world
  cell, the display list holds the outline centred on that cell with radius
  r x cell scale at r = 1, 24 and 128. It is absent when the pointer is over a
  HUD hit region or outside the world, and absent on iOS with no touch down.
- Presentation test: the tint differs between a material, Erase and Explosion.
- Headless captures at r6 and r48 over rock, opened and described in the QA
  evidence; the catalog pictures are in the merge report.
- All `Tests/ScenarioFingerprints` files are unchanged (no simulation change).
- `scripts/checks.sh --quick` passes with no new warnings; macOS app builds and
  launches `--muted`.
- Showcase: scenario playback draws no cursor, so no scenario fits. Result says
  so, and the headless captures are the visual evidence.
- Unverified and stated in Result: iOS touch display on a device.
