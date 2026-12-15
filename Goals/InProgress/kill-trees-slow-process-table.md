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

kill_trees (scripts/hosted-test-watchdog.py, loaded by scripts/build-limit.py) now has one whole-call deadline, KILL_TREES_SECONDS = 15 s, shared by all its process-table reads. Each `ps` read runs in its own session and its process group is SIGKILLed when the deadline passes, so a reader whose child holds the pipe cannot stall it. A slow read (6 s) no longer drops a descendant in its own process group. A table that cannot be read still falls back to killing the stopped pids and the roots' groups (stated limit: a descendant never seen by any read survives). It never raises.

Bound: 15 s for the whole call; measured 14.0 s with a `ps` that answers once after 6 s and then never exits (kill-trees-slow-then-stuck). Missing `ps`: fallback in 0.0 s.

New self-test cases in scripts/test-hosted-test-watchdog.sh: kill-trees-slow-ps (12.2 s), kill-trees-slow-then-stuck (14.0 s), kill-trees-missing-ps (0.0 s); about 26 s added to that self-test.

Red on main: kill-trees-slow-ps fails with "lacks part of the tree" on main's hosted-test-watchdog.py. The check used a scratch copy of main's file next to the new test script, not a main worktree.

Shimmed gate (PASS, 60 s; 18 shimmed `ps` reads): `env PATH=<dir>:/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin PYTHONDONTWRITEBYTECODE=1 sh scripts/test-checks-build-gate.sh`, where `<dir>/ps` is:

    #!/bin/sh
    if [ "$*" = "-axo pid=,ppid=,pgid=" ]; then
        echo "$$" >> "$(dirname "$0")/calls"
        sleep 6
    fi
    exec /bin/ps "$@"

The gate prints only its verdict, so PASS covers T2, R1 and S1 as part of its 21 cases. Plain gate: PASS in 22 s. Watchdog self-test and `scripts/checks.sh --quick` pass.

QA skipped: tooling-only goal (areas tooling, tests-infra; nothing under AppleHost/, Noirpx.xcodeproj/, Sources/GamePresentation/, no .metal), reviewer APPROVE and tester PASS cover every criterion with command results. No showcase scenario or visual check: tooling goals are exempt. README documents the 15 s bound and corrects the stale 120 s text to 1200 s.

Unverified: the saturated, background-priority gate run (8x `yes`) that motivated the goal; individual T2/R1/S1 durations; real `ps` timing under load against the 15 s bound.
