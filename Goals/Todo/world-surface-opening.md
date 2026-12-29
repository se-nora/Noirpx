---
id: world-surface-opening
title: Add an open-air surface above the streamed world
status: todo
priority: 30
complexity: 7
track: noita
depends: [world-background-rendering]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
refinement-costs: 3.75
refinement-costs-manager: 3.75
---

## Why

The streamed run starts underground: band 0 begins at the world's top row, so
there is nowhere to stand above ground and no open air for a sky. The owner
decided that the Streamed Run has an overworld, as in Noita, which in the end
state offers several playing fields and biomes (PLAN.md, "The overworld").
This goal is its first slice: one open-air surface with the run starting on
it. `surface-daylight` and `world-sky-parallax-stack` build on it.

## Scope

- `StreamedWorldGenerator` gets a surface: a seeded terrain height per column
  with open air above and rock below, a pure function of seed and cell like
  every other cell (`material(at:)` and `materials(in:)` agree).
- The surface takes rows from the top of band 0. World size, `depth = -1 - y`
  and every band boundary stay where they are.
- A pure `surfaceDepth(atX:)` (shaped like `bandBoundaryDepth(_:atX:)`): the
  depth of the column's terrain before the corridor, caverns, pockets and
  galleries are carved, ignoring digging, so a shaft does not count as sky.
  Plus one constant horizon depth, about 256 (the clamped camera's shallowest
  focus is depth 253), around which the terrain varies.
- No rock or unloaded-chunk fill is visible above the surface, including the
  top `borderWidth` rows. The side walls stay, and the character cannot leave
  the world.
- The guide corridor opens on the surface. The run starts standing on the
  surface beside that mouth; the underground spawn room and its pad are
  removed, with its part of `StartExclusion` moved to the new start, so
  creatures keep their safe distance from it.
- `.corridor(depth:)` still accepts depths from 80; a start shallower than the
  surface is in open air and falls. Tests, headless states and scenarios that
  use such a start are updated.
- `streamed-descent-survivable-route` plans from the spawn pad and names a
  `terrainVersion` step: whichever of the two lands second adapts to the new
  start and bumps the then current version by one.
- No pockets close enough to the surface to act on the start (keep
  `pocketClearance` rock below it), and no planned creature above the surface.
- Depth stays measured from the world's top (PLAN.md), in the HUD and in save
  slots, so the surface reads about the horizon depth.
- `terrainVersion` is bumped and the generator fingerprints re-pinned. Streamed
  run saves from before the change are rejected. The question the owner
  answered yes to named this cost. Cave Run is unchanged.
- A showcase scenario and the headless streamed states are updated per
  `AGENTS.md`.
- Out of scope: overworld biomes and structures (`world-overworld-biomes`),
  daylight, sky and parallax rendering, weather, surface creatures.

## Acceptance

- Two generators with one seed give equal `surfaceDepth(atX:)` for every
  column; two different seeds differ.
- For several seeds, every cell shallower than `surfaceDepth(atX:)` is empty in
  every column inside the side walls, and the terrain is not flat.
- A test pins that cells below the surface region (deeper than a named depth)
  are unchanged from the previous terrain version.
- A streamed run starts with the character grounded on the surface, outside
  the corridor, and can walk to the corridor mouth and drop in.
- The headless streamed-run start picture shows the character on the ground
  with at least 40% of the view open air.
- `material(at:)` equals `materials(in:)` across the surface and chunk edges.
- No pocket lies within `pocketClearance` below the surface, no planned
  creature lies above it, and none within the safe distance of the start.
- The character cannot leave the world through its open top, and no
  unloaded-chunk fill shows above the surface.
- The HUD and the save slot show the same depth for a character on the surface.
- A streamed save written with the previous `terrainVersion` is rejected with
  the existing error, not loaded.
