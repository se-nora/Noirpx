---
id: overworld-surface-landmarks
title: Build one landmark into each surface region
status: todo
priority: 50
complexity: 6
track: noita
depends: [overworld-surface-regions, world-biome-structure-templates-open-access, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-overworld-biomes
---

## Why

A region needs a place to walk to. A landmark that stands out against the sky gives the player a target and a way to
find the way back.

## Scope

- One landmark per region and world, planned once per generator, as the sanctuary rooms are, and read by both
  `material(at:)` and `materials(in:)`. The column is hashed from the seed with the next free salt: in Moss Downs 256 to
  640 columns from the start on the side of the higher column numbers, in the others 256 to 1,024 columns inside the
  region border. The fixed basin tiles of `overworld-surface-regions` lie outside these ranges.
- Each is one authored layout in text rows, at most 96 columns wide and 64 rows above the ground, made of existing
  materials that do not act:
  - Moss Downs: a ring of standing stones (`denseRock`).
  - Cinder Barrens: a collapsed kiln tower (`volcanicRock`, `metal`).
  - Brine Flats: the hull of a stranded ship (`metal`, `sandstone`).
- The landmark stands on a level footing cut into or filled up to the surface. `surfaceDepth(atX:)` includes the
  footing, not the building, so daylight and sky keep working.
- Every landmark has an inside or a gap that the player's body fits through, and can be crossed or climbed over.
- Basins stay `pocketClearance` away: a hashed basin that would come closer is left out. The building is diggable.
- `terrainVersion` goes up by one, fingerprints are re-pinned, older streamed saves are refused. Update
  `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`.
- One time-boxed streamed showcase scenario that walks into one landmark.
- Non-goals: loot, shops, characters or special creatures at landmarks, map markers, more than one per region.

## Acceptance

World tests use the five daily seeds (`DailyWorld.seeds`).

- [ ] Each region has exactly one landmark on every daily seed, wholly inside its region, clear of the corridor mouth,
  the start and all basins.
- [ ] No gap lies between the ground and a landmark's base.
- [ ] A simulated character walks up to each landmark, enters it and gets past it to the other side.
- [ ] `material(at:)` equals `materials(in:)` over rectangles that cut through landmarks, and two chunk load orders give
  identical cells.
- [ ] An untouched landmark is unchanged after 120 ticks. Save and restore keep a dug one as it was.
- [ ] Cells outside a landmark, its footing and its clearance are unchanged, apart from basins left out for it.
- [ ] A streamed save with the previous `terrainVersion` is refused with the existing error. Cave Run is unchanged.
- [ ] Stills of the three landmarks and the showcase MP4 are opened and described.

## Result
