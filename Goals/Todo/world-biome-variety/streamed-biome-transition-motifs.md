---
id: streamed-biome-transition-motifs
title: Mark streamed biome transitions with two-biome structures
status: todo
priority: 47
complexity: 5
track: noita
depends: [world-biome-structure-templates-streamed, world-biome-transitions, boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
group: world-biome-variety
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Between two biomes the streamed world mixes pockets and creatures over a zone of 128 rows, but no shape belongs to the
transition. A structure made of both biomes' materials shows the player that a new biome begins.

## Scope

- Inside a blend zone, a structure tile (`StreamedStructure.swift`) places a transition structure instead of a biome
  structure. A tile counts as inside when `bandBlend(atX:depth:)` is mixed (`isMixed`) at its candidate's centre.
  Position, acceptance rules and tile size stay the same.
- One shape for all seven boundaries: a pillar 5 columns wide and 9 rows tall in the usual one-cell solid ring. The
  upper part is made of the upper biome's material, the lower part of the lower biome's, and the two interlock like
  teeth over the middle three rows. Why one shape: the player learns one sign, and a new biome needs one table row.
- One table gives each biome its pillar material, using only materials that do not act: Mossy Surface `sandstone`,
  Collapsed Mine `metal`, Coal Works `denseRock`, Flooded Galleries `glass`, Frozen Vault `crystal`, Fungal Hollow
  `sandstone`, Ember Shafts `volcanicRock`, Crystal Lab `crystal`. No two neighbouring biomes share a material.
- The boundary's two biomes come from the blend zone, not from the band that owns the centre cell.
- Reword the outdated end of the comment on `testZonePocketsOfDifferentOwnersAreNeverAdjacent` in
  `Tests/SimulationCoreTests/StreamedWorldBlendTests.swift` ("that the band seam held as rock"): there is no band seam
  any more.
- `terrainVersion` goes up by one, fingerprints are re-pinned, older streamed saves are refused. Update
  `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`. In PLAN.md, replace the pointer to the dropped
  `cave-run-biome-blend-structures`: a Cave Run level holds one biome, so nothing blends there.
- One time-boxed streamed showcase scenario that uncovers a pillar inside a blend zone.
- Non-goals: ambient light (`streamed-biome-ambient-light`), hazards, walkable transition rooms, Cave Run.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more
seeds while developing is fine. The daily seeds change every day, so one pillar per boundary must never be a matter of
luck. A blend zone is 128 tiles wide, so the test asks for at least 10 and may stop counting there. Put the smallest
count in `## Result`. If it is below that, raise the number of tries per tile inside blend zones. A seed that fails
shows a defect in the generator or in what the test assumes: fix that, never pin or swap a seed.

- [ ] Every daily seed has at least 10 pillars at each of the seven boundaries. Every pillar's centre lies in a blend
  zone, and no biome structure's centre does.
- [ ] Each pillar has the upper biome's material on top and the lower biome's below, for all seven boundaries.
- [ ] Outside blend zones, generated cells are unchanged.
- [ ] `material(at:)` equals `materials(in:)` over rectangles that cut through pillars, and two chunk load orders give
  identical cells.
- [ ] A pillar that nothing touches is unchanged after 120 ticks. Save and restore keep a partly dug one as it was.
- [ ] The acting-cell budget test stays within its limits.
- [ ] A streamed save with the previous `terrainVersion` is refused with the existing error. Cave Run is unchanged.
- [ ] The showcase MP4 is rendered, opened and described.

## Result
