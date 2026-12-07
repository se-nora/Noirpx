---
id: chunk-streaming-cave-world-source
title: Stream a generated CaveWorld through StreamedWorld
status: planning
priority: 15
track: perf
depends: [on-demand-chunk-loading]
blocked-by: []
areas: [streaming, worldgen]
---

## Why
`StreamedWorld` regenerates unmodified chunks from `StreamedWorldGenerator`.
Cave Run content comes from `CaveWorldGenerator`, which builds a whole
`CaveWorld` up front. If Cave Run is ever played through the streamed world,
it needs a chunk content source backed by a generated `CaveWorld` (1 byte per
cell, chunk-aligned) instead of the streamed generator.

PO note: recommend dropping this goal unless `world-continuous-descent` keeps
Cave Run content.

## Scope
A content source for `StreamedWorld` that serves 64 × 64 simulation chunks
from a generated `CaveWorld`, keeps at most 1 byte per cell after
construction, and regenerates unmodified chunks bit-equal. Reuses the
priority-driven residency step; no second residency mechanism.

## Acceptance
- An unmodified chunk evicted and returned equals the `CaveWorld` cells
  (cells, initial thermal state, zero motion).
- The source retains at most 1 byte per cell (test).
- A tracker-driven descent of a generated cave stays within the streaming
  ceilings with no visible chunk missing.

## Result

Written at delivery: merge summary and unverified dimensions.
