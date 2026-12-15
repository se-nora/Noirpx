---
id: entity-render-interpolation
title: Draw creatures and projectiles between tick positions
status: inprogress
priority: 38
complexity: 6
track: noita
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The rendering pipeline parent goal asks for layers "with interpolation". Only the camera
interpolates: `RenderContext.interpolationAlpha` is hardcoded to 0 and never read, and creatures
and projectiles are drawn at integer tick positions.

## Scope

- Carry each creature's and projectile's previous position to the renderer and blend it with the
  current one by the same publication-phase alpha the camera uses.
- New or teleported entities draw at their current position.
- Presentation only: no simulation, save or digest change.

Out of scope: particles (particle-age-across-ticks), sub-cell camera scrolling.

## Acceptance

- A headless test composites a creature moving 4 cells per tick at alpha 0.5 and finds its sprite
  between the two tick positions.
- The same test for a projectile.
- A newly spawned entity and a removed entity draw no interpolated ghost.
- At alpha 1 the composited layers are byte-identical to today's.
- `scripts/checks.sh <worktree> --full` passes.

## Result

Creatures and projectiles are now drawn between the previous and current tick positions, using the same frame pair and alpha the camera uses on that display frame. Creature and projectile draw positions follow the camera's alpha; alpha 1 or no previous frame gives today's output byte for byte. Presentation only: no simulation, save, digest or scenario fingerprint change.

How: `RenderGraph.execute` takes `previousFrame` and `interpolationAlpha` and blends the frame once through the new `EntityInterpolation.blend` before the passes run; `CameraController.entityInterpolation(for:)` hands `MetalRenderer` the camera's own pair and alpha. Entities match by id plus kind (creatures) or blueprint (projectiles); a spawned entity draws at its current cell, a removed one draws nothing, and a jump of more than 32 cells per axis draws at the current position. Offsets round half away from zero; projectiles blend in Q8 fixed point.

Evidence: 18 EntityInterpolation tests pass (creature and projectile at alpha 0 to 1, spawn, removal, teleport, rounding, camera edge cases, pass-level oracle against the unblended passes, pre-change tripwire hashes); 101 existing render suites pass unmodified; hosted `MetalRendererTests` (15 tests, including `testEntitiesUseTheCameraAlpha`) pass; `scripts/checks.sh --quick` passed with zero new warnings; `--full` is run by merge-goal.sh at delivery. Filmstrips of the creature, projectile, spawn and removal cases (alpha 0, .25, .5, .75, 1) come from `testFilmstripCases` when `NOIRPX_INTERPOLATION_FILMSTRIP=<abs dir>` is set; they are scratch evidence in `.goal/filmstrip/`, not committed.

Unverified: the visual check is recorded UNVERIFIED. A still capture of a live run (one creature, no ghost) cannot show in-between motion, no projectile was driven live, and no 120 Hz display or iPhone measurement was made. Between-tick motion is shown only by the test filmstrips and the host seam test.

Known limitation: the player sprite (drawn in the material layer from the current tick's camera target), terrain, debris, particles, the projectile spawn point and the lights of emberwings and emitters stay at tick N, so creatures and projectiles glide relative to them. Follow-ups: interpolate the player sprite, projectile spawn point, debris and emitter lights, and give sandbox playback an interpolation path.

Showcase: no scenario added. Scenario playback samples at tick boundaries with no camera or alpha, so no time-boxed scenario can show between-tick drawing; the filmstrip PNGs stand in.
