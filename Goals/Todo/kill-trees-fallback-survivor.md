---
id: kill-trees-fallback-survivor
title: Do not leave a hung build's process alive when the process table read fails
status: todo
priority: 30
epic: tooling
depends: [hosted-test-watchdog-unwatched-under-load]
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
complexity: 6
refinement-costs: 1.92
refinement-costs-architect: 0.55
refinement-costs-manager: 1.37
---

## Why

When a hung build is stopped and the `ps` read in `kill_trees`
(`scripts/hosted-test-watchdog.py`) fails or passes the 15 s deadline, only the
already stopped pids and the roots' process groups are killed. A descendant in
its own group survives, nothing is printed, and `scripts/build-limit.py` still
says "its process tree was killed". One `ps` read may use the whole deadline, so
a plain retry has no time left after a slow read.

In a saturated run of `scripts/test-checks-build-gate.sh` (peak load 80), case
S1 left one fake sleeper alive in its own group. This fallback is the likely
cause, not proven. Case C1's "still holds its output" note in that run does not
show a second survivor.

The `depends` is for safety: before it lands, this self-test can kill unrelated
processes.

## Scope

- `scripts/hosted-test-watchdog.py`: when `ps` fails or times out, continue the
  same stop-and-rescan loop with a process table read in this process through
  libproc (no child process; the file already loads libproc through ctypes;
  check the calls and struct layout against the SDK headers, and whether other
  users' processes are readable). Fall back to the group kill only if that fails
  too. `kill_trees` also returns why a fallback ran (nothing after a full scan),
  prints one line when one did, stays within its bound and never raises. Its
  docstring states what no read can find: a descendant in its own group already
  reparented to launchd before the first read. Adjust `stop_run` and its
  survivor lines to the new return value.
- `scripts/build-limit.py`: claim the tree was killed only after a full scan;
  otherwise say what may survive.
- `scripts/test-hosted-test-watchdog.sh` and the README paragraphs on
  `kill_trees`.
- Non-goals: any limit; `scripts/checks.sh`;
  `scripts/test-checks-build-gate.sh` (owned by the build gate self-test goals);
  `scripts/run-unit-tests.py` (`run-unit-tests-kill-fallback-survivor`); a new
  shared module under `scripts/`; replacing `ps` as the first reader.

## Acceptance

- [ ] `kill-trees-missing-ps` requires the grandchild in its own group to be
      dead. Fails on `main`.
- [ ] New case `kill-trees-stuck-ps` (`ps` never answers from the first read):
      the grandchild is dead within the existing bound. Fails on `main`.
- [ ] New case `kill-trees-no-table` (both readers fail): the call returns within
      the bound, does not raise, and reports the reason.
- [ ] A `build-limit.py` case with both readers failing prints no "its process
      tree was killed" and one line saying what may survive. Fails on `main`.
- [ ] `sh scripts/test-hosted-test-watchdog.sh` passes, including
      `kill-trees-slow-ps` and `kill-trees-slow-then-stuck`, and
      `sh scripts/test-checks-build-gate.sh` passes.
- [ ] `## Result` says the cause of the S1 survivor is not proven.

## Result
