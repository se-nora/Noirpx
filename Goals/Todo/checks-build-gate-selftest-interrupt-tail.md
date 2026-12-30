---
id: checks-build-gate-selftest-interrupt-tail
title: Close the build gate self-test's interrupt-path gaps
status: todo
priority: 40
complexity: 3
epic: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
---

## Why

An interrupt (TERM/INT/HUP) of `scripts/test-checks-build-gate.sh` cleans up,
but can take longer than needed. An early group TERM takes about 12 s because
`case_exit` waits up to 10 s for a `pgid` that the signalled start never writes
(2 of 5 early-TERM runs). Two more gaps are known from reading only: a signal
between a case's launch and the `case_pids` append can leave the final `wait`
blocked for 60-120 s, and a pid probe in `stop_on`/`case_stop` that prints
nothing (fork failure, or the probe killed) skips cleanup.

## Scope

- Signal and exit paths of `scripts/test-checks-build-gate.sh` only (`stop_on`,
  `stop_all`, `case_stop`, `case_exit`, the case launch).
- Non-goals: case bodies, assertions, limits, queue lengths,
  `scripts/checks.sh`, `scripts/build-limit.py`.

## Acceptance

- A group TERM sent within the first 2 s returns in at most 5 s in each of ten
  runs: exit 143, no process left, no temp directory left, no PASS. Times are in
  `## Result`.
- With the pid probe forced to print nothing, an interrupted run still leaves no
  process and no temp directory, with the exit status unchanged.
- A signal injected between a case's launch and its pid being recorded returns
  in at most 15 s with nothing left behind.
- The self-test passes, its wall time at default priority is within 10% of
  23.6 s, and the 21 case names and the set of cases failing against
  `git show 8d87a2d6^:scripts/checks.sh` are unchanged.

## Result

Written at delivery.
