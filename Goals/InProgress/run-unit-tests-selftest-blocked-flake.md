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

Changed only `scripts/test-run-unit-tests.sh`: the `blocked` case runs with
`--filter AlphaTests/testOne|DeltaTests/testBlocks --test-cpu-limit 5
--test-wall-limit 20`. The filter matches no Swift Testing test, so the runner
submits no Swift Testing pass (output: "built and listed 2 XCTest and 0 Swift
Testing tests"); one xctest process runs `testOne` (passes), then `testBlocks`
(sleeps 600 s), and it is the only process under the 20 s limit. The case now
also requires the timeout line to end at `testBlocks`, the output tail to hold
the `testOne ... passed` line, and the output to hold "built and listed 2
XCTest and 0 Swift Testing tests". `scripts/run-unit-tests.py` and the real
suite's limits are unchanged.

**Cause.** With `--jobs 2` and no filter the runner submits the Swift Testing
pass first. `run_swift_testing` passes no `progress` pattern, so its 20 s wall
timer starts at process start and never restarts, and it starts earlier than
`testBlocks`' timer (that one starts when batch 2 gets a worker and restarts at
each `Test Case` line). Any stall of the Swift Testing pass of 20 s or more
fires first and names the pass. Reproduced deterministically with a `swift` shim
first on `PATH` that sleeps 22 s (no CPU) only when argv has `--disable-xctest`
(`.goal/stallshim/swift`), unchanged `blocked` case alone:

```
FAIL blocked: no match for 'TIMEOUT \(wall-clock limit of 20s\): test FixtureTests.DeltaTests/testBlocks'
built and listed 10 XCTest and 1 Swift Testing tests in 128s
--- last output

TIMEOUT (wall-clock limit of 20s): Swift Testing pass, unfinished: unknown
error: 20s wall, 0s CPU without progress; all test processes killed and the run is incomplete. Find the loop or the wait before running it again.
```

The shim's own call log for that run (`.goal/shim-repro-old.txt`), not part of
the self-test output:

```
12:44:24 shim stalled: test --skip-build --disable-xctest -c release --scratch-path .build
```

Same TIMEOUT line, same empty tail, same 0 s CPU as the original failure.
Why the pass stalled 20 s in the original run is unconfirmed (SwiftPM startup
starved or I/O-throttled at background priority, or a machine-wide lock); the
cause proven here is only that an independent, earlier-starting timer exists.
With the fix and the same shim, the case passes and the shim is never invoked
(`.goal/shim-repro-new.txt`: `ok   blocked`, no shim calls). The output of the
fixed case shows `testOne` started and passed, `testBlocks` started, then
`TIMEOUT (wall-clock limit of 20s): test FixtureTests.DeltaTests/testBlocks`.

**Mutants** (copies of the edited self-test and runner in `.goal/mutants`):
- `no-wall` (wall-limit branch removed), full self-test: `FAIL blocked: exit 0, expected 124`; earlier cases ok.
- `keeps-finished` (finished tests stay open), `blocked` alone: `FAIL blocked: no match for '...testBlocks$'`, runner named `AlphaTests/testOne, DeltaTests/testBlocks`.
- `first-of-batch` (names `tests[0]`), `blocked` alone: `FAIL blocked: no match ...`, runner named `AlphaTests/testOne`.
- `wrong-name` (names `DeltaTests/testHangs`), `blocked` alone: `FAIL blocked: no match ...`.
Two of the describe-function mutants (`keeps-finished`, `first-of-batch`) also
break the earlier `hang` case in the full self-test (it fails there first), so
they were rerun with the `blocked` case alone (the same case text, its own
fixture) to show the `blocked` case catches them on its own. `wrong-name` passes
`hang` in the full self-test (naming `testHangs`) and fails `blocked` there too
(`.goal/mutants/wrong-name/out.txt` lines 16-19).

**Timing at default priority, no added load** (full self-test, cold fixture
build in both):

| | real | load average at start (1/5/15 min) |
|---|---|---|
| `main` before the change | 229.23 s | 9.39 / 14.53 / 15.04 |
| after the change | 221.12 s | 26.78 / 17.38 / 14.88 |

Ratio 0.965 (limit 1.10). The host carried other sessions' load in both runs
(not controlled), so this shows no slowdown, not a precise delta.

Invariants: `git diff --stat` touches only `scripts/test-run-unit-tests.sh`
(plus this file); `sh scripts/test-run-unit-tests.sh --process-table-cases
scripts/run-unit-tests.py` prints `all process-table cases passed`;
`run-unit-tests.py` is unchanged.

**Not covered / not verified.**
- The acceptance load runs (`taskpolicy -b` with one `yes > /dev/null` per CPU,
  three times) were not run: this session's permission setting denied
  `taskpolicy`, `sysctl` and `getconf`, and a second attempt in the tester's
  session was denied `yes`, so neither the 8-CPU load nor `hw.ncpu` could be
  produced. The three loaded `taskpolicy -b` runs of the acceptance were
  therefore not run, and the 1-minute load and wall times it asks for do not
  exist. Nothing was retried identically or worked around. This is delivered as
  an unverified dimension per the owner rule (fast tier green, gap stated). The
  deterministic shim reproduction stands in for them, and the unloaded runs
  above started at a 1-minute load of 9.4 and 26.8 on this host.
- The xctest start-to-first-output margin under background priority was not
  measured, for the same reason. The `blocked` case's 20 s limit now has no
  second clock racing it, but a single xctest process that needs more than 20 s
  to print its first `Test Case` line would still fail it.
- The Swift Testing wall limit stays uncovered by the self-test, as before: no
  case combines a blocked XCTest with a Swift Testing pass, and
  `swift-testing-hang` covers the Swift Testing CPU limit only.
- The original flake was seen once; it is not shown gone beyond the
  deterministic reproduction.
- No app source changed, so the app was not built or launched.
- `scripts/checks.sh --full` was not run (the tester and merge gate do).

**Tests.** `scripts/checks.sh <worktree> --quick` exited 0 (total 549s,
`.goal/checks-quick.txt`); `--quick` does not run
`scripts/test-run-unit-tests.sh`. `sh -n` ok. The reduced `blocked` case passed
after the last script edit (`.goal/blocked-final.txt`, one xctest process:
`testOne` passed, `testBlocks` started, TIMEOUT naming `testBlocks`). The full
self-test timing run (221.12 s vs `main` 229.23 s) predates the final
comment/pattern-only edit. `--full` is run by `merge-goal.sh`.

**Red evidence.** No `-redcheck` regression worktree was used. The failure on
the unchanged `blocked` case was shown deterministically with a `swift` PATH
shim (`.goal/shim-repro-old.txt`: `FAIL blocked`, TIMEOUT Swift Testing pass,
0 s CPU), and the new case passes with the shim never invoked
(`.goal/shim-repro-new.txt`); the real-load stall was not reproduced.

**Reviewer:** APPROVE (opus, after CHANGES REQUIRED round for the minors
above). **QA/PO:** pending.
