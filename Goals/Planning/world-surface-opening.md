---
id: world-surface-opening
title: Decide on and add an open-air surface region above the streamed world
status: planning
priority: 30
complexity: 6
track: noita
depends: [world-background-rendering]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
refinement-costs: 2.02
refinement-costs-manager: 2.02
---

## Why

The streamed run starts underground: band 0 begins at the world's top row,
so there is no open air for a sky to show through and nowhere to stand above
ground. A layered parallax sky (`world-sky-parallax-stack`) only makes sense
once the world has a surface.

## Decision needed

This changes what the streamed run is, so the project owner decides before
refinement: should the streamed run get an open-air surface region above
band 0, with the run starting on the surface and the guide corridor's mouth
in it? The refinement pass asks this one question and records the answer in
PLAN.md; if the answer is no, the goal is dropped with that reason and
`world-sky-parallax-stack` is re-scoped or dropped with it.

## Scope

If approved:

- `StreamedWorldGenerator` lays a seeded surface row (terrain height per
  column, open air above it) over band 0, a pure function of seed and cell
  like every other cell; the guide corridor opens on it.
- The world's height and the band depths are measured from the surface, or
  the surface takes rows from band 0; the refinement pass picks one and
  states the effect on save files and band depths.
- Needed by `surface-daylight` and `world-sky-parallax-stack`:
  - a pure `surfaceDepth(atX:)` on the generator (shaped like
    `bandBoundaryDepth(_:atX:)`, depth = -1 - y): the column's terrain height
    before the corridor, pockets and galleries are carved and ignoring
    digging, so a shaft does not count as sky; plus one constant horizon
    depth;
  - the world's solid top border (`borderWidth` rows) does not roof the open
    air;
  - enough air above the surface for the clamped camera (about 256 rows, or a
    relaxed top clamp): at least 40% of the spawn view is open air;
  - no unloaded-chunk fill is drawn above the surface.
- Out of scope: daylight, sky and parallax rendering, weather, surface
  creatures.

## Acceptance

- Determinism: two generators with one seed give equal surface rows; a
  different seed gives a different one.
- Digest stability: every streamed digest and fingerprint below the surface
  region either stays the same or moves by a recorded, explained change.
- In the headless streamed run the player can stand above ground on the
  surface row, with open air above.

## Result
