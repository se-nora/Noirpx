---
id: sim-chunk-storage-array
title: Replace hashed chunk storage with array-indexed chunks in the tick loop
status: todo
priority: 7
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
group: frame-budget
---

## Why
`Simulation` stores worlds as `chunks: [ChunkPosition: SimulationChunk]`, where each value holds two arrays and several counters, and every cell read or write hashes a `ChunkPosition`, goes through `Dictionary.subscript.modify`, and retains/releases the stored arrays. The tick also builds a fresh `[CellPosition]` of every occupied cell in the active region, sorts it by y then x, and guards writes with `moved: Set<CellPosition>`.

In a 5 s Release sample of build 0.76.4, roughly half of the main thread's active samples were Swift hashing (`Hasher._finalize`, `Hasher._combine`, `Hasher.init`, `__RawDictionaryStorage.find`, `Set._Variant.insert`), and `Simulation.set(_:at:thermal:)` showed `SimulationChunk` copy/retain traffic on every write. That hashing is the largest single cost inside the 26.6 ms p50 tick measured at the shipped viewport, and it is why more cores would not help today: one thread spends its time hashing instead of simulating.

## Scope
Core storage and iteration change in `Sources/SimulationCore`:

- Store chunks in a flat array indexed by chunk coordinates inside the bounded world (the same bounded-world assumption `coordinateBounds` already makes), with a presence/occupancy marker instead of a dictionary key. Use an offset-based index: `index = (chunk.x - minChunkX) * width + (chunk.y - minChunkY)` where `minChunkX/Y` and `width/height` cover the generated world bounds (Cave Run: 256×128 cells → 8 chunks; max generation clamp: 1024×1024 → 256 chunks). Chunks outside this region are not created; the bounded-world invariant ensures they cannot be addressed.
- Provide chunk lookup helpers used by `material(at:)`, `set`, `thermalUnchecked`, `markDirty`, and the snapshot builder, so no hot-path call hashes a position. Chunk lookup becomes a bounds check + array index.
- Replace the per-tick collected-and-sorted position list with deterministic row-major (y then x) iteration over the same occupied cells in the same order, by iterating chunks in row-major order and within each chunk scanning cells row-major.
- Replace `Set<CellPosition> moved` with a per-tick grid or chunk-local stamp that answers the same queries without hashing. A chunk-local `stamp: [UInt16]` array (one per cell, cleared at tick start) matches the tick index and avoids a global hash set.
- Preserve the exact settle order, RNG draw order, dirty-rect behaviour, and snapshot layout; digests must not change.
- Keep the change independent of threading. Do not touch `AppleHost`, and do not change material rules.

## Acceptance
- Every replay, digest, dirty-rect, and liquid/thermal test passes unchanged; serial and restored worlds produce byte-identical snapshots for the same seed and input.
- `SimBenchmark` at 1024×512: p50 tick at least 2× faster on the idle cave and cave-run scenes, dense scenes (`water_oil_pool`, `fire_oil_burn`) not slower; before/after numbers in `## Result`.
- Peak memory stays within 10% of the current baseline, and world creation time does not regress by more than 10%.
- A post-change `sample` of the tick shows hashing/dictionary leaves below 10% of main-thread samples.
- macOS Release build and launch verified; no `MARKETING_VERSION` change in the branch.