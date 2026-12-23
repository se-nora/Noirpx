---
id: scenario-capture-watchdog-outside-sigkill
title: Find what SIGKILLs the ffmpeg stub in the scenario capture watchdog test
status: planning
priority: 6
complexity: 6
track: infra
depends: []
areas: [tests-infra]
runner: claude
---

## Why

`ScenarioCaptureTests/testWatchdogFailsARenderWhoseFFmpegNeitherReadsNorExits`
failed a delivery run with "Expected failure ... none recorded" after 2.887 s,
less than its 5 s stall limit. SIGKILL sent to its ffmpeg stub by hand gives the
same log, so something outside the test most likely killed the stub. The sender
is unknown. A music-stinger pass saw the same test fail once in a loaded run;
whether the cause was the same is unknown.

## What is ruled out or unlikely

- Parallel load alone: 320 of 320 runs passed, 40 at a time.
- `reap_test_processes` in the autoloop kills test runner processes only.
- The same delivery's own self-tests had finished about seven minutes earlier.
- Self-tests that SIGKILL a recorded PID which has since been reused: unlikely,
  not excluded (`scripts/test-showcase-videos.sh`,
  `scripts/test-checks-build-gate.sh`).

## Scope

- When the test next reports "the stub ended before the watchdog could kill it",
  collect what else ran at that second: other worktrees' delivery logs and the
  macOS system log. The pass that diagnosed it could not read either.
- Look for every script and test that sends SIGKILL to a PID or a process group
  it did not just start, and make each prove the target is still its own.
- Fix the sender. No retry, skip or longer limit in the test.

## Acceptance

- The sender is named with evidence and can no longer kill another run's
  process, shown by a test that fails without the change.
