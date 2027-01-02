---
id: swiftpm-run-world-grouping
title: Batch SwiftPM tests by generated world
status: inprogress
priority: 5
epic: testing
depends: [starting-run-cache-hosted, swiftpm-run-file-cache]
blocked-by: []
areas: [sim-engine, tests-infra]
runner: claude
complexity: 6
---

## Why

This is step 3 of `swiftpm-run-file-cache`. Separate test processes regenerate the same worlds. Grouping the
tests by world was estimated to save 44 to 57 s; that figure was simulated, not measured. It needs
`StartingRunCache` on main.

`test-suite-profile-and-prune` deleted 21 package test methods and made others cheaper, so measure on that suite.
Its `docs/test-suite-audit.md` records the unit step at 1000 s wall and 2408 s CPU, and world generation at 33.5% of
the summed per-test seconds of an earlier run of the same day (both loaded, indicative only).

## Scope

- Opt SwiftPM tests into `StartingRunCache` one by one, with the skip rule and verdicts of
  `starting-run-cache-hosted` (its Scope 3). Excluded tests stay uncached.
- The cache logs the keys each test used beside the timings file.
- The runner batches by key, capped at about 120 s. Tests without a key are packed as before.
- If `boss-arena-daily-seeds` merges, world seeds change daily. A batch key must then not contain the seed
  value (use its position among the daily seeds), or the previous run's keys never match on a new day. Measure
  the repeated generation again on the new suite before building: the 44 to 57 s estimate predates it.
- If the step 4 format of `swiftpm-run-file-cache` loads in under a quarter of generation time and at least
  30 s of wall time in repeated generation remains, propose sharing between processes as a new goal. Any such
  sharing must never serve a world built by other code, must tolerate concurrent writers and must fail loudly
  on a damaged entry. Step 4 measured load/generate at 0.027 on CPU and 0.016 on wall; its prototype was not
  kept (it lived in a gitignored scratch folder).

## Acceptance

- [ ] The SwiftPM step is timed before and after, at least 3 runs each, with machine load stated. The change
      is dropped, and said so, if it saves nothing measurable.
- [ ] A table lists the opted-in and excluded tests, each with its reason.
- [ ] No test is lost or run twice, and no assertion is weakened.
- [ ] A runner self-test covers batching by key and shows that per-test time limits still hold inside those
      batches.
- [ ] The remaining repeated-generation wall time and the sharing decision are in `## Result`.
- [ ] All checks pass; no new warning; the macOS build succeeds.

No showcase scenario: nothing visible or behavioural changes.

## Result

Written at delivery.
