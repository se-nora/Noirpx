---
id: hosted-bounded-loop-waits
title: Hosted test wait loops bounded by time, not by iteration count
status: inprogress
priority: 5
complexity: 3
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`hosted-test-wall-clock-guards` moved every wall-clock deadline in
`AppleHostTests/` onto one shared 600 s limit, `hostTestHangLimit` in
`AppleHostTests/HostTestWaits.swift`. Two kinds of wait loop were left outside
that grep because they carry no deadline. A loop bounded by an iteration count
(the camera-settle loop in `MetalRendererTests.swift` near line 450: 200
iterations of 20 ms) gives up after a fixed few seconds of wall time, however
slow the machine is. A loop with no bound at all (the two synchronous pump loops
`while model.simulationWorker.runStartsApplied() < request` in
`PlayerStatusFlagsProductionTests.swift`, near lines 113 and 173) hangs the
host with no message when the event never fires. Under background-priority
delivery gates both fail or hang as the short waits did.

## Scope

- In `AppleHostTests/`: inspect each loop named above and any other
  `for`/`while` loop that waits for an event on the clock (a sleep or a RunLoop
  pause inside it), found with
  `grep -rnE "for _ in 0\.\.<[0-9_]+|while .*(runStartsApplied|loadingProgress)" AppleHostTests`
  and a read of the hits.
- Convert real waits to deadline loops built from `hostTestHangLimit`, each
  failing with a message that names what never happened. A loop that already
  returns as soon as its condition holds stays that fast.
- Leave tick-driven simulation loops alone (a fixed number of simulation ticks
  is the behaviour under test, not a wait); each loop is listed in `## Result`
  with its disposition, wait or tick-driven.
- Non-goals: waits already on `hostTestHangLimit`, `Tests/` waits,
  `scripts/headless-states/*.script` (`headless-route-wait-hang-limit`).

## Acceptance

- Every loop in `AppleHostTests/` that waits on an event is bounded by a deadline
  derived from `hostTestHangLimit` and has a failure message; the Result lists
  each loop examined with its disposition.
- With `hostTestHangLimit` lowered to a few seconds (local, not committed), a
  converted loop whose event never fires fails with its message in about that
  time instead of hanging or passing silently; the failure text is quoted in
  `## Result`.
- The touched suites (`MetalRendererTests`, `PlayerStatusFlagsProductionTests`)
  pass at default priority, and `NOIRPX_WARNING_GATE=1 scripts/checks.sh
  <worktree> --quick` passes.

## Result

Written at delivery.
