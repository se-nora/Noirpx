---
id: sim-destinations-in-scratch
title: Destination arrays written into ChunkScratch
status: todo
priority: 35
complexity: 7
track: perf
depends: [sim-scratch-buffers]
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why
`MaterialBehavior.destinations()` and `secondaryDestinations()` return freshly allocated `[CellPosition]` arrays for every acting cell. These short-lived arrays are allocated and discarded per cell per tick, adding heap pressure and GC risk on iPhone. Writing destinations into pre-allocated fixed-capacity buffers in `ChunkScratch` removes these allocations.

## Scope
- Change `MaterialBehavior.destinations()` and `secondaryDestinations()` static method signatures to write into output buffers in `ChunkScratch` instead of returning `[CellPosition]`.
- Update all `*Behavior.swift` subclasses (~15 files) to write destinations into scratch buffers.
- Update `Simulation.advance()` call sites to read from scratch buffers.
- Max capacity: 8 destinations per material (current maximum from offsets + diagonals).
- Preserve destination order and RNG consumption; digests unchanged.

## Acceptance
- Instruments (Release): 0 `[CellPosition]` allocations from `destinations`/`secondaryDestinations` per tick.
- All behavior-level tests pass.
- Digest identical for all 5 `SimBenchmark` scenes.
- P95 tick ≤ 3.5µs (baseline 2.7µs); P50/P95/MAX recorded in PLAN.md.

## Result
