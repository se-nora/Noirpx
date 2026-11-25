---
id: sim-chunk-storage-array
title: Replace hashed chunk storage with array-indexed chunks (storage only)
status: inprogress
priority: 7
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
group: frame-budget
---

## Why
`Simulation` stores worlds as `chunks: [ChunkPosition: SimulationChunk]`, where each value holds two arrays and several counters, and every cell read or write hashes a `ChunkPosition`, goes through `Dictionary.subscript.modify`, and retains/releases the stored arrays. In a 5 s Release sample of build 0.76.4, roughly half of the main thread's active samples were Swift hashing (`Hasher._finalize`, `Hasher._combine`, `Hasher.init`, `__RawDictionaryStorage.find`, `Set._Variant.insert`), and `Simulation.set(_:at:thermal:)` showed `SimulationChunk` copy/retain traffic on every write. That hashing is the largest single cost inside the 26.6 ms p50 tick measured at the shipped viewport.

This goal replaces the dictionary with a bounded flat array indexed by chunk coordinates inside the declared world rect (matching the 1024×1024 generation clamp = 16×16 = 256 chunk slots), plus a small overflow dictionary for any out-of-rect writes. The tick algorithm (collect+sort positions, `moved`/`touched` Sets) stays exactly the same. Digests must not change.

## Scope
Core storage change in `Sources/SimulationCore/Session/Simulation.swift`:

- Add a `worldRect: ChunkRegion` parameter to `Simulation.init(seed:worldRect:)` and the restoring initializer. Default covers the 1024×1024 generation clamp centered at origin: `ChunkRegion(x: -8...7, y: -8...7)` (16×16 = 256 chunk slots). This rectangle covers every world the generators can produce; anything outside falls back to the overflow dictionary, so no public contract changes.
- Store chunks in a flat array `chunks: [SimulationChunk?]` of size `worldRect.chunkCount`, indexed by `slot = (chunk.y - worldRect.y.lowerBound) * worldRect.width + (chunk.x - worldRect.x.lowerBound)`. Allocate chunks lazily; `nil` means absent. When `occupiedCount` reaches 0, set the slot to `nil` (replacing dictionary removal).
- Provide chunk lookup helpers used by `material(at:)`, `set`, `thermalUnchecked`, `markDirty`, and the snapshot builder, so no hot-path call hashes a position. Lookup = bounds check + array index.
- Keep an `overflowChunks: [ChunkPosition: SimulationChunk] = [:]` for any write whose chunk coordinate falls outside `worldRect` (cold path; zero hot-path cost). The ±1,000,000 contract from `core-grid-commands.md` is preserved.
- Update the restoring initializer (`init(seed:tick:randomState:chunks:commands:)`) to convert the incoming dictionary into the array + overflow representation. Save format is unchanged; `SaveCodec` decode → dictionary → restoring init converts internally.
- Convert `touchedChunksThisTick: Set<ChunkPosition>` to a per-chunk `lastTouchedTick: UInt64` stamp inside `SimulationChunk` (set = current tick, check = equals current tick). This is a local change within `Simulation.swift` and does not touch materials.
- **Keep the per-tick collect+sort of `positions` and `moved: Set<CellPosition>` exactly as-is.** Those are addressed by the follow-up goal `sim-tick-iteration-stamps`.
- Preserve exact settle order, RNG draw order, dirty-rect behaviour, and snapshot layout; digests must not change.
- Snapshot chunk order: the builder still emits chunks sorted y-then-x (global) to match `ChunkSnapshot` contract. The array's iteration order is row-major within `worldRect`; the snapshot collects and sorts.
- Keep the change independent of threading. Do not touch `AppleHost`, and do not change material rules.

## Acceptance
- Every replay, digest, dirty-rect, and liquid/thermal test passes unchanged; serial and restored worlds produce byte-identical snapshots for the same seed and input.
- Peak memory stays within 10% of the current baseline, and world creation time does not regress by more than 10%.
- `SimBenchmark` at 1024×512 runs without regression (baseline numbers recorded in `## Result`); performance claim is deferred to the follow-up tick-loop goal.
- macOS Release build and launch verified; no `MARKETING_VERSION` change in the branch.