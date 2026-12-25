---
id: creature-windup-raster-parity
title: Draw a winding-up creature the same way in every raster path
status: todo
priority: 40
complexity: 3
track: noita
depends: [creature-roster-breadth]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The raster paths shade a creature that is winding up differently:

- `FixturePixels.rasterize` lightens a creature only in `.attack`, so a winding-up one keeps its
  base colour.
- `RenderFrameBuilder` maps `.windingUp` and `.attack` to the same `.attack` animation state, which
  `FixturePixels.rasterizeFromRenderFrame` lightens over the whole body.
- The render graph's `CreaturePass` draws the attack sprite frame instead: the base colour, with
  only the leading column lighter on some frames.

Until `creature-roster-breadth` no creature of the parity fixtures wound up. Now one does, so
`ParityTest.swift` and `RenderGraphTests.swift` leave winding-up creatures out of the comparison,
and a difference in how they are drawn goes unnoticed.

## Scope

- Give a living creature one drawn state, derived in one place, that both `FixturePixels`
  rasterizers use, and make the graph's creature pass and the monolithic raster agree on it.
- Remove the `.windingUp` filters from `ParityTest.swift` (`parityCreatures`) and
  `RenderGraphTests.swift` (`makeTestFrame`).
- Rendering only: no simulation, digest or species change. No new wind-up cue; that is
  `creature-windup-cue`. Coordinate with it and with `creature-oneshot-animation-phase`, which
  changes the frame an attack starts on.

## Acceptance

- `FixturePixels.rasterize` and `rasterizeFromRenderFrame` give equal pixels for a frame holding a
  winding-up creature, and the render graph equals the monolithic raster for the same frame.
- `ParityTest` and `RenderGraphTests` pass every creature of the run again, with no state filter.
- Both tests assert that a creature inside the view is winding up in at least one compared frame,
  so they cannot pass without covering the case.
- `scripts/checks.sh <worktree> --full` passes.

## Result
