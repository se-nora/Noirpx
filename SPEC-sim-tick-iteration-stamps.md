# Technical Spec: sim-tick-iteration-stamps

## Overview
Replace per-tick `Set<CellPosition>` moved-tracking and collect+sort position collection with per-chunk `UInt64` stamp arrays and direct row-major chunk-band iteration. Settle order (global y-then-x), RNG draw order, and digest output are unchanged.

## Contracts

### SimulationChunk (Simulation.swift)
Add:
```swift
/// Per-cell moved stamp for the current tick. Lazily allocated on first write.
/// stamp[cellIndex] == currentTick means the cell was moved this tick.
var movedStamp: [UInt64]? = nil
```

### MovedTracker (new type, in Simulation.swift)
Reference type wrapping `contains(_:)`, `insert(_:)`, `formUnion(_:)`. Created in `Simulation.advance()` with closures that operate on per-chunk stamp arrays. Passed to `MaterialBehavior.resolve` and `ProjectileEntity.advanceDigging` in place of `Set<CellPosition>`.

```swift
final class MovedTracker {
    private let containsCheck: (CellPosition) -> Bool
    private let insertCell: (CellPosition) -> Void
    init(containsCheck: @escaping (CellPosition) -> Bool,
         insertCell: @escaping (CellPosition) -> Void)
    func contains(_ position: CellPosition) -> Bool
    func insert(_ position: CellPosition)
    func formUnion<S: Sequence>(_ positions: S) where S.Element == CellPosition
}
```

Closures are created in `Simulation.advance()` where `SimulationChunk` (private nested class) is accessible:
- `containsCheck`: looks up chunk, reads `movedStamp?[index] == currentTick`
- `insertCell`: looks up chunk, lazily allocates `movedStamp`, sets `stamp[index] = currentTick`

### MaterialBehavior.resolve signature
Change `moved: Set<CellPosition>` to `moved: MovedTracker` in:
- `MaterialBehavior.resolve` static dispatch (line 156)
- `MaterialBehavior.resolve` instance default (line 248)
- All behavior overrides: BloodBehavior, FireBehavior, GunpowderBehavior, IceBehavior, MagicLiquidBehavior, MovingBehavior, OilBehavior, SlimeBehavior, LavaBehavior, SteamBehavior, AcidBehavior, FlammableBehavior (receiveHeat uses `moved: Set<CellPosition>, action: inout MaterialAction` — change `moved` param type)

### ProjectileEntity.advanceDigging
Change `moved: inout Set<CellPosition>` to `moved: MovedTracker`. Replace `moved.formUnion(dugCells)` with `tracker.formUnion(dugCells)`.

### Simulation.advanceProjectiles / advanceDebris
Change `moved: inout Set<CellPosition>` to `moved: MovedTracker`. Replace `moved.insert(...)` / `moved.formUnion(...)` with tracker calls.

### ResidentSimulation.advance
Create a `MovedTracker` backed by its local `Set<CellPosition>` (closures wrapping Set insert/contains). Pass to `MaterialBehavior.resolve`.

## Data Flow

### Position stream (row-band-major order)
Replace collect+sort with direct iteration:

```
for chunkY in minChunkY...maxChunkY:          // outer: chunk row
  let chunksAtRow = active chunks at chunkY, sorted by chunkX
  for localY in 0..<64:                        // row band within chunk row
    for chunk in chunksAtRow:                  // chunks within band (by chunkX)
      for localX in 0..<64:                    // cells within chunk
        if cell occupied and !tracker.contains(pos):
          process cell
```

This yields exact global (y, then x) order because:
- Global y = chunkY * 64 + localY increases monotonically
- Within same global y, chunkX increases → global x = chunkX * 64 + localX increases monotonically

Handles:
- Acting chunks (full 64×64 scan) vs dirty-rect chunks (rect scan only) vs sleeping (skip)
- In-rect chunks (flat array) + overflow chunks (dictionary), merged by chunkY/chunkX sort
- Negative coordinates (SimulationGrid.locate handles signed division)

### Moved tracking
- `tracker.contains(position)` → `movedStamp[index] == currentTick`
- `tracker.insert(position)` → allocate stamp array if nil, `stamp[index] = currentTick`
- Newly created cells not stamped until moved (invariant: no cell advances twice per tick)
- Stamps use `nextTick` (in-progress tick); end-of-tick sleep check compares `lastTouchedTick == tick` (unchanged)

## File Impact

| File | Change |
|------|--------|
| Sources/SimulationCore/Session/Simulation.swift | Add `movedStamp` to SimulationChunk; add `MovedTracker` class; rewrite position collection in advance(); change advanceProjectiles/advanceDebris `moved` param |
| Sources/SimulationCore/Materials/MaterialBehavior.swift | Change `moved` param type in static dispatch + default resolve |
| Sources/SimulationCore/Materials/BloodBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/FireBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/GunpowderBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/IceBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/MagicLiquidBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/MovingBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/OilBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/SlimeBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/LavaBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/SteamBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/AcidBehavior.swift | Change `moved` param type |
| Sources/SimulationCore/Materials/FlammableBehavior.swift | Change `moved` param type in receiveHeat |
| Sources/SimulationCore/Entities/ProjectileEntity.swift | Change `moved` param type in advanceDigging |
| Sources/SimulationCore/Session/ResidentSimulation.swift | Wrap local Set in MovedTracker closures |

## Risks
1. **Determinism at chunk edges**: Row-band iteration must exactly match collect+sort at negative coordinates and partial chunks. Mitigation: chunkY → localY → chunkX → localX order is mathematically equivalent to global y-then-x sort.
2. **`MovedTracker` semantic parity**: `formUnion` order and no-mutation-during-invariant must match Set behavior. Since behaviors only READ from `moved` (via `contains`) and write via `action.moved` arrays (unioned at call site), shared mutable state via class references is safe.
3. **`moved.union(reaction.moved)` pattern**: OilBehavior creates a unioned set for sub-resolve. With shared tracker, `formUnion(reaction.moved)` before sub-call marks cells globally — safe because end state is identical.
4. **Stamp overflow**: UInt64 won't wrap in any realistic test scenario.
5. **Snapshot isolation**: Tick iteration order must not leak into snapshot chunk order (snapshot sorts independently, unchanged).

## Verification
- Unit test: row-band iteration produces identical sequence to collect+sort for random chunk configurations
- Replay/digest tests: all existing tests pass unchanged
- SimBenchmark: p50 tick ≥ 2× faster on idle_cave/cave_run; dense scenes not slower
- macOS Release build and launch

## Open Questions
- None. Dependency sim-chunk-storage-array already merged.