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

Written at delivery.
