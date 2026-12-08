---
id: slow-tier-failures
title: The slow-tier tests that fail on main pass again
status: inprogress
priority: 1
complexity: 7
track: infra
depends: []
blocked-by: []
areas: [worldgen, sim-engine, test]
runner: claude
---

## Why

`main` is not stable: with `NOIRPX_SLOW_TESTS=1` four tests fail at d810eeb3.
Merge checks never ran the slow tier, so the breakage landed unnoticed. The
`merge-checks-run-all` goal cannot merge until they pass.

## Scope

Failures measured 2026-12-07 (`scripts/run-unit-tests.py -c release`):

- `CaveWorldGenTests/testSpawnContractMatrix`: spawn body cells are solid
  (for example x -111..-108, y 48).
- `CaveSpawnReplayTests/testLiveReplayAllSeedsAndSizes`: body overlap at tick 1
  (256x128 seeds 24, 29, 60; 128x64 seeds 9, 55), no descent (256x128 seed 41,
  128x64 seed 25), harmful body at tick 107 (256x128 seed 64).
- `CaveSpawnReplayTests/testLiveReplayRep_64_256x128`: the same seed 64 harm.
- `IncrementalSnapshotTests/testDirtyChunkPrecisionSlowTier`: `cave_run`
  seed 123 leaves `.playing` at tick 171.

Find each root cause and fix it. Do not swap seeds, loosen assertions, skip
tests or move them to a tier that does not run. If a test's contract is truly
obsolete, name the commit that changed the intended behaviour.

## Acceptance

- `NOIRPX_SLOW_TESTS=1 python3 scripts/run-unit-tests.py -c release` exits 0.
- `scripts/checks.sh <worktree> --full` passes and the macOS app launches.
- `## Result` names each root cause.

## Result

Written at delivery.
