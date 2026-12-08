---
id: world-streaming-parallel-generation
title: Generate streamed chunks ahead on background workers
status: planning
priority: 35
complexity: 7
track: perf
depends: [world-streaming]
blocked-by: []
areas: [sim-engine, worldgen]
runner: claude
---

## Why
`StreamedWorld` generates up to four simulation chunks per tick on the
simulation thread, which bounds the declared camera speed (8 cells per tick)
and puts generation inside the tick budget. Nora wants near chunks first and
parallel generation later.

## Scope
Prefetch generation on background workers beyond the wanted window, keeping
the install order and the digests identical to the serial path (generation is
a pure function of seed and cell; only installs touch the simulation).
Measure the removal of install-tick spikes and raise the declared camera speed
with a re-proof of the visibility bound.

## Acceptance
- The streamed replay digests are byte-identical with prefetching on and off.
- `SimBenchmark --streaming` shows lower p99/max tick time at the same speed,
  and passes at the raised camera speed with no visible chunk missing.
