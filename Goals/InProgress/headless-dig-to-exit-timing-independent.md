---
id: headless-dig-to-exit-timing-independent
title: The headless sanctuary route reaches the sanctuary whatever the machine load
status: inprogress
priority: 6
complexity: 6
track: tooling
depends: []
blocked-by: []
areas: [tests-infra, app-host]
runner: claude
---

## Why

`HeadlessStateRouteTests.testEveryRouteReachesItsScreen` failed twice in
delivery gates (`light-material-tint`, 2026-12-11, load average near 19;
`renderer-frame-resource-ring`, 2026-12-12): the `sanctuary` route ended on
`died`, not `playing`. The route (`scripts/headless-states/sanctuary.script`)
digs after a wall-clock `wait 1500` and `GameModel.digToExit`
(`AppleHost/GameModel.swift` line 1390) clears a shaft with paint batches
scheduled 30 ticks past the last published bundle, plus refill batches counted
from the fall distance (`(body.y - bandTop) / 3 + 3`) to outrun material
pouring into the shaft. Both the timing margin and the count are guesses about
how fast the worker runs relative to the main thread. Commit 854a0bfe added the
refills and a hosted test for early digs, but one case stays open: when the
main thread stalls for 31 ticks or more between published frames, the queued
batches are due in the past and land on one tick, where
`Simulation.maxSpellCommandsPerTick` truncates them, the shaft is incomplete
and the character lands hard. A gate that fails with machine load costs a whole
checks run. This goal also covers `sanctuary-route-load-flake`.

## Scope

- `AppleHost/GameModel.swift` (`digToExit`), `AppleHost/Headless/` (the
  `dig-to-exit` command), `AppleHostTests/LevelCompleteTransitionTests.swift`,
  `AppleHostTests/HeadlessStateRouteTests.swift`, `docs/game-states.md`.
  Headless-only (`#if os(macOS)`) code; player-facing simulation rules and
  commands do not change.
- First reproduce the failure on demand in a hosted test: dig after a stall of
  the main thread (the worker free-runs more than 31 ticks past the last
  published bundle) and record that the character dies today.
- Then make the route reach the sanctuary by a method that needs no refill count
  or tick margin derived from fall speed or worker lead. Candidate designs,
  decide by principle and state the winner: (a) address the batches to ticks
  derived from the worker's current tick at enqueue time (so a lead cannot make
  them late) and apply the shaft in chunks across ticks until the character is
  through; (b) a headless step that holds the worker while the shaft is queued
  and the first ticks run (the pause-and-step machinery of
  `headless-tick-pinned-capture` if it has landed); (c) a headless-only worker
  command that applies the whole shaft on one tick without the per-tick command
  cap. Also settle drops of 2 to 20 cells (covered by analysis only today).
- Fix the comments in `digToExit` that are off by one tick ("from the first
  tick of the fall") and say "under the band" for rows that start four rows
  inside it.
- Non-goals: simulation rules; the route's wall-clock waits that are not about
  digging (`wait 1500`, `until loaded`).

## Acceptance

1. A hosted test reproduces the death before the change (documented command or
   test name in `## Result`) and passes after it: the character reaches the
   sanctuary alive for every fall height from 1 cell up and across a range of
   dig ticks and main-thread stalls of 0, 40 and 200 ticks, with no paint left
   queued.
2. `digToExit` contains no refill count derived from fall distance and no
   constant margin past the worker's last published tick (`grep -n "+ 30\\|/ 3 + 3"
   AppleHost/GameModel.swift` shows neither in `digToExit`).
3. `scripts/noirpx-headless goto sanctuary` and `HeadlessStateRouteTests`
   pass, and the route test passes under `taskpolicy -b` with a
   CPU-saturating process alongside (command recorded in `## Result`).

## Result

Written at delivery.
