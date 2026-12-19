---
id: debug-panel-timing-telemetry
title: Make the debug panel's tick and publish times measure what they name
status: inprogress
priority: 20
complexity: 3
track: perf
depends: []
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
---

## Why

The debug panel's timing values cannot be trusted, so a decision about the
2 ms publish budget or the tick cost would rest on wrong numbers. Found by
`world-streaming-host-verification` (PLAN.md states both defects).

- `SimulationWorker.swift` passes `publishTimeUs: nowUs() - publishStartUs` as
  an argument of `SnapshotBundle.from`, so it is evaluated before the bundle is
  built (`advanceRun`, `advanceStreamedRun`, `publishSandbox`). The panel read
  about 1 to 2 us where timing lines around the build read about 400 us.
- `GameModel` appends `bundle.tickTimeUs` and `bundle.publishTimeUs` to the
  600-sample rings once per frame and drops zeros, so a tick or publish between
  two frames is lost and a repeated bundle is counted again.

## Scope

- Publish time covers building the bundle and writing it to the buffer, on all
  three publish paths.
- Every worker tick and every publish gives exactly one sample, whatever the
  frame rate. A true zero is a sample; "no tick ran" is not.
- Update the PLAN.md sentence that describes the two defects.
- Non-goals: optimising publish or tick, measuring renderer draw time
  (`snapshot-incremental-apple-host-timing`).

## Acceptance

- A test with an injected clock fails on the current code: a bundle build that
  takes N us reports at least N us of publish time, on each publish path.
- A test shows that K ticks and publishes between two frames add K samples to
  each ring, and that a frame with no new bundle adds none.
- A headless Release run quotes the panel's tick and publish P50 and P95 for a
  Cave Run and a Streamed Run, labelled local Mac only.
- No change to simulation results: replay gate unchanged.

## Result

- Merged: an injectable worker clock; a bounded `WorkerTimingLog` (two
  600-sample rings, oldest overwritten) that `GameModel` drains every frame;
  the `SnapshotBundle` tick and publish time fields are removed; undrained
  samples are dropped when a run starts or resets; headless
  `state.workerTiming`; the test seam `onPublishBuildForTesting` (nil in
  production).
- Publish time now covers the bundle build plus the buffer write on all three
  publish paths. There is one sample per tick and per publish; a 0 us
  measurement is a sample; the sandbox reset is a publish sample with no tick;
  run-start baselines and `.empty` writes are not timed.
- Figures (local Mac only, not iPhone; Release headless, measured on fa4f8a023
  at background priority, load average about 5/6/8; figures under load vary 3
  to 4x), read from `state.workerTiming` (the debug panel does not show them).
  Cave Run (seed 42, tick 1291, 600-sample window): tick P50/P95 2377/2806 us,
  publish 326/363 us. Streamed Run (gallery:0, seed 1569778709011080495, tick
  1274, 600-sample window): tick 391/467 us, publish 411/518 us.
- Scope of the fails-on-old-code proof: the old defect (first bundle publish
  time 0, one bundle of lag) failed on main by a temporary test
  (SandboxWorkerTests.swift:508 and :514, hosted exit 65). The delivered tests
  do not compile on main. Five exact-N tests (Cave Run normal, Cave Run
  advance-error, streamed, sandbox start, sandbox tick) advance the clock 1000
  us inside the build and expect a publish sample of exactly 1007 and tick 7.
  One mutation was tried (end read moved before the build, Cave Run normal)
  and caught; a start read moved after the build would not be caught.
- Replay digests are unchanged; no Sources/ or Tests/ScenarioFingerprints
  changes. Tests: 104 hosted tests, 0 failures on the final tree;
  check-test-inventory ok; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`
  exit 0.
- Showcase scenario: exempt (telemetry only, no visible or behavioral change).
- Visual: PASS on fa4f8a023 (four captures under build/launch/telemetry-run1/).
  On e2c965abc it is recorded UNVERIFIED because the headless re-drive was
  denied by the permission system (the Release build of HEAD succeeded; HEAD
  only adds a nil-default seam, tests and docs).
- Unverified: iPhone timing; the debug panel display of the values (out of
  scope, would be a follow-up); the other four paths are not mutation-tested.
- Follow-up ideas (not filed): guard against a start read moved after the
  build (advance the clock before the build too) and mutation-test the other
  four paths; show worker tick and publish P50/P95 in the debug panel with a
  UICatalog entry.
