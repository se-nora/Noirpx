---
id: cave-exit-reachability
title: Guarantee a body-sized route from spawn to the cave exit band
status: inprogress
priority: 40
complexity: 6
epic: world
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [worldgen]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why

PLAN.md pillar 4 (descent and run structure). A Cave Run level ends when the
body's bottom row reaches the exit band (`extents.minY + height / 16`,
`CaveRun.completionBandFraction`). A player on a
level without a route there cannot finish it without erasing or blasting rock.

Since `cave-room-for-larger-witch` (0.487.0) `CaveWorldGenerator` opens a 7x16
body route out of the spawn shaft (`openShaftExit`) and checks it a second time
on the finished cave. An open body route to the band was then found in 8 of 8
seeds per level at 1024x512 and 60 of 60 at 256x128. The generator can still
report `.noRoute`, and an earlier probe of 3,600 worlds found four without one:
256x128 level 2 seed 73, level 4 seed 76 and level 5 seed 40, and 512x256 level 7
seed 98. A 5x9 body gets out only in the level 4 and level 5 worlds.

The numbers are an upper bound: the probe (`testReachabilityMeasurement` in
`Tests/SimulationCoreTests/CaveRunLevelTransitionTests.swift`, slow tier) is a
body-sized 4-neighbour flood fill with no jump or fall rules, and it accepts a
world for which the generator reports `.noRoute`.

## Scope

- `Tests/SimulationCoreTests/CaveRunLevelTransitionTests.swift`: replace the
  flood-fill probe with a probe that uses the real movement rules (jump height,
  fall, liquids as `FixtureCharacter` treats them) and the seed `CaveRun`
  derives for each level. The committed test builds five worlds per size, not
  seeds times levels: each daily seed (`DailyWorld.seeds`) gets one level, chosen
  from the day's seed so that all eight levels come up over the days. Sizes:
  256x128 in the default tier, 1024x512 in the slow tier.
- `Sources/SimulationCore/World/CaveWorldGenerator.swift`: close the
  remaining `.noRoute` cases, starting from the four worlds above, and any route
  the real-rules probe finds missing, by extending `openShaftExit` rather than
  adding a second carver. Biome character and per-seed, per-level determinism
  stay.
- `PLAN.md`: record which seeds' world-generation digests changed. Digests
  change only for seeds where a route had to be added.
- Non-goals: a visible exit structure or portal, completion-rule changes, host
  and HUD work, the streamed world.

## Acceptance

The acceptance holds whether the real-rules probe finds many gaps, few, or none.

- A test reports, for each of its five worlds, the level, the seed and whether a
  route under the real movement rules exists; every one has a route after the
  change. It fails if it checked no world.
- Generation is deterministic: the same seed and level give byte-identical cells
  twice.
- If no seed tried during development lacked a route, the Result says so with
  the levels and seeds tried, and the
  worldgen source is unchanged; otherwise PLAN.md lists the changed digests and
  the Result names each seed that gained a route.
- The route holds by construction for every seed, since the seeds change every day.
  A seed that fails later shows a defect to fix, never a seed to pin.
- `scripts/checks.sh <worktree> --quick` passes.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
