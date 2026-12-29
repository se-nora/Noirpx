---
id: overworld-outer-regions
title: Add two outer surface regions
status: todo
priority: 51
complexity: 6
track: noita
depends: [overworld-surface-regions, overworld-surface-creatures, overworld-surface-landmarks, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming, entities]
runner: claude
group: world-overworld-biomes
---

## Why

With three regions, each side region runs for thousands of columns to the side wall and repeats itself. An outer region
on each side rewards a longer walk.

## Scope

- Two rows in the region table. Each outer region starts 3,072 columns from the start column and runs to the side
  wall. A second bit of the seed decides which is on which side.
  - Frost Heath: broad steps with deep narrow crevasses, ground `denseRock`, patches of `ice` on the steps. The hazard
    is the fall.
  - Tar Mire: low wet ground with many shallow dips, ground `solid`, `pitch` basins that burn when lit.
    Pitch does not flow, so a basin can be walked over until it burns.
- The existing rules for borders, basins, crossable ground, names and creature sites apply, the fixed basin tile of a
  side region included. In Frost Heath the basin tiles hold the ice patches, within the same size limit, because ice acts
  every tick; for the basin tests they count as its hazard.
- Crevasses are at most 48 rows deep and narrow enough to jump or levitate over.
- Rosters from existing species: Frost Heath `turretmoth`, `crawler`. Tar Mire `skitter`, `burstback`, `emberwing`.
- One landmark each, by the rules of `overworld-surface-landmarks`: Frost Heath a row of leaning pillars (`glass`,
  `denseRock`), Tar Mire a sunken pump frame (`metal`).
- `terrainVersion` goes up by one, fingerprints are re-pinned, older streamed saves are refused. Update
  `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`.
- One time-boxed streamed showcase scenario: a tar basin is set on fire with `firebolt`. A headless state per region.
- Non-goals: new materials or species, weather, slippery ground, cold damage, more regions.

## Acceptance

World tests use the five daily seeds (`DailyWorld.seeds`).

- [ ] Every daily seed has all five regions, in the order outer, side, start, side, outer.
- [ ] Each outer region has its ground material, its hazard, one landmark and planned creatures from its own roster.
- [ ] The tests of the three earlier goals for borders, crossing, liquid at rest, creature survival, cell agreement and
  load order run over all five regions and pass.
- [ ] A lit tar basin burns out and the acting-cell budget holds while it burns.
- [ ] Terrain more than 256 columns (one basin tile) nearer to the start than an outer region's border is unchanged.
- [ ] Save and restore keep a half-burnt basin as it was. A save with the previous `terrainVersion` is refused with the
  existing error. Cave Run is unchanged.
- [ ] Stills of both regions and the showcase MP4 are opened and described.

## Result
