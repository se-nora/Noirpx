---
id: priority-band-host-wiring
title: Feed camera priority bands into the simulation worker
status: todo
priority: 28
complexity: 6
track: perf
depends: [chunk-priority-tracker, priority-banded-simulation]
blocked-by: []
areas: [host, streaming]
runner: claude
group: demand-driven-chunk-streaming
---

## Why

No queued goal connects `ViewportTracker` to the worker's tick, and the
simulation viewport (300 cells) is narrower than the rendered one (509 cells).

## Scope

`SimulationWorker` owns one `ViewportTracker`, updates it once per tick with a
viewport covering the rendered extent, resets it on run or level replacement,
and passes the priorities to `Simulation.advance`. Out of scope: band rules,
chunk loading/unloading, parallelism.

## Acceptance

- [ ] Every chunk intersecting the rendered viewport, plus a one-chunk margin,
      is critical in a host-level test.
- [ ] The tracker updates exactly once per tick, also when the host runs several
      ticks per callback.
- [ ] Restart, new run, and level change start with a fresh tracker.
- [ ] The same seed, inputs, and viewport sequence give identical snapshot
      digests.
- [ ] Local Release p95 tick and per-tick tracker cost are recorded before and
      after as local results.
- [ ] Manual check: the macOS app launches and Cave Run plays with no visible
      stall at screen edges; recorded as unverified if launching is denied.

## Result

Written at delivery: merge summary and unverified dimensions.
