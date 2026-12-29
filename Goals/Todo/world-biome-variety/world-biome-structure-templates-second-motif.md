---
id: world-biome-structure-templates-second-motif
title: Add a second walkable room layout per biome
status: todo
priority: 46
complexity: 5
track: noita
depends: [world-biome-structure-templates-open-access, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-biome-variety
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

With one room layout per biome, the second room found in a biome is a copy of the first. A second layout makes finding
another room worthwhile.

## Scope

- Each biome gets a second layout in the room table of `StreamedBiomeRoom.swift`, with the same outer size, opening,
  materials and path rules as the first. The eight additions:
  - Mossy Surface: a row of crystal-capped columns.
  - Collapsed Mine: a cart track under a fallen beam.
  - Coal Works: a machine hall with a raised walkway.
  - Flooded Galleries: a dry siphon with stepped basins.
  - Frozen Vault: a broken arch.
  - Fungal Hollow: a shelf fungus stair.
  - Ember Shafts: a bridge over an empty casting pit.
  - Crystal Lab: a gantry between two pillars.
- One further hashed bit of the room's tile picks the layout. It uses the next free salt, so positions and mirroring do
  not move.
- The second variety goes into the walkable rooms, not into more sealed `CaveStructureKind` patterns. Why: a sealed
  pattern of a few cells is hard to tell from another one, a room is not. There is no list of preferred kinds per band:
  a band is one biome, so the biome's two layouts are the list.
- Pits inside a layout are at most 8 cells deep, so nobody gets stuck or hurt.
- `terrainVersion` goes up by one, fingerprints are re-pinned, older streamed saves are refused. The layout table in
  `docs/interfaces/world-streaming.md` lists all sixteen, `docs/interfaces/save-format.md` the version.
- Extend the room showcase scenario, or add one, so that both layouts of one biome can be seen.
- Non-goals: new room sizes, more rooms, loot, special creatures, Cave Run.

## Acceptance

World tests use the five daily seeds (`DailyWorld.seeds`).

- [ ] The table holds two different layouts for each of the eight biomes, and all sixteen pass the layout and
  character walk tests of `world-biome-structure-templates-open-access`.
- [ ] A test on the layout function alone, without generating a world, finds a tile with each of the two layouts for
  every biome. On the five daily seeds every placed room is one of its biome's two layouts.
- [ ] Room positions, sizes and mirroring are the same as before this goal. Only cells inside rooms change.
- [ ] `material(at:)` equals `materials(in:)` over rectangles that cut through rooms, and two chunk load orders give
  identical cells.
- [ ] The acting-cell budget test stays within its limits. Save and restore keep a dug room as it was.
- [ ] A streamed save with the previous `terrainVersion` is refused with the existing error. Cave Run is unchanged.
- [ ] Stills of the eight new rooms are opened and described, and the showcase MP4 is rendered and opened.

## Result
