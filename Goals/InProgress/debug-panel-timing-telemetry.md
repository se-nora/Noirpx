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
