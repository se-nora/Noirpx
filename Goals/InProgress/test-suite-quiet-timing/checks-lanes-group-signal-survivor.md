---
id: checks-lanes-group-signal-survivor
title: Leave no process behind when a signal hits the whole process group of checks.sh
status: inprogress
priority: 4
epic: tooling
depends: [test-suite-profile-and-prune, merge-gate-without-tsan-replay]
blocked-by: []
areas: [tests-infra, tooling]
runner: claude
complexity: 4
group: test-suite-quiet-timing
---

## Why

SIGTERM sent to the whole process group of `checks.sh` while its lanes ran left three test processes alive
(`docs/test-suite-audit.md`, "Lanes", "Known gap"). Leftover processes hold memory and CPU on a machine that runs
several passes at once, and can disturb the next run.

Likely cause, read from the code and not proved: the signal ends the lane shells first. A child that ignores it then
loses its parent. If `scripts/stop-lanes.py record` (about every 2 s) had not seen that child yet, `stop` cannot link it
to a lane.

## Scope

- `scripts/stop-lanes.py`, the lane functions of `scripts/checks.sh`, and `scripts/test-checks-build-gate.sh`.
- Reproduce first, without load: in the self-test's copy of the script, make `record` do nothing and keep `stop` real,
  with a child that ignores SIGTERM and starts late.
- The fix is open. First candidate: one process group per lane, so that a group signal reaches only `checks.sh`, which
  then stops intact lanes. State what SIGKILL of the whole group does afterwards. `checks.sh` never kills its own group,
  because the caller may share it.
- Also read from the code: when `ps` never answers and nothing was recorded, `stop-lanes.py stop` prints nothing and
  returns 0. It must instead end the processes, or print an error and return non-zero.
- The lane message "failed before its first step" has no test yet.

Not in scope: `kill_trees` and the message of `build-limit.py` (`kill-trees-fallback-survivor`), the self-test's own
interrupt handling (`checks-build-gate-selftest-interrupt-tail`), which steps run, the lane layout.

## Acceptance

- A new self-test case on the `--scripts` lanes, with a child that ignores SIGTERM and starts after the last record,
  fails on the old scripts and passes on the new ones. `## Result` shows both outputs.
- The existing case that sends SIGTERM to the process group also runs on the `--scripts` lanes, and passes 20 runs in a
  row under a stated artificial load, each run exiting 143 with no process left. `## Result` gives the load.
- A named self-test case covers a `ps` that always fails: every process is gone, or `stop-lanes.py` prints an error and
  returns non-zero.
- A named self-test case covers "failed before its first step" and the exit code.
- `sh scripts/test-checks-build-gate.sh` and `scripts/checks.sh <worktree> --scripts` pass.
- "Not covered" in `scripts/stop-lanes.py` and "Known gap" in `docs/test-suite-audit.md` match the new behaviour.
- `## Result` says whether the cause of the first sighting was reproduced or is only inferred. It makes no claim that no
  process can ever survive.

## Result

Written at delivery.
