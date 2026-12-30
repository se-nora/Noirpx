---
id: creature-spawner-nests-streamed
title: Put spawner nests into the streamed world
status: todo
priority: 43
complexity: 8
epic: creatures
depends: [creature-spawner-nests-integration, creature-spawner-nests-drawing, streamed-killed-record-save, boss-arena-daily-seeds]
blocked-by: []
areas: [entities, streaming, worldgen, persistence-core]
runner: claude
group: creature-spawner-nests
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

Nests exist in Cave Run only. When the continuous world becomes the default run, they would disappear from play.

## Scope

- Placement, new file `Sources/SimulationCore/World/StreamedNestSpawn.swift`: the world is cut into world-aligned
  tiles of 512 x 512 cells with at most one nest each. A tile tries up to 16 hashed sites in a fixed order (next free
  salt) and takes the first valid one, or none. The result depends on seed and tile only. Why: load order and digging
  cannot change where a nest is.
- A site is valid when, in the generated terrain, the nest's cells are empty and stand on solid ground, the nest is
  wholly inside its tile, and it is clear of the start (`StartExclusion`), the guide corridor and all planned rooms.
  Tiles with a cell above the surface or in its first 64 rows get none.
- Kind, creature list, interval and cap come from `NestBiomeConfig.kinds(forLevel: band + 1)` and
  `NestPlacement.eligibleRosterIndices(for:in:)`, with the band at the site, as in Cave Run.
- A nest's id is its tile's index plus one, so it is the same after every reload.
- `StreamedCreatures` owns the live nests. A nest is live while the chunks of its cells are simulated and resident. It
  steps inside the creature step, after the creatures, with the same spawn and damage code that
  `creature-spawner-nests-spawn-logic` and `creature-spawner-nests-destruction` add. Move code out of `CaveRun` where
  both need it. Do not copy it.
- `maxLiveCreatures` is the global cap a nest gets. Planned creatures are populated first.
- Leaving the area forgets a nest's health and timer, as it does for creatures. The nest returns at full health.
- Creatures born from a nest have no planned identity: they are not in the killed record and do not return after
  eviction. A dead or evicted one leaves its nest's `aliveCreatureIds`. Kill credit, loot and the removal of dead ones
  follow the rules of `creature-spawner-nests-integration`.
- Destroyed nests are remembered per tile, without a cap (the world has 2,048 tiles), and never return.
- The streamed save gets one section with the destroyed tiles, ascending, and `StreamedRunCodec.formatVersion` goes up
  by one. Decoding refuses a tile outside the world, a duplicate and a wrong order with typed errors. Update the maximum
  encoded size where `streamed-killed-record-save` did. Older streamed saves are refused.
- The streamed creature digest covers live nests and destroyed tiles.
- Pacifist runs have no nests. Nests stand still whenever creatures do (`stepCreatures` is false).
- `StreamedRun` publishes the live nests beside `creatures`, so the drawing from `creature-spawner-nests-drawing` shows them.
- `terrainVersion` does not change: a nest is no cell.
- One time-boxed streamed showcase scenario: a nest spawns a creature and is destroyed with `bomb`. Update
  `docs/interfaces/creatures.md`, `docs/interfaces/world-streaming.md` and `docs/interfaces/save-format.md`.
- Non-goals: new nest kinds or balance, nests on the surface, saving a nest's health or timer, Cave Run placement.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more
seeds while developing is fine. The daily seeds change every day, so one nest per band must never be a matter of luck.
A band has 256 tiles, so the test asks for at least 10 and may stop counting there. Put the smallest count in
`## Result`. If it is below that, raise the number of sites a tile tries. A seed that fails shows a defect in the
generator or in what the test assumes: fix that, never pin or swap a seed.

- [ ] Every band has at least 10 nests on every daily seed, of kinds its biome allows, and every nest keeps the site
  rules.
- [ ] The nests of a set of tiles are the same for two orders of loading their chunks, and after the ground near a site
  was dug before the nest became live.
- [ ] A live nest spawns creatures at its interval, stops at its own cap and at `maxLiveCreatures`, and goes on when one
  of its creatures dies or is evicted.
- [ ] A damaged nest returns at full health after the player leaves and comes back. A destroyed nest stays gone, also
  after save and restore.
- [ ] A creature born from a nest does not return after eviction, and its death adds nothing to the killed record.
- [ ] Encoding, decoding and encoding again gives identical bytes. A tile outside the world, a duplicate, a wrong order
  and a truncated section each fail with a typed error. A save of the previous format is refused as from another version.
- [ ] Two runs with the same seed and inputs that destroy one nest have the same digest at every tick, with one worker
  and with several.
- [ ] Pacifist runs have no nests. While paused, and while creatures stand still in a sanctuary, no timer moves.
- [ ] Cave Run nests, goldens and saves are unchanged. The streaming benchmark stays within its budgets.
- [ ] The showcase MP4 is rendered, opened and described.

## Result
