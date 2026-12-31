---
id: run-unit-tests-signal-no-reader-flake
title: Find and fix why the runner self-test's signal-no-reader case failed a delivery
status: todo
priority: 8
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

The cause is not known. A starved machine is the first guess and is unconfirmed.

## Scope

- `scripts/test-run-unit-tests.sh`, and `scripts/run-unit-tests.py` if the runner is at fault.
- Non-goals: dropping, skipping or retrying the case; other changes to how the merge gate picks or runs self-tests.

## Acceptance

- `## Result` names why the hang had not started when the case gave up, with the command and output that show it. If it
  cannot be reproduced, it says so and lists what was tried.
- When a case gives up waiting for the fixture hang, the output shows the wall time it waited and what the runner had
  printed, and no process of the run is left; shown by a run in which the hang is made never to start.
- If a cause was reproduced, the same reproduction passes after the change.
- The case still fails for a runner that does not exit after SIGTERM with its output reader gone.
- `sh scripts/test-run-unit-tests.sh` passes.
