---
id: cave-water-pools
title: Make water pools appear in the caves
status: inprogress
priority: 1
complexity: 6
epic: world
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why

Each Cave Run biome band has a water pool budget (`CaveBiomeBand.maxPools`, 2 to 6 per band in the default configs),
but no cave has ever had a pool. The pass under "Bounded water pools" in
`Sources/SimulationCore/World/CaveWorldGenerator.swift` (`generateFull`) first requires `grid[gy + 1][gx] == .solid`
and later `grid[gy + 1][gx] == .empty` for the same cell, so it never places anything. It has done so since the
generator's first commit. Nora decided on 2026-12-29 that this is to be fixed, knowing that caves will look different.

Removing one of the two checks is not enough. Rows grow upwards, and the pass wraps a 2x2 block of water in rock on all
sides, so it would hang small closed boxes in the middle of open caverns.

## Scope

- Replace the pass with open basins sunk into cavern floors. A basin is 8 to 16 columns wide and 2 to 3 rows deep. It
  replaces the top rock rows of a floor that is level across its whole width, and its surface is flush with that floor.
  There is rock at least 2 cells thick below it and beside it, and open cavern above it. Why: the water is visible and
  usable (wading, splashes, putting out fire), it starts at rest, and it does not narrow any passage.
- Rejected: a sealed 2x2 pocket in the rock, like acid. It would satisfy the old comment, but the player would never see
  it.
- `maxPools` stays the budget per band, through `bandPoolLimit` and `PlacementBudget`. Pick sites by hashed order over
  all sites that fit, not by a hash that may reject every one, so that a band has fewer pools than its limit only if no
  further site fits. Keep basins of one band at least 32 columns apart.
- Keep basins out of connector, shaft and vault cells and out of the spawn template's footprint, and at least
  `safetyRadius` from spawn and goal.
- Later passes must leave basins whole: rock carving (`carveDirectRoute`, `repairConnectivity`), the sealing passes,
  structures, the boss arena and the removal of unsupported rock. Where a later pass has to cut through a basin, turn the
  whole basin back into rock first. Lava, acid and fire keep the distance to water that `hasWater` already asks for.
- Correct the pool lines in `docs/interfaces/cave-world-and-cave-run.md`, or add them if there are none.
- Non-goals: the streamed world, lakes, water that flows in from a source, changes to how water moves, and new values
  for `maxPools`.

## Acceptance

Committed tests cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow; trying more seeds
while developing is fine. A seed that fails shows a defect in the generator or in what the test assumes: fix that, never
pin or swap a seed.

- [ ] Five worlds at 1024x512, one level per daily seed: every band has as many basins as its limit, or the test shows
  that no further site fits. The test fails if the five worlds together have no basin. It fails on the code before this
  goal.
- [ ] Every basin in those worlds has the shape above and keeps the distances above.
- [ ] In a small hand-built cavern, the pass places a basin on a level floor and none on a floor that is too short or
  not level.
- [ ] After 300 ticks without input, the water of a basin in that cavern is still in it.
- [ ] The existing cave tests on routes, spawn, structures, hazards and the boss arena pass without being weakened.
- [ ] The same seed and level give identical cells twice.
- [ ] Stored digests, save fixtures and scenario fingerprints are recorded again only where this change moves them, and
  `## Result` lists them. Check whether a Cave Run saved before this change still loads with its own terrain, and state
  the answer in `## Result`.
- [ ] A showcase shows the witch wading through a generated basin. The rendered MP4 is opened and described.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
