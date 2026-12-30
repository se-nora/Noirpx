---
id: selftest-kills-own-processes-only
title: Check scripts signal only processes that are still theirs
status: todo
priority: 30
complexity: 5
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
group: scenario-capture-watchdog-outside-sigkill
---

## Why

Several check scripts SIGKILL a pid or process group they recorded earlier and
no longer own, some on every green run. Once the number is reused, the signal
lands on an unrelated process, possibly in another worktree's delivery run. This
was found by reading, while looking for who killed a test's ffmpeg stub; it is
an unlikely cause of that failure and no such hit has been observed.

## Scope

Found by reading (verify each before changing it):

- `scripts/test-showcase-videos.sh`: the EXIT trap (`kill_ffmpegs`) kills every
  recorded ffmpeg stub pid, after the script has already checked they are gone.
- `scripts/test-checks-build-gate.sh`: `kill_recorded` signals the recorded
  process group and pids at the end of every case, dead or not.
- `scripts/test-run-unit-tests.sh` and `scripts/test-hosted-test-watchdog.sh`:
  `finally` blocks kill pids already confirmed gone.
- To classify: the `kill_trees` calls in `scripts/build-limit.py`, the pid file
  kill in `scripts/test-memory-headroom-gate.sh`, and every other kill of a
  recorded pid or group under `scripts/`.

Non-goals: limits, case bodies, the interrupt-timing gaps
(`checks-build-gate-selftest-interrupt-tail`), the autoloop's own scripts, and
any claim that this fixes the capture watchdog failure. The build gate self-test
is shared with other goals of this area; start from what they have merged.

## Acceptance

- [ ] `## Result` lists every kill of a recorded pid or process group under
      `scripts/`, each marked as: own child not yet reaped, already
      identity-checked, matched by the run's own `mktemp` path, or fixed here.
- [ ] For each script fixed, a test puts a live bystander (its own child) where
      the recorded pid or group goes: the bystander survives, and the test fails
      without the change. The test runs from `scripts/checks.sh`.
- [ ] For each script fixed, a real leftover of its own is still killed.
- [ ] No case or assertion is removed; the changed self-tests and
      `scripts/checks.sh <worktree> --quick` pass. A changed self-test that
      `--quick` skips is run directly.

## Result
