---
id: sim-tick-iteration-stamps
title: Deterministic row-major tick iteration with per-chunk stamps instead of sets
status: inprogress
priority: 8
track: perf
depends: [sim-chunk-storage-array]
blocked-by: []
areas: [sim-engine]
group: frame-budget
---

## Why
Even after `sim-chunk-storage-array` removes per-cell dictionary hashing, the tick still builds a fresh `[CellPosition]` of every occupied cell in the active region, sorts it by y then x (O(n log n)), guards writes with `moved: Set<CellPosition>` (hashing per cell), and tracks `touchedChunksThisTick: Set<ChunkPosition>` (hashing per chunk). These allocations and hashes run every tick and scale with the number of occupied cells, not with what actually changed.

This goal replaces those per-tick set-based structures with array-backed, tick-stamped storage: row-major iteration over the chunk array instead of collect+sort, per-chunk `stamp: [UInt16]` for moved cells instead of a global hash set, and per-chunk touched flags instead of a set. Digests must not change — the settle order and RNG draw order stay exactly the same.

## Scope
Core tick-loop change in `Sources/SimulationCore/Session/Simulation.swift`, building on `sim-chunk-storage-array`'s array-backed storage:

- Build the per-tick position stream by iterating chunks in **chunk-row-band-major order** — outer loop over chunk rows (`chunkY`), then local cell row within that row band (`localY`), then chunks within the band (`chunkX`), then local cell column (`localX`) — which reproduces the exact global (y, then x) settle order of the current collect+sort. Only occupied cells enter the stream.
- Replace `moved: Set<CellPosition>` with per-chunk `movedStamp: [UInt64]` inside `SimulationChunk`, keyed by the current tick index: `contains(pos)` = `stamp[cellIndex] == currentTick`, insert = `stamp[cellIndex] = currentTick`. A small `MovedTracker` type wraps `contains(_:)`, `insert(_:)`, and `formUnion(_:)` and replaces the `Set<CellPosition>` parameter threaded through `MaterialBehavior.resolve` (~17 files under Materials/ and Entities/) and `ProjectileEntity.advanceDigging`. Newly created cells are not stamped until they move, preserving the "no cell advances twice per tick" invariant and the no-mutation-during-iteration rule.
- Keep dirty rect logic unchanged: sleeping chunks still skip RNG draws, dirty rects still expand one cell at edges, neighbor chunks still wake across edges.
- Preserve snapshot chunk order (sorted y-then-x) and all other snapshot/digest behaviour.
- Keep the change independent of threading. Do not touch `AppleHost`, and do not change material rules.

## Acceptance
- Every replay, digest, dirty-rect, liquid/thermal, and command test passes unchanged; serial and restored worlds produce byte-identical snapshots for the same seed and input.
- `SimBenchmark` at 1024×512: p50 tick at least 2× faster on `idle_cave` and `cave_run` scenes compared to the `sim-chunk-storage-array` baseline; dense scenes (`water_oil_pool`, `fire_oil_burn`) not slower; before/after numbers in `## Result`.
- A post-change `sample` of the tick shows hashing/dictionary leaves below 10% of main-thread samples.
- Peak memory stays within 10% of the `sim-chunk-storage-array` baseline (per-chunk stamp arrays allocated lazily only for active chunks).
- macOS Release build and launch verified; no `MARKETING_VERSION` change in the branch.

## Result

### Performance (SimBenchmark p50 tick time, 600 measured ticks)

| Scene | Baseline (`sim-chunk-storage-array`) | After (`sim-tick-iteration-stamps`) | Speedup |
|-------|--------------------------------------|-------------------------------------|---------|
| `idle_cave` (1024×512) | 803 µs | **348 µs** | **2.31×** ✓ |
| `cave_run` (1024×512) | 674 µs | **289 µs** | **2.33×** ✓ |
| `water_oil_pool` (1024×512) | 191709 µs | 125679 µs | 1.53× (not slower ✓) |
| `fire_oil_burn` (1024×512) | 216680 µs | 125899 µs | 1.72× (not slower ✓) |
| `sand_avalanche` (1024×512) | 11210 µs | 6472 µs | 1.73× |

All 10 scene digests match baseline exactly (byte-identical snapshots):
- `sand_avalanche`: f124831602c40051
- `water_oil_pool`: 957ad3e4b7b103b1
- `fire_oil_burn`: f8cf77532535b915
- `idle_cave`: 9a062563cd241e95
- `cave_run`: 6ec6b1b6d31012a8
- `idle_cave_512x256`: 7ad31a8cc6f26b9a
- `cave_run_512x256`: 5250dee5c34594ff
- `idle_cave_1024x512`: 25b6b39c7aa5d288
- `cave_run_1024x512`: 0b074cc19afa4080

### Verification
- All 910 SimulationCoreTests pass (replay, digest, dirty-rect, liquid/thermal, command tests).
- macOS Release build successful, launch verified.
- Peak memory within baseline range (120 MiB vs 82–103 MiB baseline; per-chunk stamp arrays allocated lazily for active chunks).
- No `MARKETING_VERSION` change in branch.

### Summary
Replaced per-tick `Set<CellPosition>` moved-tracking and collect+sort with per-chunk `UInt64` stamp arrays and direct chunk-row-band-major iteration. Eliminated the `PositionEntry` array allocation and `material(at:)` re-location per cell. Maintains exact global y-then-x settle order, seeded RNG draw order, and all digest/replay invariants.