---
id: cave-exit-test-allows-rare-block
title: Let the daily exit-route test accept one blocked world
status: todo
priority: 39
complexity: 2
epic: world
depends: [cave-exit-reachability]
blocked-by: []
areas: [worldgen]
runner: claude
---

## Why

The project owner allows a cave exit to be blocked in rare cases; the witch then
has to be creative (PLAN.md, "A cave exit may rarely be blocked"). But
`CaveExitRouteTests.testFivePlayedWorldsHaveAnExitRoute` fails as soon as one of
the five daily worlds has no route. The seeds change every day, so an allowed
world would one day turn `main` red. During `cave-exit-reachability`, 256 of 256
worlds at 1024x512 had a route, so two blocked worlds among five still point to a
broken generator.

## Scope

- `Tests/SimulationCoreTests/CaveExitRouteTests.swift`: the test passes with at
  most one world without a route and fails with two or more, naming the level and
  seed of each. Rename it to say so. It still prints every world's verdict, still
  replays every route it finds, and still fails if it did not check five worlds.
- `Tests/SimulationCoreTests/ExitRouteProbeTests.swift`: the header says that
  routes of authored fixtures are replayed in a live run. Only the ledge, step and
  dig-width fixtures are replayed at all, and the last one not in a live run.
  Correct the header.
- Non-goals: world generation, a fallback carver, gold collection in the probe, a
  256x128 test, more seeds.

## Acceptance

- The decision "how many blocked worlds are too many" is checked with zero, one
  and two blocked worlds, without generating extra worlds.
- The slow-tier test passes on the day's seeds.
- No file under `Sources/` changes.
- `scripts/checks.sh <worktree> --quick` passes.

## Result

Written at delivery: a short merge summary and the unverified dimensions.
