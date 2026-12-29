---
id: cave-room-for-larger-witch
title: Make generated caves roomy enough for a 7 x 16 body
status: inprogress
priority: 8
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [worldgen, streaming]
group: witch-noita-size
runner: claude
---

## Why

PLAN.md pillar 4 (descent and run structure). The witch's box grows from 5 x 9 to 7 x 16 cells in
`larger-witch-body`. Caves are carved for the small box, so the large one would get stuck. This goal lands first and
is playable on its own: the current body simply has more room.

## Scope

- `Sources/SimulationCore/World/CavernGenerator.swift`: `clearanceWidth` 7 and `clearanceHeight` 11 become 9 and 18
  (body plus one cell each side and two above). Check what is built on them: the descents (`shaftWidth` 9 to 12,
  segments 32 to 48 tall that overlap by one clearance height), connectors, ledge headroom, `minimumCavern` and
  `targetOpenness`.
- `Sources/SimulationCore/World/CaveSpawnTemplate.swift`: a spawn room and shaft that fit the 7 x 16 body
  (`shaftWidth` is 7 and `topInset` 23 today).
- `CaveWorldGenerator` and `CaveRun`: tunnels, the direct route and other placements that assume the small box.
- The streamed world: spawn room, corridor (`corridorHalfWidth` 12), sanctuary rooms, the ledges of the descent
  route and pocket clearance. Change only what a 7 x 16 body does not fit through.
- `BossArena` and `BossArenaPlacer`: the entrance and the player's standing room.
- Until the body goal lands, the 7 x 16 size the generator plans for is one named constant pair, not repeated literals.
- Out of scope: `FixtureCharacter`'s size, movement, creatures, a guaranteed route to the exit band
  (`cave-exit-reachability`).

## Acceptance

- A test over all eight biome levels, at least 8 seeds each, at 1024 x 512 and 256 x 128: every open cell the cavern
  layout produces lies in an empty 9 x 18 rectangle, and a 7 x 16 body fits at the spawn and down the starting shaft.
- `testReachabilityMeasurement` (`CaveRunLevelTransitionTests`), run with a 7 x 16 body, finds a route to the exit
  band on at least as many seeds per level as the 5 x 9 body does on `main` before this goal. Both tables go in
  `## Result`.
- A streamed-world test: a 7 x 16 body gets from the spawn room through the first two band boundaries on 8 seeds.
- Open share per biome level before and after is in `## Result`; none moves by more than 0.08.
- Generation stays deterministic, and its time per level is at most 1.2x the current median (same machine, runs
  alternating).
- Stills of all eight levels before and after are in the QA evidence and were looked at: each biome keeps its
  character.
- Changed world digests and scenario fingerprints are recorded as intended, with the reason.
- A showcase scenario shows her descending a generated shaft and a connector with the new room; its MP4 path is part
  of the QA evidence.

## Result
