# Specification: Incremental SnapshotBundle Publication

**Goal**: `snapshot-incremental-4-bundle-publication`
**Status**: Draft for review
**Depends on**: `snapshot-incremental-3-incremental-snapshot` (merged)

---

## 1. Goal and Constraints

### Goal
Modify `SnapshotBundle.from()` to:
- Read `run.simulation.snapshot` (which already contains `IncrementalChunks` with `dirty` + `fullKeys`)
- Capture `run.incrementalSnapshot` before draining dirty/removed sets
- Call `run.takeDirtyChunks()` and `run.takeRemovedChunks()` to clear them after reading
- Pass the captured `IncrementalSnapshot` to the bundle

Modify `SimulationWorker.advanceRun()` to:
- Call `SnapshotBundle.from()` instead of `fromIncremental()`
- Remove separate snapshot reads and drain calls (handled by `from()`)

### Constraints
- **No new public API** — internal to worker thread
- `CaveRun` is a `struct`; `takeDirtyChunks()`/`takeRemovedChunks()` are `mutating`
- `SnapshotBundle` must remain `Sendable`
- `DoubleBuffer<SnapshotBundle>` write path unchanged
- Thread safety: `SimulationWorker` runs on simulation thread; `SnapshotBundle.from()` called on simulation thread; `DoubleBuffer.write()` uses `os_unfair_lock`; main thread reads front buffer

---

## 2. Current State Analysis

### SnapshotBundle.from() (current)
```swift
public static func from(
    _ run: CaveRun,
    wandController: WandController,
    tickTimeUs: UInt64,
    publishTimeUs: UInt64,
    totalSteps: UInt64,
    simulatedToWallRatio: Double,
    worldBounds: FixtureViewport.CellRange?,
    previousSnapshot: SimulationSnapshot?
) -> SnapshotBundle {
    // ... reads run.simulation.snapshot ...
    return SnapshotBundle(
        snapshot: run.simulation.snapshot,
        // ... other fields ...
        incrementalSnapshot: nil  // ← always nil
    )
}
```

### SimulationWorker.advanceRun() (current, lines 422-458)
```swift
let publishStartUs = nowUs()
let prevSnapshot = self.previousSnapshot
let fullSnapshot = run.simulation.snapshot          // populates COW cache
let incremental = run.incrementalSnapshot            // reuses cache for dirty chunks
self.previousSnapshot = fullSnapshot

// Drain dirty/removed sets AFTER both snapshots are built.
_ = run.takeDirtyChunks()
_ = run.takeRemovedChunks()

let bundle = SnapshotBundle.fromIncremental(
    run,
    wandController: wandController ?? WandController(),
    snapshot: fullSnapshot,
    incrementalSnapshot: incremental,
    tickTimeUs: tickTimeUs,
    publishTimeUs: nowUs() - publishStartUs,
    totalSteps: totalSteps,
    simulatedToWallRatio: scheduler.simulatedToWallRatio,
    worldBounds: worldBounds,
    previousSnapshot: prevSnapshot
)
doubleBuffer.write(bundle)
```

### CaveRun incremental API
```swift
public var incrementalSnapshot: IncrementalSnapshot {  // non-mutating
    simulation.incrementalSnapshot
}

public mutating func takeDirtyChunks() -> Set<ChunkPosition> {
    simulation.takeDirtyChunks()
}

public mutating func takeRemovedChunks() -> Set<ChunkPosition> {
    simulation.takeRemovedChunks()
}
```

### IncrementalSnapshot structure (from goal 3)
```swift
public struct IncrementalSnapshot: Sendable {
    public let dirty: [ChunkSnapshot]      // changed chunks, sorted by (chunkY, chunkX)
    public let removed: Set<ChunkPosition> // deallocated chunk positions
    public let allKeys: Set<ChunkPosition> // validity set of all active chunks
}
```

---

## 3. Required Changes

### 3.1 SnapshotBundle.swift

**Change `from()` signature** to take `inout run: CaveRun`:
```swift
public static func from(
    _ run: inout CaveRun,  // ← mutating
    wandController: WandController,
    tickTimeUs: UInt64,
    publishTimeUs: UInt64,
    totalSteps: UInt64,
    simulatedToWallRatio: Double,
    worldBounds: FixtureViewport.CellRange?,
    previousSnapshot: SimulationSnapshot?
) -> SnapshotBundle
```

**Implementation order inside `from()`**:
1. Read `let fullSnapshot = run.simulation.snapshot` (populates COW cache)
2. Read `let incremental = run.incrementalSnapshot` (captures dirty/removed/allKeys from cache)
3. Call `run.takeDirtyChunks()` (drains dirty set)
4. Call `run.takeRemovedChunks()` (drains removed set)
5. Build `renderFrame` using `fullSnapshot` and `previousSnapshot`
6. Return `SnapshotBundle` with `incrementalSnapshot: incremental`

**Update `empty` static property** to include `incrementalSnapshot: nil` (already done).

**Keep `fromIncremental()`** for backward compatibility / error path? Or remove if unused elsewhere. Currently only called from `SimulationWorker.advanceRun()` which will switch to `from()`.

### 3.2 SimulationWorker.swift

**In `advanceRun()` success path (around line 422-458)**:
- Remove separate `fullSnapshot` / `incremental` reads
- Remove separate `takeDirtyChunks()` / `takeRemovedChunks()` calls
- Call `SnapshotBundle.from(&run, ...)` with `inout run`
- Pass `previousSnapshot` as before

**In error path (around line 400-409)**:
- Change `SnapshotBundle.from(run, ...)` to `SnapshotBundle.from(&run, ...)`
- Since simulation didn't advance, `run.takeDirtyChunks()` will drain any stale dirty chunks (acceptable)

**Note**: `run` in `advanceRun()` is a `var` (local copy), so `inout` is valid.

---

## 4. Data Flow (After Changes)

```
SimulationWorker.advanceRun()
  └─► run.advance(...)  // mutates run
  └─► SnapshotBundle.from(&run, ...)
        ├─► fullSnapshot = run.simulation.snapshot
        │       └─► Simulation.snapshot → SimulationSnapshot(chunks: IncrementalChunks(dirty, fullKeys, ...))
        ├─► incremental = run.incrementalSnapshot
        │       └─► Simulation.incrementalSnapshot → IncrementalSnapshot(dirty, removed, allKeys)
        ├─► run.takeDirtyChunks()  // drains dirtySet
        ├─► run.takeRemovedChunks()  // drains removedChunksThisTick
        ├─► renderFrame = RenderFrameBuilder.make(snapshot: fullSnapshot, ...)
        └─► return SnapshotBundle(snapshot: fullSnapshot, incrementalSnapshot: incremental, ...)
  └─► doubleBuffer.write(bundle)
```

---

## 5. Contract Impact

### Unchanged
- `SnapshotBundle` struct fields (adds `incrementalSnapshot` which already exists)
- `DoubleBuffer<SnapshotBundle>` write/read path
- Main thread rendering pipeline (reads `bundle.incrementalSnapshot`)
- `SimulationSnapshot` and `IncrementalSnapshot` structs

### Changed
- `SnapshotBundle.from()` signature: `run: CaveRun` → `inout run: CaveRun`
- `SimulationWorker` calls `from()` instead of `fromIncremental()`
- Dirty/removed chunk draining moves inside `from()`

### No New Public API
All changes internal to `AppleHost` target.

---

## 6. Thread Safety

- `SimulationWorker` runs on dedicated simulation thread
- `SnapshotBundle.from()` called on simulation thread (with `inout run` local to that thread)
- `DoubleBuffer.write()` uses `os_unfair_lock` — minimal overhead
- Main thread reads front buffer via `DoubleBuffer.read()` — lock-free read
- `IncrementalSnapshot` is `Sendable` (value type with `Sendable` fields)
- No shared mutable state across threads

---

## 7. Test Strategy

### Unit Tests (Add to existing test files)
1. **Bundle round-trip preserves IncrementalChunks**: Worker writes bundle → main reads → verify `bundle.incrementalSnapshot?.dirty` and `allKeys` match expected
2. **Dirty chunk clearing**: After `from()` returns, subsequent `run.simulation.snapshot` should have empty `IncrementalChunks.dirty` (until next `advance()`)
3. **Removed chunk clearing**: Similar for `removed` set

### Integration Tests (SimBenchmark)
- Run `cave_run` benchmark in Release: verify publish P95 ≤ 2 ms
- Compare memory footprint vs baseline (should not increase)

### Existing Tests (Must Pass)
- `DirtyChunkTrackingTests` — verifies no dirty-chunk accumulation
- `IncrementalSnapshotTests` — verifies incremental snapshot content
- `SnapshotDigestTests` — verifies digest invariance
- Full test suite: `swift test -c release`

---

## 8. Performance Targets

| Metric | Target | Measurement |
|--------|--------|-------------|
| Publish P95 (Release `cave_run`) | ≤ 2 ms | `SimBenchmark` publish samples |
| Memory footprint | No increase vs baseline | `SimBenchmark` peakMemoryMiB |
| Test suite (release) | Pass | `swift test -c release` |

---

## 9. Risks and Rollback

| Risk | Likelihood | Detection | Rollback |
|------|------------|-----------|----------|
| `inout run` breaks other callers | Low (only 2 callers in SimulationWorker) | Build failure | Revert signature change |
| Forgetting to call `takeRemovedChunks()` | Medium | `DirtyChunkTrackingTests` may not catch removed chunks | Add explicit test |
| `incrementalSnapshot` read after drain | Medium | IncrementalSnapshotTests | Code review |
| Performance regression | Low (fewer allocations) | SimBenchmark | Profile, optimize if needed |
| Error path drains stale dirty chunks | Low (acceptable) | Manual test error scenario | N/A |

**Rollback procedure**: `git revert <commit>` on `AppleHost/SnapshotBundle.swift` and `AppleHost/SimulationWorker.swift`, run `swift test -c release`.

---

## 10. Acceptance Traceability

| AC | Criterion | Test Method | Status |
|----|-----------|-------------|--------|
| AC1 | `SnapshotBundle.from()` reads incremental snapshot | Code review + unit test | ⬜ |
| AC2 | `SnapshotBundle.from()` clears dirty/removed chunks | `DirtyChunkTrackingTests` + new test | ⬜ |
| AC3 | `SimulationWorker` calls `from()` (not `fromIncremental`) | Code review | ⬜ |
| AC4 | Publish P95 ≤ 2 ms Release `cave_run` | `SimBenchmark` publish samples | ⬜ |
| AC5 | Round-trip preserves `IncrementalChunks.dirty` and `fullKeys` | Unit test: worker write → main read | ⬜ |
| AC6 | `swift test -c release` passes | CI / local | ⬜ |
| AC7 | No dirty-chunk accumulation | `DirtyChunkTrackingTests` | ⬜ |
| AC8 | No memory footprint increase | `SimBenchmark` peakMemoryMiB | ⬜ |

---

## 11. Implementation Order

1. **Modify `SnapshotBundle.from()`** — change signature to `inout run`, read incremental, drain dirty/removed, pass to bundle
2. **Modify `SimulationWorker.advanceRun()`** — success path: call `from(&run, ...)`; error path: call `from(&run, ...)`; remove `fromIncremental` call and separate reads/drains
3. **Run `swift test -c release`** — verify all tests pass
4. **Run `SimBenchmark cave_run`** — verify publish P95 ≤ 2 ms
5. **Add missing unit tests** for round-trip and clearing
6. **Code review** — `noirpx-reviewer`
7. **Integration** — `scripts/merge-goal.sh` (version bump handled there)

---

## 12. Files to Modify

| File | Change Type |
|------|-------------|
| `AppleHost/SnapshotBundle.swift` | Signature + implementation of `from()`; possibly remove `fromIncremental()` if unused |
| `AppleHost/SimulationWorker.swift` | Call `from()` instead of `fromIncremental()`; remove separate snapshot reads and drain calls |
| `Tests/` (add) | Unit tests for bundle round-trip and chunk clearing |