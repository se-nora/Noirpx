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
- No `MaterialBehavior` destination method returns `[CellPosition]`; the Result
  shows the grep over `Sources/SimulationCore/Materials` and its empty output.
- All behavior-level tests pass.
- `SimBenchmark --allocations` (Release) is run before and after on every scene
  and schedule it measures; both tables go into the Result. Allocations per tick
  drop on sand_avalanche, water_oil_pool and fire_oil_burn on the scan and
  phased-1 lines, and rise on no scan or phased-1 line; phased-4 lines move by
  no more than the spread recorded in PLAN.md's allocation baseline.
- `scripts/replay-gate.sh` and `scripts/phased-replay-gate.sh` pass with no
  golden digest re-recorded; `SimBenchmark --digest` matches `main`.
- `SimBenchmark --phased` P50 tick is not worse than `main` on any scene (local
  Release numbers, both recorded in the Result; not iPhone evidence).
- No showcase scenario: pure performance change with identical output.

## Result
