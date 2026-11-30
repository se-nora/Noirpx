# Architecture Spec: Copy-on-Write ChunkSnapshot Storage

## 1. Contracts (Public Interfaces That Must Not Change)

- `ChunkSnapshot`: remains `public struct ChunkSnapshot: Equatable, Sendable`
  - `position: ChunkPosition` — unchanged
  - `cells: [Material]` — **read-only accessor**, returns logical array (COW internally)
  - `thermalStates: [ThermalCellState]` — **read-only accessor**, returns logical array (COW internally)
  - `init(position:cells:thermalStates:)` — takes arrays, wraps in COW buffers
- `SimulationSnapshot`: unchanged
  - `chunks: [ChunkSnapshot]` — array of value-type chunks
  - `digest: UInt64` — FNV-1a over full logical world; **must produce identical bytes** for identical worlds
- `Simulation`: internal changes only
  - `snapshot` computed property — returns `SimulationSnapshot` with COW-aware chunk creation
  - `takeDirtyChunks()` — unchanged contract; used to identify which chunks need fresh buffers
- `SaveCodec`, `SimulationSnapshot.digestVersion` — **no changes**

## 2. Data Flow

```
Simulation.advance() → mutates SimulationChunk.cells/thermalStates (COWArray)
    → marks chunks dirty via markDirty()/dirtyChunks set
Simulation.snapshot (computed property):
    → takeDirtyChunks() returns Set<ChunkPosition> of dirty chunks
    → for each chunk:
        - if dirty: create new COWArray buffers (copy-on-write: unique copy)
        - if clean: reuse existing COWArray buffers (shared reference)
    → ChunkSnapshot.init wraps COWArrays
    → SimulationSnapshot(chunks: [...]) — digest computed over logical arrays
```

## 3. File Impact

### `Sources/SimulationCore/World/ChunkSnapshot.swift`
- Add `COWArray<Element>` generic wrapper (class-backed buffer + `isKnownUniquelyReferenced`)
- Replace `cells: [Material]` → `private let _cells: COWArray<Material>`
- Replace `thermalStates: [ThermalCellState]` → `private let _thermalStates: COWArray<ThermalCellState>`
- Public `var cells: [Material] { _cells.storage }` (read-only accessor)
- Public `var thermalStates: [ThermalCellState] { _thermalStates.storage }` (read-only accessor)
- `init(position:cells:thermalStates:)` wraps input arrays in `COWArray`
- `Equatable` compares logical arrays (element-wise)
- `Sendable` conformance retained (COWArray is Sendable)

### `Sources/SimulationCore/Session/Simulation.swift`
- `SimulationChunk.cells: [Material]` → `COWArray<Material>`
- `SimulationChunk.thermalStates: [ThermalCellState]` → `COWArray<ThermalCellState>`
- `set()` / `setThermalState()`: ensure unique buffer before mutation via `cow.ensureUnique()`
- `snapshot` property (line 212): use `takeDirtyChunks()` to decide share vs copy
- Restoring initializer (line 165): wrap restored arrays in COWArray

### New: `Sources/SimulationCore/World/COWArray.swift` (or inline in ChunkSnapshot.swift)
- Generic `struct COWArray<Element>: Equatable, Sendable`
- Private `class Buffer { var elements: [Element] }`
- `var storage: [Element] { buffer.elements }` (read-only)
- `mutating func ensureUnique() { if !isKnownUniquelyReferenced(&buffer) { buffer = Buffer(elements: buffer.elements) } }`
- `init(_ elements: [Element])` — wraps array

### `Tests/SimulationCoreTests/CopyOnWriteChunkSnapshotTests.swift`
- Test: two snapshots no changes → buffers identical (`===`)
- Test: one cell change → only that chunk's buffer new instance
- Test: concurrent reads → no crashes, data consistent

## 4. COWArray Design

```swift
final class Buffer<Element> {
    var elements: [Element]
    init(_ elements: [Element]) { self.elements = elements }
}

struct COWArray<Element>: Equatable, Sendable {
    private var buffer: Buffer<Element>
    
    init(_ elements: [Element]) {
        self.buffer = Buffer(elements)
    }
    
    var storage: [Element] { buffer.elements }
    
    mutating func ensureUnique() {
        if !isKnownUniquelyReferenced(&buffer) {
            buffer = Buffer(buffer.elements)
        }
    }
    
    // Equatable: compare elements
    static func == (lhs: COWArray, rhs: COWArray) -> Bool {
        lhs.buffer.elements == rhs.buffer.elements
    }
}
```

**Thread Safety**: `isKnownUniquelyReferenced` is thread-safe for class references. Mutation only on simulation thread; reads are immutable (Sendable). Concurrent reads of shared buffer are safe.

## 5. SimulationChunk Migration

```swift
private final class SimulationChunk {
    var cells = COWArray<Material>([Material](repeating: .empty, count: SimulationGrid.cellCount))
    var thermalStates = COWArray<ThermalCellState>([ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount))
    // ... rest unchanged
}
```

In `set()` / `setThermalState()`:
```swift
c.ensureUniqueCells()  // or c.cells.ensureUnique()
c.cells.buffer.elements[index] = material
```

## 6. Snapshot Creation Logic (in `Simulation.snapshot`)

```swift
var published: [ChunkSnapshot] = []
let dirty = takeDirtyChunks()  // Set<ChunkPosition>

// In-rect chunks
for (slot, chunk) in chunks.enumerated() where chunk != nil {
    let position = ChunkPosition(...)
    let isDirty = dirty.contains(position)
    
    let cells = isDirty ? chunk!.cells.copy() : chunk!.cells  // copy() forces unique
    let thermal = isDirty ? chunk!.thermalStates.copy() : chunk!.thermalStates
    
    published.append(ChunkSnapshot(position: position, cells: cells.storage, thermalStates: thermal.storage))
}

// Overflow chunks - similar logic
```

**Key**: `copy()` method on COWArray returns a new COWArray with unique buffer. Clean chunks share the same buffer reference.

## 7. Thread Safety & Sendable

- `COWArray<Element>: Sendable` because `Buffer<Element>` is a class with `var elements: [Element]` — but since mutation only happens on simulation thread via `ensureUnique()`, and reads are immutable, this is safe.
- `ChunkSnapshot: Sendable` — holds COWArrays which are Sendable
- `SimulationSnapshot: Sendable` — unchanged

## 8. Determinism & Digest Invariance Proof

- `SimulationSnapshot.digest` hashes `chunk.cells` and `chunk.thermalStates` via public accessors
- Accessors return `buffer.elements` — the **logical array contents**
- COW only affects **buffer identity**, not **element values**
- Two identical worlds → same element sequences → same FNV-1a hash
- `ChunkSnapshot.Equatable` compares element-wise → unchanged

## 9. Test Plan

### New: `CopyOnWriteChunkSnapshotTests.swift`
```swift
func testCOWBuffersSharedWhenClean() {
    var sim = Simulation(seed: 42)
    try? sim.advance()  // tick 1
    let snap1 = sim.snapshot
    try? sim.advance()  // tick 2 - no commands, no changes
    let snap2 = sim.snapshot
    // Same chunk buffers
    XCTAssertTrue(snap1.chunks[0].cells.buffer === snap2.chunks[0].cells.buffer)
}

func testCOWBufferUniqueWhenDirty() {
    var sim = Simulation(seed: 42)
    try sim.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: 10, y: 10), material: .sand))
    try? sim.advance()
    let snap1 = sim.snapshot
    try sim.enqueue(SimulationCommand(tick: 2, position: CellPosition(x: 11, y: 10), material: .water))
    try? sim.advance()
    let snap2 = sim.snapshot
    // Dirty chunk has new buffer
    XCTAssertFalse(snap1.chunks[0].cells.buffer === snap2.chunks[0].cells.buffer)
}

func testConcurrentReadsSafe() {
    // Spawn multiple threads reading same snapshot
    // Verify no crashes, data consistent
}
```

### Existing Tests (must pass)
- `DeterministicReplayTests.testSimulationSnapshotDigestEquality`
- `DirtyChunkTrackingTests.testDigestUnchangedByTracking`
- All `SnapshotDigestTests`
- All simulation tests

## 10. Risks & Mitigations

| Risk | Mitigation |
|------|------------|
| Digest changes | Verify `SnapshotDigestTests` + new COW tests; digest hashes logical arrays only |
| COW overhead > copy for 5% dirty | Profile; if needed, tune threshold or use `ManagedBuffer` |
| `isKnownUniquelyReferenced` false positive | Only called on simulation thread; single-writer guarantee |
| Sendable violation | Buffer is class; mutation only via `ensureUnique()` on sim thread; reads are immutable |
| Memory not reduced | Instruments Allocations profile; compare allocation count vs baseline |

---

**Status**: Ready for Architect Review