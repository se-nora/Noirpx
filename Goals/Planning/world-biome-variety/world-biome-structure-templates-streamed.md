---
id: world-biome-structure-templates-streamed
title: Biome structure rooms in streamed worlds
status: planning
priority: 43
complexity: 8
track: noita
depends: [world-biome-structure-templates]
blocked-by: []
areas: [generation, streaming]
runner: claude
group: world-biome-variety
---

## Why

`world-biome-structure-templates` stamps biome rooms only in worlds built by
`CaveWorldGenerator.generateFull`. The streamed world the player runs through
(`Sources/GamePresentation` is built around `StreamedWorldMap`,
`StreamedRunCamera`, `ChunkAtlasPlanner`) places no structures, so the feature
may never be seen in a shipping run. The refinement pass first checks which
generator shipping runs use; if they never reach `CaveWorldGenerator`, this goal
is the one that makes the rooms visible, ahead of
`world-biome-structure-templates-second-motif` and
`world-biome-structure-templates-open-access`.

## Scope

- Decide and record in PLAN.md how a streamed chunk places a structure
  deterministically from the world seed and chunk coordinate alone (no
  dependency on chunk load order), reusing the `CaveStructureTemplate` table
  and the placement rules of the parent where they apply (solid rock only,
  clearance from spawn and goal, hazard-free 1-cell margin, no overlap with
  other structures).
- Rooms that cross a chunk border must come out the same whichever chunk loads
  first and after a save and reload.
- Add a showcase scenario: a streamed scenario that reaches a placed room within
  its time box (the parent had none because sandbox scenarios could not call
  the generator).
- Out of scope: new motifs, open-access rooms, loot or creatures in rooms.

## Acceptance

- A streamed run over seeds 42 and 1-8 places at least one structure of each
  biome's kind when the biome's bands are generated, found by a test that loads
  chunks in two different orders and gets identical cells.
- No placed structure overlaps spawn or goal clearance or another structure,
  and a placed room stays unchanged for 120 ticks.
- Save and reload of a streamed run keeps the rooms identical.
- If streamed generation output moves, digest versions are bumped, fingerprints
  and goldens re-recorded and docs and PLAN.md updated.
- A showcase MP4 shows the player reaching a room.
- `swift test --parallel -c release` passes; tests added.

## Result
