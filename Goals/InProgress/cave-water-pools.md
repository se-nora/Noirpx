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

Owner feedback, verbatim. It widened the goal, which first asked for water pools 8 to 16 wide and 2 to 3 deep:

- 2026-12-31: "wondering why it is only limited to water, other fluid pools should also appear, each should have a chance"
- 2027-01-01: "bodies of water should vary in size, and i want also "nnaturally" occuring puddles, where a basin that was
  world generated is filled with water or other fluidws"; "they should also vary in shape"
- 2027-01-01: "water is allowed to be deeper than the witch is high"; "all other liquids are also allowed to be deep!"
- 2027-01-01: "the generator should allow all liquids, we should have a probability table/setting per liquid, and also new
  liquids are allowed to be pooled"; "the probabilty should be a per biome setting"

What follows from it:

- Replace the pass with open pools sunk into level cavern floors, 5 to 28 cells wide and 1 to 24 deep, with sloped and
  uneven outlines, their surface flush with the floor and rock below and beside them.
- Fill hollows the cave already has with liquid, as puddles in the shape of the hollow.
- Every material of the liquid phase may fill either, a new one without a change to the placer. Each biome's settings
  hold one chance per liquid.
- `maxPools` is the budget per band for pools, and again for puddles. Sites are taken in a hashed order over all that
  fit, so a band falls short only if nothing further fits.
- Keep both out of connectors, shafts, vaults, structures, the arena and the spawn template, away from spawn and goal,
  and away from what their liquid reacts with.
- Rejected: a sealed 2x2 pocket in the rock, like acid. The player would never see it.
- Non-goals: the streamed world, water that flows in from a source, changes to how water moves, and new values for
  `maxPools`.

## Acceptance

Tests and development runs cover only the five daily seeds (`DailyWorld.seeds`), because generating worlds is slow. A
seed that fails shows a defect in the generator or in what the test assumes: fix that, never pin or swap a seed.

- [ ] Five worlds at 1024x512, one level per daily seed: every band has as many pools, and as many puddles, as its limit,
  or the test shows that no further site fits. Together they hold open pools of at least two liquids. The test fails on
  the code before this goal.
- [ ] Every basin in those worlds has the shape and keeps the distances that
  `docs/interfaces/cave-world-and-cave-run.md` states.
- [ ] In small hand-built caverns, the pass places a pool on a level floor and none on a floor that is too short or not
  level, fills a hollow, and can place every liquid the materials have.
- [ ] After 300 ticks without input, the basins of those caverns and of the five worlds still hold their liquid. In the
  worlds steam is removed as it forms, and ice, powder or ore may push liquid out of a puddle.
- [ ] The existing cave tests on routes, spawn, structures, hazards and the boss arena pass without being weakened.
- [ ] The same seed and level give identical cells twice.
- [ ] Stored digests, save fixtures and scenario fingerprints are recorded again only where this change moves them, and
  `## Result` lists them. Check whether a Cave Run saved before this change still loads with its own terrain, and state
  the answer in `## Result`.
- [ ] A showcase shows the witch wading through a generated basin. The rendered MP4 is opened and described.
- [ ] `NOIRPX_WARNING_GATE=1 scripts/checks.sh <worktree> --quick` passes.

## Result

Caves now hold open pools and natural puddles of all seven liquids: water, oil, blood, slime, acid, lava and magic
liquid. `CaveBasinPlacer` replaces the pass that never placed anything and runs last over the finished grid. Each biome
in `CaveBiomeRoster` has a table with one chance per liquid; a liquid the table does not list gets 5.

Measured over the five daily worlds of 2027-01-02 (starting seed 15663976888622373139, levels 1-5, 1024x512):

| | water | oil | blood | slime | acid | lava | magic liquid | total | places the budgets allow |
|---|---|---|---|---|---|---|---|---|---|
| pools | 9 | 2 | 4 | 7 | 1 | 2 | 3 | 28 | 55 |
| puddles | 17 | 15 | 1 | 15 | 0 | 0 | 0 | 48 | 55 |

- `CaveBasinWorldTests` searches every band that is short, 10 for pools and 3 for puddles, and finds no further floor or
  hollow that fits. This is shown for these five worlds, not for every seed.
- Pools are 5 to 20 wide (median 7) and 1 to 23 deep (median 7.5); six are deeper than the witch is tall. Puddles are 5 to
  23 wide (median 10) and 1 to 12 deep, and 30 of the 48 are one row deep. A puddle may be as wide as its hollow.
- A pool keeps 16 open rows above it, the witch's height: one under a lower ceiling would take the place of one she can
  get to. Both kinds are at most 24 deep.
- What melts at the biome's temperature is no bank and holds none up, so only the Frozen Vault has puddles against ice.
  In an earlier version without that rule one puddle of these five worlds ran dry within 300 ticks, when its rim of ice
  melted.
- Puddles of lava, acid and magic liquid are rare, because these three may lie in plain rock only.

Behavior that changed besides the basins:

- Lava and acid basins follow the biome table. The densities and `maxPlacements` of a band apply to its veins and pockets
  only. Lava and acid keep 32 cells from spawn and goal; magic liquid does not hurt and keeps the ordinary distance.
- Magic liquid uses itself up only on turns that transform a neighbor, and rests against what it cannot transform. Before,
  it would have used itself up in its glass lining. This holds wherever magic liquid is, not only in caves.

Saves: a Cave Run saved before this change does not load. Its rules version is 40, this is 41, and the loader refuses any
other version, as with every earlier change of the rules.

Recorded again: three cave entries of `GoldenDigests.swift`, `CaveStructureTemplateTests` (seed 42, levels 2 and 6),
`SimBenchmarkAllocationRunTests` (cave_run_1024x512), `SanctuarySaveFixtureTests`,
`CreatureRelationsSaveTests`, the version numbers in `PickupSaveTests`, `SaveCodecTests` and
`SaveRulesVersionGuardTests`, and the fingerprint of `generated-shaft-descent`. New: the fingerprint of
`generated-water-basin-wade`. `BrushActionRunTests` runs its Cave Run case without creatures, as its streamed twin does.

Existing tests adapted, apart from stored values:

- `GeneratedRangedCreatureTests` waited for a hit at tick 27 on the pinned seed 253, whose cave changed. It now goes
  through the daily seeds, puts the player in sight of one generated creature, keeps only that one, and checks that the
  first damage is exactly its shots.
- `CaveWorldGenTests` leaves the glass lining of acid and magic liquid basins out where it expects plain rock.
- `CaveStructureTemplateTests` compares one cave with and without structures without basins, since basins move with them.

Showcase `generated-water-basin-wade` (level 7): the witch walks off a ledge into a natural puddle 28 wide and 18 deep,
sinks to the bottom with water over her hat, climbs out, jumps the bank and lands in a slime puddle. The MP4 was opened.

Limits and unverified:

- Steam from elsewhere in the cave can condense over a basin and rain into it. An earlier run with 233 pools in 80 worlds
  had 7 disturbed within 300 ticks, and none with steam removed; no rock or lining was lost. The world test removes steam.
- In a run of 290 puddles and deep pools, loose ice pushed liquid out of two one-row puddles. That is allowed.
- Earlier versions of the pass took about 150 to 230 ms per cave, about a fifth of the time to make one. The final version
  was not timed, because the machine was under full load.
- Not tried on an iPhone.
