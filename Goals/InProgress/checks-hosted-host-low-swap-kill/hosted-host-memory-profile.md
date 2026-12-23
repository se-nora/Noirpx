---
id: hosted-host-memory-profile
title: The hosted test step records the host's memory per test
status: inprogress
priority: 6
complexity: 4
track: tooling
depends: []
blocked-by: []
areas: [tests-infra]
runner: claude
group: checks-hosted-host-low-swap-kill
---

## Why

A gate run today leaves no record of how much memory the hosted test host used:
`scripts/checks.sh` runs `scripts/hosted-test-watchdog.py` without `--report`,
the watchdog keeps only one overall peak, and a host killed from outside
(jetsam, xcodebuild) prints nothing about memory. The 2026-12-13 kills could not
be explained for that reason. Per-test numbers show which tests raise the
footprint and whether it grows through the suite.

## Scope

- In `scripts/hosted-test-watchdog.py`, gate all new behaviour on
  `--memory-report FILE`; without it the watchdog behaves as before.
- At each `Test Case '...' started.` line and each
  `passed|failed|skipped (N seconds).` line the output pumps already scan, read
  the footprint of the current host pids (a locked copy of the monitor's pid
  map, no `ps` in the pump), not only on the 2 s timer: most tests are shorter
  than one sample. The monitor's `check()` keeps its contract.
- Write a TSV with one row per test: footprint at start, at end, highest sample
  inside the test (line and timer samples). A missing reading is `-`, never 0.
  An open test keeps its row with end `-`.
- Write the TSV and at most 12 summary lines on stderr (overall peak and its
  test, top 5 by growth, top 5 by in-test peak) on normal, signal and
  memory-limit exits and after the host is killed from outside. A failed report
  write warns and never changes the exit code.
- `scripts/checks.sh`: pass `--memory-report .build/checks-logs/hosted-memory.tsv`
  on the hosted step only.
- README hosted-watchdog section and `scripts/test-hosted-test-watchdog.sh`.
- Non-goals: the post-mortem and `JetsamEvent` lookup
  (`hosted-host-kill-post-mortem`), changing the 6144 MB ceiling, fixing leaks,
  any pre-start gate (`hosted-memory-headroom-gate`),
  `classify-checks-failure.py` (a different repository).

## Acceptance

1. `sh scripts/test-hosted-test-watchdog.sh` passes with the new cases, and the
   existing cases pass unmodified.
2. A fake test that adds about 300 MB and lasts under 2 s shows the growth in its
   TSV row and ranks first by growth; the case is deterministic through pauses or
   handshakes, so sampling on the timer alone would fail it.
3. A generated log with 800+ tests and a live fake host yields one row per test
   and a summary of at most 12 lines.
4. A `kill -9` of the fake host and a memory-limit stop each leave the open
   test's row; exit codes match those without `--memory-report`.
5. A real hosted run's TSV has one row per test case, and `## Result` quotes the
   overall peak, the test that reached it, the top 5 by growth, the count of rows
   with `-` and a suggested ceiling. If the run cannot complete, say so as an
   unverified dimension.
6. `scripts/checks.sh <worktree> --quick` passes with the warning gate clean.
