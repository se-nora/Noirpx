---
id: kill-trees-slow-process-table
title: A build's whole process tree is killed when the process table is slow to read
status: inprogress
priority: 5
complexity: 4
track: infra
depends: []
blocked-by: []
areas: [tooling, tests-infra]
runner: claude
---

## Why

`kill_trees` in `scripts/hosted-test-watchdog.py` (imported by
`scripts/build-limit.py`) reads the process table with
`ps -axo pid=,ppid=,pgid=` under a 5 s timeout (`KILL_PS_TIMEOUT_SECONDS`,
line 85; `process_tree`, line 241). On a timeout it kills only the processes it
already stopped and the roots' process groups, so a descendant in another
process group survives. A PATH shim that delays only that `ps` by 6 s makes
`scripts/test-checks-build-gate.sh` cases T2 and S1 fail "processes still
alive" on main; without the shim the self-test of
`checks-build-gate-selftest-bg-saturated` passes them. In a saturated run at
background priority (8 `yes` on 8 CPUs, peak load 141), T2, R1 and S1 failed the
same way, so a busy delivery host can leak a hung build's processes and fail the
merge gate.

## Scope

- `kill_trees` / `process_tree` in `scripts/hosted-test-watchdog.py`, and one
  regression case in `scripts/test-hosted-test-watchdog.sh`.
- `kill_trees` stays bounded and never raises (build-limit.py relies on that).
  A slow table read must not drop descendants. A table that cannot be read at
  all stays an explicit fallback.
- Non-goals: the limits in `scripts/build-limit.py`, `scripts/checks.sh`,
  `scripts/test-checks-build-gate.sh`, the hosted-test watchdog's host-probe
  timeouts.

## Acceptance

1. A new case in `scripts/test-hosted-test-watchdog.sh` runs `kill_trees` on a
   tree whose grandchild is in its own process group, with `ps` delayed past 5 s
   by a PATH shim. It fails on main (grandchild alive) and passes on the branch.
2. With the same 6 s `ps` delay shim, cases T2, R1 and S1 of
   `scripts/test-checks-build-gate.sh` pass. The command and shim are in
   `## Result`.
3. With a `ps` that never exits, `kill_trees` returns within a bound stated in
   `## Result`, does not raise, and still kills the roots' process groups. The
   time is measured.
4. `scripts/test-hosted-test-watchdog.sh` and `scripts/test-checks-build-gate.sh`
   pass at default priority. The checks build gate self-test's 21 case names are
   unchanged.

## Result

Written at delivery.
