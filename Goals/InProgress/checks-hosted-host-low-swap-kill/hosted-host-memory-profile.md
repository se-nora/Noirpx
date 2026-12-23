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

- In `scripts/hosted-test-watchdog.py`: read the footprint of the current host
  pids at each `Test Case '...' started.` line and each
  `passed|failed|skipped (N seconds).` line the output pumps already scan, not
  only on the 2 s timer (most tests are shorter than one sample). Copy the
  monitor's pid list under a lock. Keep per test: footprint at start, at end,
  highest timer sample inside it.
- Write the full table as TSV to `.build/checks-logs/hosted-memory.tsv` (path
  overridable for the self-test) and, at exit, at most 12 lines on stderr: the
  overall peak and its test, the top 5 tests by growth (end minus start), the
  top 5 by in-test peak.
- Post-mortem: when the command exits non-zero, the host is gone and the
  watchdog did not stop it, print the host's last footprint, the last test
  started, and the path of any `JetsamEvent-*.ips` under
  `/Library/Logs/DiagnosticReports` modified since the run started. A failure of
  any probe here is skipped and never changes the exit code.
- `scripts/checks.sh`: pass the new report options on the hosted step only.
- README hosted-watchdog section: describe the table, the summary and the
  post-mortem; keep it current.
- `scripts/test-hosted-test-watchdog.sh`: a fake host through two fake tests
  where one adds about 300 MB (asserts its TSV row and its place in the
  summary, and the summary's line cap), and a fake host killed with `kill -9`
  (asserts the post-mortem line).
- Measurement, taken by the delivery pass: one real `checks.sh --full` hosted
  run, with the summary quoted in `## Result`. Do not change the 6144 MB ceiling
  here; report the measured healthy peak and a suggested ceiling.
- Non-goals: fixing leaks, any pre-start gate (`hosted-memory-headroom-gate`),
  `classify-checks-failure.py` (a different repository).

## Acceptance

1. `sh scripts/test-hosted-test-watchdog.sh` passes with the new cases above, and
   the existing cases pass unchanged.
2. A real hosted run's `.build/checks-logs/hosted-memory.tsv` exists with one
   row per test case, and the `## Result` quotes the overall peak, the test that
   reached it and the top 5 by growth. If the real run cannot complete (queue,
   host failure), say so as an unverified dimension.
3. The summary stays within 12 lines for a suite of 800+ tests (asserted in the
   self-test with a generated log).
4. `scripts/checks.sh <worktree> --quick` passes with the warning gate clean.
