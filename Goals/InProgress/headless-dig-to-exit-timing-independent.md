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

The shaft is now cleared by the simulation worker on its own tick, so no main-thread stall can reorder it, and the headless `dig-to-exit` waits for the result.

**Design (winner).** One host command `SimulationCommand.clearExitShaft(runGeneration:)` (`AppleHost/InputSlot.swift`), sent once by `GameModel.digToExit` at `targetTick: 0` (the next worker tick, whatever the stall). The worker (`SimulationWorker.exitShaftGeneration`, `enqueueExitShaft(into:)`) queues four `.empty` radius-1 `clip: nil` strokes per tick, before `run.advance`, in a moving 4 x 7 window under the body (rows `body.y-1...body.y-4`; four is the 3-cell terminal fall plus the grounded row). Strokes are not counted against `maxSpellCommandsPerTick`. The job ends when the run generation changes, the outcome is not `.playing`, or the exit boundary latches. Chosen over (a) host-addressed ticks (still a guess about worker lead), (b) pause-and-step (`headless-tick-pinned-capture` is still in Todo), (c) a one-shot clear (material pours back), and a whole-shaft clear every tick (dirties and copies every cell). The headless `dig-to-exit` now blocks on `DigToExitWatch` (verdicts falling, arrived, died, replaced; a replaced run is never success; 60 s timeout) and `sanctuary.script` waits `frames 60` instead of `frames 600`. The `+ 30`, the refill count and the off-by-one comments are gone. Docs: `docs/game-states.md`, `docs/interfaces/host-and-input.md`.

**Acceptance 1 (RED before, GREEN after).** Hosted tests in `AppleHostTests/LevelCompleteTransitionTests.swift`: `testDigToExitReachesTheSanctuaryWhateverTickItDigsOn` (seed 42, dig ticks 0/40/70/80/200 x stalls 0/40/200), `testDigToExitFromEveryHeightAboveTheBand` (seed 1, heights 1,2,3,4,5,8,13,20,40 x stalls 0/40/200), `testExitShaftEndsWithItsRunGeneration`, `testExitShaftClearHasNoPlayerPath`; each cell asserts the sanctuary state, no queued paint or clear command, no pending brush work and a nil job. Stalls are emulated by running the worker N ticks ahead and restoring the stale frame before the dig. `AppleHostTests/HeadlessHostTests.swift`: `testDigToExitWatchVerdicts`, `testDigToExitBlocksUntilTheSanctuary`.
- RED ON MAIN (implementer's run of the same two tests on unmodified HEAD 5b87c83b, `.goal/baseline-test.log`, `.goal/baseline-outcomes.txt`): `Executed 2 tests, with 18 failures in 275.114 s`. Seed 42, every dig tick: stall 0 reaches the sanctuary, stall 40 dies of `fallDamage` at (-495,-50), stall 200 never arrives in 2000 ticks. Seed 1: heights 1-5 reach it at every stall; heights 8, 13, 20, 40 never arrive at stalls 40 and 200. Sample: `seed 1 height 8 stall 40: never reached the sanctuary within 2000 ticks at CellPosition(x: -495, y: -216) (band top -224), grounded true, health 100/100`. The tester could not re-run it (its redcheck worktree vanished) and the baseline test variant was not saved.
- GREEN: `LevelCompleteTransitionTests` 20/20 (248.0 s), `HeadlessHostTests` 20/20, `HeadlessCommandTests` 6/6, `HeadlessStateRouteTests` 2/2 (77.2 s); `NOIRPX_WARNING_GATE=1 scripts/checks.sh <wt> --quick` exit 0.

**Acceptance 2.** `grep -n "+ 30\|/ 3 + 3" AppleHost/GameModel.swift` prints nothing.

**Acceptance 3.** `scripts/noirpx-headless goto sanctuary` ends on the sanctuary panel (Gold 2, five offers, [E] Edit Wand, [Return] Continue) in about 8 s, unloaded and under `python3 -I .goal/burn.py 900` (8 busy children, normal priority); `HeadlessStateRouteTests` passed 2/2 under that load (84.4 s). The `taskpolicy -b` clause is UNVERIFIED: the permission system denied `taskpolicy -b scripts/noirpx-headless goto sanctuary ...` twice and nothing worked around it. Command to close it: `taskpolicy -b scripts/noirpx-headless goto sanctuary --out <dir>` and the hosted `-only-testing:AppleHostTests/HeadlessStateRouteTests` run with `burn.py` alongside.

**Showcase scenario.** Exempt: headless tooling and tests only; no simulation rule, material, spell, creature or gameplay change.

**Unverified.** The `taskpolicy -b` run above; real load average near 19 (emulated by stalls and a normal-priority burner); fall heights other than the nine sampled (the worker clear is height-independent); iOS. The two dig tests add about 196 s to a full gate; trim the height x stall grid to boundary heights if that becomes a budget problem. Minor: the `applyCommand` doc comment near `SimulationWorker.swift:1125` does not list `.clearExitShaft`.
