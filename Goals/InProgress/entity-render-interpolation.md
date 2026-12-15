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
