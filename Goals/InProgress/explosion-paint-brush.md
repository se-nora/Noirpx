---
id: explosion-paint-brush
title: Draw explosions with the paint tool, sized by the brush radius
status: inprogress
priority: 3
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [sim-rules, app-host, hud]
runner: claude
---

## Why

Nora wants to draw explosions with the material paint tool: the radius setting
sizes the blast, and the radius cap is lifted so blasts (and strokes) can be big.

## Scope

- Add an Explosion entry to the paint tool's selection, on macOS and iOS, next
  to the materials and visible in the HUD. It is a brush action, not a new
  `Material`.
- Painting with it sets off an explosion at the cursor whose radius is the brush
  radius. Power scales with radius where needed so a bigger blast is visibly
  bigger in rock too, not only a wider flash.
- Holding or dragging draws a trail: a click gives one blast, and the next one
  fires only after the cursor has moved about a radius or a short repeat
  interval has passed. No blast per tick at one spot.
- The explosion goes through the simulation command path and
  `applyExplosion`, deterministic and replayable. It hurts the player and
  creatures like any other explosion.
- Lift the brush cap of 10 (`GameModel.setBrushRadius`,
  `HeldInput.setBrushRadius`) for materials and explosions alike. Replace it
  with one named upper bound of 128 cells. Make large radii quick to reach
  (larger steps at larger sizes, or key repeat).
- Large blasts must not be cut off: `maxBlastCellsPerTick` is 512
  (`ExplosionConstants.swift`), less than the disk of a radius 13 blast. Raise,
  scale or spread the budget, keeping chain reactions bounded; check the debris
  limit with it.
- Large material strokes enqueue one entry per cell. Make that cheap enough at
  the new bound.
- Out of scope: retuning bomb and spell explosions
  (`explosion-power-tuning`), camera shake (`explosion-camera-shake`).

## Acceptance

- Core tests: blast radius equals brush radius at 1, 10, 32 and 128; the
  destroyed area grows with radius; no truncation at 128; same inputs give the
  same cells.
- A test: holding still gives blasts only at the repeat interval; dragging
  spaces them.
- A test: the radius goes past 10 and stops at the named bound.
- Existing bomb and explosive-spell results are unchanged.
- Measured Release tick time for one blast and one material stroke at radius 32,
  64 and 128 is in `## Result`; at 32 neither misses the 60 Hz tick budget, and
  any miss above that is stated.
- A showcase scenario draws small and large explosions.
