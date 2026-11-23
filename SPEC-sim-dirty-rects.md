# Architecture spec: sim-dirty-rects (Sleep idle chunks with dirty rectangles)

## Overview

`Simulation.advance(activeChunks:)` currently snapshots and sorts every occupied cell in every allocated chunk of the active region on every tick, even when nothing moves. The idle_cave scene pays full-area cost at rest. This spec adds a per-chunk dirty rectangle (cells that changed or may change next tick, expanded by one cell) so `advance()` can skip chunks and rows that are provably inert. Digest, RNG consumption, update order (global y-then-x), and material rules stay bit-identical.

The core determinism contract: the FNV-1a digest includes the SplitMix64 RNG state, and every processed sand/water/oil cell consumes one direction draw even when blocked. A skipped chunk must therefore contain no cell that would draw or mutate. The dirty rect is conservative (change-driven +1 expansion), and commands always wake their chunk unconditionally, so skipped chunks are provably inert and no draws are dropped.

## Data model changes

### SimulationChunk (Simulation.swift, internal struct)

Add one field to `SimulationChunk`:

```swift
var dirtyRect: ChunkRect? = nil   // nil = clean/asleep; non-nil = dirty bounding rect in local cell coords
```

`ChunkRect` is a small internal value type:

```swift
private struct ChunkRect {
    var minX: Int, maxX: Int   // inclusive local cell x range [0, 63]
    var minY: Int, maxY: Int   // inclusive local cell y range [0, 63]
}
```

When `dirtyRect == nil`, the chunk is "asleep" — `advance()` skips collecting/processing its occupied cells. When non-nil, only rows within `[minY...maxY]` are scanned, and only cells within `[minX...maxX]` on those rows are considered dirty candidates.

Dirty rect semantics:
- `set()` writes the changed cell's local coords expanded by one cell (clamped to chunk bounds) into the chunk's dirty rect, creating it if nil.
- Thermal writes that actually change state mark the cell dirty the same way; no-op thermal writes do not.
- Explosions, projectiles, debris, and footprint writes mark each affected cell dirty.
- At the end of each tick, `advance()` resets every chunk's `dirtyRect` to nil (sleep) unless the chunk was woken by a command this tick (commands always keep their chunk awake for the next tick — see Wake Logic).

### Dirty rect expansion helper (Simulation.swift)

```swift
private mutating func markDirty(at position: CellPosition) {
    let (chunk, index) = SimulationGrid.locate(position)
    let localX = index % Self.chunkWidth
    let localY = index / Self.chunkWidth
    var rect = chunks[chunk]?.dirtyRect ?? ChunkRect(
        minX: localX, maxX: localX, minY: localY, maxY: localY)
    rect.minX = min(rect.minX, localX - 1)
    rect.maxX = max(rect.maxX, localX + 1)
    rect.minY = min(rect.minY, localY - 1)
    rect.maxY = max(rect.maxY, localY + 1)
    rect.minX = max(rect.minX, 0)
    rect.maxX = min(rect.maxX, Self.chunkWidth - 1)
    rect.minY = max(rect.minY, 0)
    rect.maxY = min(rect.maxY, Self.chunkWidth - 1)
    chunks[chunk]?.dirtyRect = rect
}
```

No per-tick allocation: `dirtyRect` is stored on the existing `SimulationChunk` (already heap-allocated per chunk), and expansion is O(1) integer math.

## Hot-loop skip logic

In `advance(activeChunks:)`, replace the occupied-cell snapshot loop (lines 138-152) with dirty-rect-aware collection:

```swift
var positions: [CellPosition] = []
positions.reserveCapacity(chunks.reduce(0) { $0 + $1.value.occupiedCount })
for (chunk, contents) in chunks where activeChunks?.contains(chunk) ?? true {
    guard let rect = contents.dirtyRect else { continue } // asleep — skip entire chunk
    for y in rect.minY...rect.maxY {
        let rowBase = y * Self.chunkWidth
        for x in rect.minX...rect.maxX {
            let index = rowBase + x
            guard contents.cells[index] != .empty else { continue }
            positions.append(CellPosition(
                x: chunk.x * Self.chunkWidth + x,
                y: chunk.y * Self.chunkWidth + y
            ))
        }
    }
}
positions.sort { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }
```

The `moved` set and all downstream passes (explosions, projectiles, debris) are unchanged — they operate on `positions`/`moved` exactly as before. A skipped chunk draws no RNG and consumes no SplitMix64 draws, which is correct because it is provably inert.

At the end of `advance()` (after `tick = nextTick`), reset dirty rects for chunks that did not receive a command this tick:

```swift
for (chunk, contents) in chunks {
    if !commandedChunks.contains(chunk) {
        contents.dirtyRect = nil
    }
}
```

where `commandedChunks` is the set of chunk positions touched by `tickCommands` (collected during command application). Chunks woken by a command stay dirty for the next tick so the command's effects (falling sand, spreading liquid, etc.) are simulated.

Important: `commandedChunks` wake means a command into a sleeping chunk wakes it for the *next* tick. The command itself applies unconditionally (existing behavior). This preserves the "command-induced wake" acceptance test.

## Wake-on-write (set / command)

`set(_:at:thermal:)` calls `markDirty(at: position)` after every material change (including `.empty` writes — digging/removal marks dirty too). It is called for:
- enqueued commands (tick 1 init and gameplay commands)
- material behavior writes (moves, conversions)
- thermal writes that change state

`set()` is the single mutation funnel, so one `markDirty` call site covers all rule-driven writes. Command application iterates `tickCommands` and calls `set()` per command; each `set()` records its chunk in `commandedChunks` and marks dirty. Commands always wake unconditionally regardless of rect state.

## Wake-on-edge-change

When `markDirty` expands a rect to touch a chunk edge (minX==0, maxX==63, minY==0, or maxY==63), the neighboring chunk across that edge is also marked dirty (woken) so boundary-crossing activity (a sand grain falling into the neighbor below, heat passing diagonally into a neighbor) is simulated next tick.

Edge wake is implemented by calling `markDirty` on the edge-adjacent cell in the neighbor chunk (e.g., if a cell at local x==63 moves right, also `markDirty` at local x==0 of chunk (chunk.x+1, chunk.y)). Since `markDirty` clamps to chunk bounds and creates the chunk if needed, this is safe. Neighbor chunks created solely for wake are allocated lazily (same as `set()` already does) and removed if they stay empty.

Bounding the wake margin: a one-cell expansion covers the 8-neighborhood used by heat transfer and most movement. Liquid column displacement can search upward without bound, but that movement originates from a dirty cell and propagates cell-by-cell each tick, so the +1 rect expansion re-covers it each tick as long as the source stays dirty. A column that keeps moving stays dirty (each move writes a new cell). This is conservative and correct without changing results.

## Negative-coordinate handling

`SimulationGrid.locate()` already uses floor division (negative remainder → quotient-1, remainder+chunkSize), so `markDirty` and `advance()` collection work identically for negative chunk coordinates. The dirty rect local ranges are always clamped to `[0, 63]` so negative world cells map to valid local indices. No special-case arithmetic is needed; the negative-coordinate test pins floor division at x<0/y<0.

## Determinism / digest impact

- Digest algorithm unchanged (v14, `SimulationSnapshot.digest`). Dirty rect is transient, not serialized.
- RNG draws: skipped chunks contribute no occupied cells to `positions`, so no `MaterialBehavior.destinations` direction draws are consumed for them. Since skipped chunks are provably inert (no changes this tick, no commands targeting them), they would not have mutated or drawn anyway. Digest unchanged.
- Update order: positions are still sorted global y-then-x after collection, so the settle cascade and moved-set semantics are identical.
- `activeChunks` interplay: frozen chunks outside the active region are untouched (the `where activeChunks?.contains(chunk) ?? true` filter still applies first). Sleeping is orthogonal to freezing.

## Test plan (DirtyRectTests.swift)

1. `testSleepingChunkSkipsDrawsAndDigestStable` — Build a simulation with one active sand grain in chunk A and a sleeping chunk B far away. Run N ticks. Confirm B's cells never appear in `positions` (via snapshot material checks) and the digest equals a control run where B is forced active (all chunks dirty). Proves no draws dropped.
2. `testWakeAcrossChunkEdge` — Place a sand grain at the bottom edge of chunk A (local y=0) above empty space in chunk B below. Run one tick. Confirm the grain falls into B (B woken via edge wake). Without edge wake, B would stay asleep and the grain would not fall.
3. `testNegativeCoordinates` — Place materials in chunks with negative chunk indices (x<0, y<0 via floor division). Run ticks. Confirm movement/heat across negative-chunk boundaries works and digest matches a positive-coordinate mirror.
4. `testCommandWakesSleepingChunk` — Let a chunk go asleep (no changes for a tick), then enqueue a command into it. Confirm the command applies and the chunk is active next tick (its cells simulate).
5. `testNoWakeWhenNothingChanges` — Run a fully static scene (solid rock) for N ticks. Confirm all chunks go asleep (dirtyRect nil) and the digest equals the first tick's digest (no spurious RNG draws).

## Files

- `Sources/SimulationCore/Session/Simulation.swift`: add `dirtyRect` to `SimulationChunk`, `ChunkRect` type, `markDirty(_:)`, dirty-rect-aware snapshot loop, end-of-tick dirty reset, `commandedChunks` tracking.
- `Sources/SimulationCore/World/SimulationGrid.swift`: no change (floor division already correct).
- `Tests/SimulationCoreTests/DirtyRectTests.swift`: new test file (5 tests above).

## Acceptance mapping

| Acceptance | How verified |
|---|---|
| idle_cave p50 < 10% of baseline | `SimBenchmark` before/after, Release, same Mac |
| dense scenes no regress | `SimBenchmark` sand_avalanche, water_oil_pool, fire_oil_burn, cave_run |
| `--digest` identical all 5 scenes | `.build/release/SimBenchmark --digest` before/after |
| swift test --parallel -c release green | full suite incl. new DirtyRectTests |
| NOIRPX_SLOW_TESTS=1 green | required before sim-engine delivery |
| wake across chunk edge | `testWakeAcrossChunkEdge` |
| negative coordinates | `testNegativeCoordinates` |
| command wake | `testCommandWakesSleepingChunk` |
| digest equality vs full scan | `testSleepingChunkSkipsDrawsAndDigestStable` |
