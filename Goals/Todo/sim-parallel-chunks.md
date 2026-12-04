---
id: sim-parallel-chunks
title: Deterministic multithreaded chunk updates
status: todo
priority: 10
complexity: 10
runner: claude
track: perf
depends: [snapshot-incremental-unblock, host-sim-thread]
blocked-by: []
areas: [sim-engine]
---

## Why
Noita-scale worlds need more than one core. A checkerboard schedule can update non-adjacent chunks concurrently without races.

## Scope
Update chunks in four checkerboard phases on a fixed worker count, with cross-chunk moves resolved in a deterministic order, so results are bit-identical to the serial path for the same seed and inputs.

## Acceptance
- Digest equality between serial and parallel modes across the replay suite. - Measured speedup of at least 1.8× on the dense benchmark scenes with four workers (local Mac; not an iPhone claim).
