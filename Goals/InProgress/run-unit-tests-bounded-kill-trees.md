---
id: run-unit-tests-bounded-kill-trees
title: The unit-test runner's abort path kills its process tree without hanging or raising
status: inprogress
priority: 5
complexity: 3
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`scripts/run-unit-tests.py` keeps its own copy of `process_tree` and
`kill_trees` (lines 125-155). Its `process_tree` runs
`subprocess.run(["ps", "-axo", "pid=,ppid=,pgid=,time="], ..., check=True)` with
no timeout and nothing catches its errors. A stuck `ps` hangs the abort path
(`abort` calls `kill_trees` while holding `children_lock`), so a timed-out or
interrupted unit-test run never finishes killing its children. A failing `ps`
(missing, non-zero exit, unparsable line) raises out of `kill_trees` and skips
the kill altogether. `kill_trees` in `scripts/hosted-test-watchdog.py`, merged by
`kill-trees-slow-process-table`, is bounded by one whole-call deadline, runs each
`ps` in its own session and kills its process group, and falls back explicitly;
the runner has none of that.

## Scope

- `process_tree` / `kill_trees` / `abort` in `scripts/run-unit-tests.py`, and
  its self-test.
- Either bound and harden the runner's own copy (one whole-call deadline, `ps`
  in its own session killed as a group on the deadline, explicit fallback that
  kills the stopped pids and the roots' process groups, never raises), or share
  one implementation with `kill_trees` in `scripts/hosted-test-watchdog.py`. The
  runner reads CPU time (`time=`) too, so a shared version must keep that
  column; pick the shape with the smaller diff and record why in `## Result`.
- Non-goals: the runner's timeouts, limits and output, `scripts/build-limit.py`,
  the watchdog's host probes.

## Acceptance

1. With a PATH shim `ps` that never exits, `kill_trees` in the runner returns
   within a bound stated in `## Result` (measured), does not raise, and kills the
   roots' process groups.
2. With a `ps` that answers after 6 s, a descendant in its own process group is
   still killed.
3. With a missing or failing `ps`, `kill_trees` falls back to the roots' groups
   without raising.
4. Each case is red on main's `scripts/run-unit-tests.py` and green on the
   branch.
5. The existing run-unit-tests behaviour and its self-tests are unchanged and
   pass.

## Result

`scripts/run-unit-tests.py` now bounds and hardens its own `process_tree` and `kill_trees`, the same way `scripts/hosted-test-watchdog.py` does: one 15 s whole-call deadline (`KILL_TREES_SECONDS`, 1 s of it, `KILL_PS_REAP_SECONDS`, kept to kill and reap a stuck `ps`), `ps` started in its own session and killed as a group, and a fallback that SIGKILLs the already stopped processes and each root's process group; `kill_trees` never raises, so `abort` can no longer hang on `ps` or skip the kill when `ps` fails, is missing or prints rubbish.

- Share vs own copy: the runner keeps its own copy. It also reads the `time=` column for the CPU limit, the watchdog's self-test shims match its three-column read, and `scripts/build-limit.py` imports the watchdog's copy; hardening in place is the smaller diff. Neither script imports the other.
- CPU sample (deliberate behaviour change): a `ps` read for the CPU limit that fails or takes over 10 s (`CPU_SAMPLE_PS_SECONDS`) is now skipped, with one `note:` line per `run_limited` call; only the wall-clock limit applies until a sample succeeds. Before, the read raised and aborted the run.
- Measured (8 new self-test cases, `sh scripts/test-run-unit-tests.sh --process-table-cases scripts/run-unit-tests.py`, 8/8 ok): `kill_trees` with a never-exiting `ps` returned in 14.0 s (bound 15 s) and killed the root's group; `ps` answering after 6 s then stuck: 14.0 s, the grandchild in its own group killed; every read taking 6 s: 12.1 s, grandchild killed; missing, failing and garbage `ps`: 0.0 s, the roots' groups killed, no exception. CPU sample with a stuck `ps`: 14.0 s and with a failing `ps`: 12.0 s for a whole `run_limited` call over a 12 s child, one `note:` line, return code 0.
- RED ON MAIN (same command with main's runner): stuck-ps, slow-then-stuck and cpu-sample-stuck-ps hang until the 60 s outer timeout; missing-ps raises FileNotFoundError, failing-ps CalledProcessError, garbage-ps ValueError in `kill_trees`; cpu-sample-failing-ps raises CalledProcessError in `run_limited`. 7 of 8 fail on main. `kill-trees-slow-ps` is green on main by design: it pins that the deadline is not too tight for two 6 s reads; acceptance 2 is shown red on main by `kill-trees-slow-then-stuck` (a 6 s read, then a stuck one, must still kill the descendant in its own group).
- The new cases also run in normal mode of `scripts/test-run-unit-tests.sh` before its Swift fixture, so `scripts/checks.sh --full` covers them. The missing-`ps` case sets PATH to an empty directory and works because python3 is called by absolute path.
- Checks: code review APPROVE (opus, two rounds); tester PASS: new cases, `scripts/test-hosted-test-watchdog.sh`, `scripts/checks.sh --quick` (XCTest 3143 passed/45 skipped, Swift Testing 31 passed, warning gate 0 warnings); no change to the watchdog, its self-test, `build-limit.py`, `checks.sh`, Sources or Tests. QA skipped: tooling-only diff (scripts/, README.md), no AppleHost/, Xcode project, GamePresentation or .metal paths, and reviewer APPROVE plus tester PASS cover every criterion with command results. No showcase scenario and no visual check: tooling goal, exempt.
- Unverified: the Swift fixture self-test (normal mode of `scripts/test-run-unit-tests.sh`, the TIMEOUT / exit 124 path through the changed kill) and xcodebuild were left to `merge-goal.sh --checks full`; the 13-20 s timing ranges were observed under low-priority load and the slow cases could flake on a very loaded host; while `ps` stays stuck each CPU sample can hold up the poll loop for up to 10 s (not measured over a long run); a descendant in its own group that no table read saw survives the fallback kill.
- Residual: `scripts/hosted-test-watchdog.py` around lines 46-47 still calls its functions "a bounded variant of" the runner's, now imprecise (out of scope, not edited). Possible follow-up: stop sampling after repeated CPU-sample failures so a stuck `ps` does not delay the wall-clock check by 10 s per sample.
