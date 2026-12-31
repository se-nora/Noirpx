---
id: run-unit-tests-signal-no-reader-flake
title: Make the runner self-test say why a hang never started, and never queue for a build slot
status: inprogress
priority: 2
epic: testing
depends: []
areas: [tests-infra]
runner: claude
complexity: 4
---

## Why

A false failure in a script self-test costs a whole delivery. On 2026-12-30 the delivery of
`merge-gate-without-tsan-replay` ran `scripts/checks.sh --scripts` and stopped at
`FAIL signal-no-reader: the hang never started`. That branch changes neither `scripts/test-run-unit-tests.sh` nor
`scripts/run-unit-tests.py`.

What is known:

- The self-test lane started at 17:50:32 and failed after 23607 s of wall time with 265 s of CPU. The machine was
  heavily loaded (15-minute load average 39 just after).
- Every earlier case passed, `signal` included, which waits for the same fixture hang with the same loop: up to 600
  polls of `pgrep` and `sleep 1`.
- The log does not say where the time went: it has no per-case times, and the case's runner output goes to a file in
  the work directory that the exit trap removes.
- By reading: this failure path exits without ending the runner it started in the background.

The second delivery attempt failed the same way on 2026-12-31 (19438 s of wall time, 251 s of CPU).

Likely cause, found on 2026-12-31: the self-test sets `NOIRPX_SLOT_WRAPPER` to nothing so that its small fixture builds
do not queue for a heavy build slot, but the loop's `swift` wrapper ignored that. Each build queued behind full checks,
and the 600 polls ran out while it waited. The logs count 23305 s and 19148 s of queueing in the two attempts.

- With both slots of a private slot directory taken, the old wrapper queued the self-test's first
  `swift test list`. With the wrapper of noirpx-loop-v2 commit `018db74` all cases before `slot`, `signal-no-reader`
  included, passed while both slots stayed taken.
- Not shown: `signal-no-reader` itself failing under the old wrapper. That run was stopped at its first queued build.
- Still queueing: the cases `slot` and `slot-args`. They set the variable to a stand-in wrapper that takes no slot, so
  the `swift` calls below it queue. They passed once a slot was free, after more than half an hour.

## Scope

- `scripts/test-run-unit-tests.sh`: what a case prints and cleans up when it gives up, and the stand-in wrapper of the
  `slot` cases. `scripts/run-unit-tests.py` only if the runner is at fault.
- Non-goals: dropping, skipping or retrying the case; other changes to how the merge gate picks or runs self-tests.

## Acceptance

- With every heavy slot taken, the whole self-test passes and no `swift` call of it queues.
- When a case gives up waiting for the fixture hang, the output shows the wall time it waited and what the runner had
  printed, and no process of the run is left; shown by a run in which the hang is made never to start.
- The case still fails for a runner that does not exit after SIGTERM with its output reader gone.
- `sh scripts/test-run-unit-tests.sh` passes.

## Result

The runner self-test no longer queues for a build slot, and a case that gives up now says why. Only
`scripts/test-run-unit-tests.sh` changed; the runner was not at fault.

- The stand-in wrapper of the `slot` cases keeps the `swift` calls below it from queueing. With both slots of a private
  slot directory taken, the whole self-test passed (499 s, 0 calls queued). `main` queued at the `slot` case.
- A case that gives up prints the runner's output and the time it waited, and ends the runner's processes. A runner that
  exits before the hang starts is reported at once with its exit status. `main` printed only the bare FAIL line and left
  processes running.
- `signal-no-reader` still fails for a runner that does not exit after SIGTERM with its output reader gone.

Short chain: complexity 4, tests tooling only. QA skipped: no app, UI or rendering path, and review plus checks cover
every criterion. No showcase scenario: nothing visible or behavioral in the game changes.

Not verified:

- The slots-taken run used a private slot directory, not the machine's real slots.
- That `signal-no-reader` itself failed because of queueing was never shown; queueing was shown at the first queued call.
- The hang that never starts was shown with copies of the script cut to 20 polls. The limit is still 600 polls, so a
  loaded machine can wait well over 600 s.
- Pid reuse was simulated, not forced. A very short gap remains between the ownership check and the signal, and a
  failing `ps` would leave the script waiting for a live runner.
