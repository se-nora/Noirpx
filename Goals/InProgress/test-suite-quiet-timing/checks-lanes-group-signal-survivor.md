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

Each check lane now runs in its own process group, so a signal to the group of `checks.sh` reaches only `checks.sh`,
which then stops intact lanes. `stop-lanes.py stop` leaves that group too, so SIGTERM followed by SIGKILL of the group
does not end it before its grace and kill. When `ps` always fails, it ends the lane groups, prints an error and returns
1. A lane that fails before its first step is named and keeps its exit code.

New case L7 (`--scripts` lanes, child ignores SIGTERM and starts after the last record):

- Scripts of the branch point `5d0e1d663`:
  `FAIL: L7 a child started after the last record does not survive SIGTERM of the group`,
  `processes still alive: 72403 72411 72412` (one `/bin/sh`, two `fake-sleeper`).
- New scripts: `test-checks-build-gate: PASS`.

L8 (process started during the stop) and L9 (`ps` always fails) also fail on the old scripts. L10 ("failed before its
first step", exit 7) and the group-SIGTERM cases pass on both, so they cover behaviour but do not tell old from new.
L11 (SIGTERM, then SIGKILL of the group during the stop) failed on the first version of this change and passes now.

Group SIGTERM on the `--scripts` lanes: 20 of 20 runs in a row passed, each exit 143 with no process left. Load: 16 busy
Python loops on 8 cores plus other sessions' work, 1-minute load average 47 at the start and 60 to 139 after each run.

Checks: `sh scripts/test-checks-build-gate.sh` PASS; `scripts/checks.sh <worktree> --scripts` exit 0;
`scripts/checks.sh <worktree> --quick` exit 0.

Cause of the first sighting: the mechanism was reproduced without load (L7). That it is what happened at the first
sighting is only inferred.

Some processes can still survive:

- SIGKILL of `checks.sh` or its group with no earlier signal leaves the lanes running. So does a SIGKILL that arrives
  before `stop-lanes.py` has left the group. Before this change a group SIGKILL ended them.
- A lane never recorded while `checks.sh` was alive is left alone once `checks.sh` is gone.
- A process that leaves its lane's group and loses its parent between two reads of the process table can be missed.
  Without a process table only the lane groups are signalled.
- An error while `stop` rewrites its `--seen` file (disk full, worktree removed) ends it before the kill, as before.
- A stalled (not closed) stderr reader can block `stop` on the note printed when `ps` fails, before that kill.

Not verified: Ctrl-Z on a terminal; `--full` lanes with real app builds, `build-limit.py` and `xcodebuild`; a stalled
reader; reuse of a process id against the self-test's `kill_recorded` guard.

Short chain: complexity 4, areas tests-infra and tooling, one implementer and one reviewer; review asked for changes
once (TERM then KILL of the group), then approved `f0cdfef9c`.

QA skipped: no app, rendering or platform path changed, and the review's APPROVE plus the passing checks give command
results for every criterion.
