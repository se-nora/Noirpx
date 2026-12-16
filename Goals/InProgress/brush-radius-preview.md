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

## Result

A thin outline of the brush footprint is now drawn at the cursor cell while the
paint tool is active: tinted by material, Erase or explosion, updated with the
radius, clipped at large radii, and hidden over HUD elements and outside the
world. On macOS it follows the pointer; on iOS it is set only while a paint
touch is down. It is built in `GamePresentation` (`BrushOutline.swift`); the
simulation and `Tests/ScenarioFingerprints` are unchanged. The catalog has a
small and a large entry, and `goto brush-outline` is the headless route.

No showcase scenario fits: scenario playback draws no cursor. The headless
captures are the visual evidence, under
`/Users/nora/Noirpx-worktrees/brush-radius-preview/build/launch/visual/`
(pointer coordinates from each run's manifest):

- `a6/brush-outline-r6.png`, `a6/brush-outline-r48.png`: rings centred on the
  pointer at (1680, 945) over rock.
- `a7r6/a7r6-before-walk.png`, `a7r6/a7r6-after-walk.png`: pointer still at
  (1260, 1155) while the camera scrolls; the ring stays under it. This used a
  streamed run (seed 2) because the seed 42 cave camera sits at the world
  corner and cannot scroll; `testPointerCellRecomputedAsCameraMoves` covers the
  same behaviour in the cave run.
- `a8/a8-over-swatch.png` (pointer (1645, 1344) on a swatch, no ring),
  `a8/a8-back-on-world.png` (pointer (1260, 600), ring back).
- `brush-outline-small.png`, `brush-outline-large.png`: catalog pictures on
  black, so they show placement and size only.

Checks: warning-gated `scripts/checks.sh --quick` passed; host and route tests
passed; the Release app launched `--muted` and was closed by its PID.

Unverified:

- iOS touch outline on a device (compile-checked and unit-tested only).
- A real macOS window with a physical mouse, including the mouse leaving it.
- Legibility of the dark edge on light or same-coloured ground: every capture
  is over dark ground, so the dark edge is proven by unit tests only.
- No capture of the ring during held paint or drag, or of it hidden on pause,
  death or the world map (unit and host tests only).
- Clipping at r128 (unit test only).
- Drawing cost at large radii, not measured. Code review left one minor note:
  `BrushOutline.items` builds a temporary array per row.
- iPhone performance.

With the Explosion brush the ring shows the brush radius, not a measured blast
size. When the camera scrolls under a still pointer the ring moves to the new
cell, but held paint and the hover label do not; follow-up
`pointer-cell-follows-camera`.
