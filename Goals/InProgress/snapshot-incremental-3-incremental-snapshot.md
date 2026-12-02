---
id: snapshot-incremental-3-incremental-snapshot
title: Incremental SimulationSnapshot format
status: inprogress
priority: 12
track: infra
depends: [snapshot-incremental-1-dirty-tracking, snapshot-incremental-2-cow-chunks]
blocked-by: []
areas: [sim-engine]
---

## Why

`SimulationSnapshot.chunks` is currently `[ChunkSnapshot]` (full array). With COW chunks (SG-2) and dirty tracking (SG-1), we can change the snapshot format to carry only dirty chunks plus a set of all valid chunk keys for renderer validity and digest computation.

## Scope

**Files modified:**
- `Sources/SimulationCore/Session/SimulationSnapshot.swift`
  - Change `public let chunks: [ChunkSnapshot]` to:
    ```swift
    public struct IncrementalChunks: Sendable {
        public let dirty: [ChunkSnapshot]
        public let fullKeys: Set<ChunkPosition>
        public let allCount: Int
    }
    public let chunks: IncrementalChunks
    ```
  - Add computed property `public var fullChunks: [ChunkSnapshot]` that materializes all chunks by iterating `fullKeys` in sorted order and fetching each chunk (shared or new) — for `SaveCodec` and tests
  - Update `digest` to iterate `chunks.fullKeys` in sorted order (chunkY, chunkX), fetch each chunk via internal lookup, hash cells/thermal — identical to old array iteration
  - Update `init` to accept `IncrementalChunks`
  - Add `public func chunk(at position: ChunkPosition) -> ChunkSnapshot?` for O(1) lookup (used by `WorldMap`, `FixturePixels`)

- `Sources/SimulationCore/Session/Simulation.swift`
  - In `simulation.snapshot` property (line 206):
    - Call `takeDirtyChunks()` to get dirty set
    - Build `dirty: [ChunkSnapshot]` from dirty chunks (using COW — new buffers only for dirty)
    - Build `fullKeys: Set<ChunkPosition>` from all live chunks (in-rect + overflow)
    - `allCount = fullKeys.count`
    - Return `SimulationSnapshot(..., chunks: IncrementalChunks(dirty: dirty, fullKeys: fullKeys, allCount: allCount))`
  - Prune any stale state

- `Sources/SimulationCore/Session/SaveCodec.swift` (if exists) or wherever `encodedCaveRun` uses `snapshot.chunks`
  - Change to use `snapshot.fullChunks` (computed property) — zero-copy for shared chunks

**Thread safety:** `IncrementalChunks` is `Sendable`. `fullChunks` computed property creates new array each call — acceptable for save path (cold). Digest iteration uses sorted `fullKeys` — deterministic order.

**Digest invariance:** Critical — `digest` must produce identical hash for identical world state. Implementation iterates `fullKeys` in canonical sort order, fetches each chunk, hashes cells/thermal. Verified by `SnapshotDigestTests.testDigestInvariance`.

**No save format change:** `SaveCodec` still encodes full chunks via `fullChunks`. Save format unchanged.

## Acceptance

- `SimulationSnapshot.digest` identical to full-copy baseline for same world state
- `SnapshotDigestTests.testDigestInvariance` passes (incremental vs full-copy digest equality)
- `SaveCodec` round-trip works — save/load produces identical simulation state
- `SimulationSnapshot.chunk(at:)` returns correct chunk for any valid position
- `FixturePixels.rasterize` and `WorldMap.update` can use `chunk(at:)` for O(1) lookup
- No public API break — `SimulationSnapshot` init still public for tests, `chunks` property type changed but internal consumers updated in SG-4/5

## Result

**Delivered** in commit 590cd32 (branch agent/snapshot-incremental-3-incremental-snapshot).

**Changes:**
- `SimulationSnapshot.chunks` changed from `[ChunkSnapshot]` to `IncrementalChunks(dirty: [ChunkSnapshot], fullKeys: Set<ChunkPosition>, allCount: Int, all: [ChunkPosition: ChunkSnapshot])`
- Added `IncrementalChunks.fullChunks` computed property — materializes all live chunks in canonical (chunkY, chunkX) order; zero-copy for shared COW chunks, fresh for dirty
- Added `SimulationSnapshot.chunk(at:)` — O(1) chunk lookup for renderers (`WorldMap`, `FixturePixels`)
- `SimulationSnapshot.digest` iterates sorted `fullKeys` — identical hash to full-copy baseline for same world state
- `Simulation.snapshot` builds `IncrementalChunks` from dirty tracking + full valid keys
- `SaveCodec` uses `snapshot.fullChunks` — no save format change
- 26 files migrated across SimulationCore, GamePresentation, AppleHost, SimBenchmark, Tests

**Verification:**
- Build: `swift build --build-tests` ✅
- `SnapshotDigestTests`: 3/3 pass (digest invariance across incremental/full)
- `SaveCodecTests`: 26/26 pass (round-trip integrity)
- `SaveFormatValidationTests`: 9/9 pass
- `SaveResumeTests`: 4/4 pass (60-tick resume, terminal runs)
- `IncrementalSnapshotTests`: all pass (dirty sort, dealloc tracking, deterministic sequence)
- `LiquidDensityTests`: 9/9 pass (uses `fullChunks`/`chunk(at:)`)
- All 45 SimulationCore tests pass, 0 failures

**No MARKETING_VERSION or project.pbxproj version changes in branch** — merge-goal.sh handles version bump on main.