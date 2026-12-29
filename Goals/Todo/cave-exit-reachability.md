---
id: cave-exit-reachability
title: Guarantee a body-sized route from spawn to the cave exit band
status: todo
priority: 40
complexity: 6
track: noita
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
`CaveRun.completionBandFraction`). The measurement in
`Tests/SimulationCoreTests/CaveRunLevelTransitionTests.swift`
(`testReachabilityMeasurement`, slow tier; 8 seeds per biome level at 1024x512,
an open 5x9 body route from spawn to the band) finds no route on 1 to 2 of 8
seeds per level, and seed 6 has none on 7 of the 8 levels. A player on such a
level cannot finish it without erasing or blasting rock.

The numbers are an upper bound with two known flaws. The probe is a body-sized
4-neighbour flood fill with no jump or fall rules. It also runs on the raw base
seed, while `CaveRun` generates level 1 from the raw seed and level N from a
mixed seed (`CaveRun.swift` around line 296), so the level-1 result applies
directly and levels 2-8 need a re-measure on the mixed seeds. Nothing in
`CaveWorldGenerator` guarantees a route to the exit band: `carveDirectRoute`
connects spawn to the goal cell (the lexicographically greatest empty cell),
which is not the band.

## Scope

- `Tests/SimulationCoreTests/CaveRunLevelTransitionTests.swift`: replace the
  flood-fill probe with a probe that uses the real movement rules (jump height,
  fall, liquids as `FixtureCharacter` treats them) and the seed `CaveRun`
  derives for each level. The committed test builds five worlds per size, not
  seeds times levels: each daily seed (`DailyWorld.seeds`) gets one level, chosen
  from the day's seed so that all eight levels come up over the days. Sizes:
  256x128 in the default tier, 1024x512 in the slow tier.
- `Sources/SimulationCore/World/CaveWorldGenerator.swift`: if the probe finds a
  missing route, carve (or choose) a body-sized route from the spawn to the exit
  band for every seed, reusing `carveDirectRoute`/`emptyPathExists` rather than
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
