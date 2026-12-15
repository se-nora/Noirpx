---
id: run-unit-tests-selftest-blocked-flake
title: Make the run-unit-tests self-test's blocked case stop only the blocked test
status: inprogress
priority: 5
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

`scripts/checks.sh --full` runs `scripts/test-run-unit-tests.sh` as a gate step.
Its `blocked` case (lines 144-147) runs the fixture with `--test-cpu-limit 5
--test-wall-limit 20` and expects the 20 s wall limit to name
`FixtureTests.DeltaTests/testBlocks`, the only fixture test that sleeps. In one
`--full` run (checks-full-rerun-release-testability, commit a8310e5d) the wall
limit fired on the Swift Testing pass instead, which had used 0 s CPU:

```
FAIL blocked: no match for 'TIMEOUT \(wall-clock limit of 20s\): test FixtureTests.DeltaTests/testBlocks'
built and listed 10 XCTest and 1 Swift Testing tests in 27s
--- last output

TIMEOUT (wall-clock limit of 20s): Swift Testing pass, unfinished: unknown
error: 20s wall, 0s CPU without progress; all test processes killed and the run is incomplete.
```

The case failed and so did the whole checks run. The self-test alone passed
right after, and so did the next two `--full` runs. The Swift Testing pass has
nothing to block on in this mode, so why it made no progress for 20 s is unknown
(machine load at background priority, SwiftPM startup, or a lock it waits on are
all unconfirmed). A delivery gate that fails for this reason costs a whole
`--full` run, and `merge-goal.sh` reruns the checks whenever `main` moves.

## Scope

- Find why the Swift Testing pass can go 20 s with no progress and no CPU in
  the `blocked` case. Reproduce under load (for example `taskpolicy -b` with 8
  copies of `yes > /dev/null` on 8 CPUs), and record the cause with the
  evidence in `## Result`.
- Fix the case so only the blocked XCTest can hit the wall limit. Change the
  self-test (`scripts/test-run-unit-tests.sh`), or `scripts/run-unit-tests.py`
  if the cause is a runner defect (for example, time a child spends waiting
  counted as hang time). The real suite's limits (`TEST_WALL_LIMIT` 3600 s, the
  CPU limit) do not change.
- Do not raise a limit just to absorb load. If the case needs a longer wall
  limit, give the measured reason.
- Non-goals: `scripts/test-checks-build-gate.sh` (goal
  `checks-build-gate-selftest-bg-saturated`), the other self-test cases unless
  they share the same cause, and `scripts/checks.sh` step order.

Showcase: exempt (tooling and tests only).

## Acceptance

- The cause is stated in `## Result` with the command and output that showed it.
- `taskpolicy -b sh scripts/test-run-unit-tests.sh` passes three times in a row
  while 8 copies of `yes > /dev/null` run on 8 CPUs. Command, 1-minute load
  before each run and wall times are in `## Result`.
- A mutant that removes the runner's wall-limit check still fails the `blocked`
  case (it must still stop `testBlocks` on the wall limit), and so does a mutant
  that names the wrong test in the timeout message.
- At default priority without added load, the self-test's wall time does not
  rise by more than 10 % from the value measured on `main` before the change
  (both numbers in `## Result`).
- One `scripts/checks.sh <worktree> --full` run exits 0.

## Result

Written at delivery.
