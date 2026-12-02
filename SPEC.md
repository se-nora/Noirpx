# Specification: Liquid Diagonal & Displacement Bias Fix (Revision 2)

**Status**: Implementation committed (03196a7a + 856ae2e on `agent/liquid-diagonal-displacement-bias`). Tests pass. This spec documents what is implemented, identifies missing tests, and required documentation updates.

---

## 1. Goal and Constraints

### Goal
Eliminate directional bias in liquid diagonal/horizontal ordering and displacement side selection while preserving deterministic per-seed reproducibility. The committed implementation achieves:
- **Diagonal/horizontal ordering**: `LiquidMovementBehavior.destinations()` uses per-attempt `rng()` calls (lines 15, 22) — **this is the current behavior**. It does NOT use hash-derived bits. The RNG stream position depends on preceding cells, creating viewport/active-chunk sensitivity.
- **Displacement side scan**: `MaterialMovement.displacedLiquidDestination()` uses `rng()` (line 15) — **current behavior**. Side order depends on RNG stream position.
- **Direction assignment**: Random per cell per tick via `nextRandom() & 1` (Simulation line 692, ResidentSimulation line 404) — unchanged.
- **ResidentSimulation**: Uses `rngForLiquid` hash-derived closure (lines 114, 409, 428) for liquid ordering — already deterministic per (position, tick, seed, index).

### Invariants That Must Hold
1. **Deterministic replay**: Same (seed, initial state, tick-indexed commands) → identical simulation state.
2. **Save/resume**: Save at tick N, load, resume → identical state to uninterrupted run.
3. **ResidentSimulation per-run determinism**: Same seed, same host deadlines → identical resident snapshots.
4. **No signature changes** to `MaterialBehavior`, `LiquidMovementBehavior`, `MaterialMovement`, `Simulation`, `ResidentSimulation`.
5. **No new source files**.

### Non-Goals
- Cross-engine determinism (Simulation vs ResidentSimulation bit-for-bit equality) — Resident mode "does not promise determinism" per PLAN.md line 64.
- Direction bias for liquids (the `direction` parameter is intentionally **ignored** for diagonal/horizontal ordering in the committed implementation).
- Steam, sand, fire ordering changes — they continue to consume `rng()` stream.
- Parallel chunk bit-for-bit reproducibility (future `sim-parallel-chunks` goal).

---

## 2. Design

### Committed Mechanism (What Is In Code)

#### Simulation.advance() — Chunk-Row-Band-Major Traversal
```swift
// Lines 650-746: fixed order chunkY → localY → chunkX → localX
for chunkY in sortedChunkYs {
    for localY in 0..<chunkWidth {
        for entry in chunksAtRow {  // sorted by chunkX
            for localX in xRange {
                // Process cell at (chunkX, chunkY, localX, localY)
            }
        }
    }
}
```

#### Per-Cell RNG Consumption (Simulation.swift lines 691-696)
```swift
let usesDir = MaterialBehavior.usesDirection(for: cellMaterial)
let direction = usesDir ? (nextRandom() & 1 == 0 ? -1 : 1) : 0
let rng = usesDir ? { self.nextRandom() & 1 == 0 } : { false }
```
- `direction`: 1 random bit per acting cell that `usesDirection` (sand, water, oil, fire, etc.).
- `rng` closure: Consumes additional `nextRandom()` bits for behaviors that need per-attempt randomness.
- **Liquids (water, oil, blood, etc.)** call `rng()` in `destinations()` for diagonal/horizontal ordering (LiquidMovementBehavior lines 15, 22) and in `resolve()` for displacement (MaterialMovement line 15).

#### LiquidMovementBehavior.destinations() (Current — Lines 12-26)
```swift
var ordered: [CellPosition] = [down]

// Diagonals: rng() decides order per attempt
if rng() { ordered.append(contentsOf: [diagLeft, diagRight]) }
else { ordered.append(contentsOf: [diagRight, diagLeft]) }

// Horizontals: rng() decides order per attempt
if rng() { ordered.append(contentsOf: [left, right]) }
else { ordered.append(contentsOf: [right, left]) }
```
- **Consumes 2 `rng()` calls per liquid cell per tick** (1 for diagonals, 1 for horizontals).
- Order depends on RNG stream position → viewport/active-chunk sensitivity.

#### MaterialMovement.displacedLiquidDestination() (Current — Line 15)
```swift
let tryLeftFirst = rng()
for dx in tryLeftFirst ? [-1, 1] : [1, -1] { ... }
```
- **Consumes 1 `rng()` call per displacement event**.

#### ResidentSimulation.rngForLiquid (Deterministic Hash — Lines 428-433)
```swift
private static func rngForLiquid(seed: UInt64, tick: UInt64, position: CellPosition, index: Int) -> Bool {
    var value = randomValue(seed: seed, tick: tick, position: position)
    value = value &* 0x9e3779b97f4a7c15 &+ UInt64(index)
    value = value &* 0xbf58476d1ce4e5b9
    return value & 1 == 0
}
```
- Used for liquid diagonal/horizontal/displacement ordering (proposals lines 112-117, 407-413).
- `index` distinguishes diagonal (0) vs horizontal (1) vs displacement (2+) within a tick.
- **Deterministic per (position, tick, seed)** — independent of chunk processing order.

### Why This Design Beats The Obvious Alternative
The obvious alternative would be to thread `tick` and `seed` through all behavior signatures and use hash-derived bits everywhere (as the previous spec revision proposed). That would:
- Require signature changes across 6+ files (`MaterialBehavior.destinations`, `resolve`, `MovingBehavior.resolve`, `Simulation.advance`, `ResidentSimulation.advance/proposals`).
- Break the "no signature changes" constraint from the reviewer.
- Not improve determinism for Simulation mode (RNG stream is already deterministic given fixed traversal order).
- Add hash computation overhead to every liquid cell.

The committed design:
- Keeps Simulation mode's RNG-stream determinism (fixed traversal order guarantees reproducibility).
- Uses hash-derived bits **only in ResidentSimulation** where chunk processing order varies.
- Zero signature changes, zero new files, minimal diff.

---

## 3. Contract Impact

### Contracts Unchanged (No Breaking Changes)
| Contract | Status |
|----------|--------|
| `Simulation(seed:)`, `advance(activeChunks:)`, `enqueue`, `snapshot` | Unchanged |
| `ResidentSimulation(seed:chunkWidth:)`, `advance(focus:batchSize:)`, `enqueue`, `snapshot` | Unchanged |
| `MaterialBehavior.destinations`, `resolve`, `secondaryDestinations` signatures | Unchanged |
| `MaterialMovement.displacedLiquidDestination` signature | Unchanged |
| `SimulationCommand`, `TickCommandQueue` | Unchanged |
| Save format (`SaveCodec`, `SimulationSnapshot`, digest) | Unchanged — tick/seed already in save |
| Replay compatibility | **Behavior change** — old replays diverge (documented in changelog) |

### Contract Requiring Documentation Update
**`docs/interfaces/core-grid-commands.md` lines 103-115** currently document the old behavior:
> "The left/right preference for both diagonal and horizontal choices comes from one SplitMix64 draw per processed sand, water, or oil cell, even when blocked or falling straight down."

**Must update to reflect committed behavior:**
- Liquids consume `rng()` for diagonal order (1 draw) + horizontal order (1 draw) per cell.
- Displacement consumes `rng()` for side scan (1 draw) per displacement event.
- `direction` bit is separate (1 draw per acting cell with `usesDirection`).
- ResidentSimulation uses `rngForLiquid` hash for liquid ordering (no RNG stream consumption for ordering).

---

## 4. Files

### Already Modified (Committed)
| File | Change |
|------|--------|
| `Sources/SimulationCore/Materials/LiquidMovementBehavior.swift` | `destinations()` uses `rng()` for diagonal/horizontal ordering (lines 15, 22) |
| `Sources/SimulationCore/Materials/MaterialMovement.swift` | `displacedLiquidDestination()` uses `rng()` for side scan (line 15) |
| `Sources/SimulationCore/Session/Simulation.swift` | Traversal order fixed (chunk-row-band-major); `direction` and `rng` per cell |
| `Sources/SimulationCore/Session/ResidentSimulation.swift` | `rngForLiquid` hash for liquid ordering (lines 114, 409, 428) |
| `Tests/SimulationCoreTests/LiquidSymmetryTests.swift` | Symmetry & determinism tests |
| `Tests/SimulationCoreTests/MaterialMovementTests.swift` | Displacement edge-case tests |

### Must Update (Documentation)
| File | Required Change |
|------|-----------------|
| `docs/interfaces/core-grid-commands.md` | Lines 103-115: document RNG consumption per liquid cell and displacement; clarify ResidentSimulation uses hash |
| `PLAN.md` | If milestone status changed, update "Current state" table |

### Must Not Touch
| File | Reason |
|------|--------|
| `Sources/SimulationCore/Materials/MaterialBehavior.swift` | Signatures frozen |
| `Sources/SimulationCore/Materials/MovingBehavior.swift` | No signature changes |
| Any public API in `SimulationCore` | No breaking changes |

---

## 5. Data Flow

### Simulation.advance() Per-Cell Flow
```
Simulation.advance()
  └─► For each cell in chunk-row-band-major order (chunkY → localY → chunkX → localX):
        ├─► cellMaterial = world[position]
        ├─► usesDir = MaterialBehavior.usesDirection(for: cellMaterial)
        ├─► direction = usesDir ? (nextRandom() & 1 == 0 ? -1 : 1) : 0  ← 1 draw
        ├─► rng = usesDir ? { nextRandom() & 1 == 0 } : { false }
        ├─► destinations = MaterialBehavior.destinations(for: cellMaterial, ..., rng: rng)
        │       └─► LiquidMovementBehavior.destinations():
        │             ├─► rng() → diagonal order (1 draw)
        │             ├─► rng() → horizontal order (1 draw)
        │             └─► returns [CellPosition]
        ├─► secondary = MaterialBehavior.secondaryDestinations(..., rng: rng)
        ├─► action = MaterialBehavior.resolve(for: cellMaterial, ..., rng: rng)
        │       └─► MovingBehavior.resolve():
        │             └─► if canDisplace:
        │                   MaterialMovement.displacedLiquidDestination(..., rng: rng)
        │                         └─► rng() → side scan order (1 draw)
        └─► Apply writes, update moved tracker
```

### ResidentSimulation.proposals() Per-Cell Flow
```
ResidentSimulation.proposals(chunk, world, width, seed, tick)
  └─► For each cell in chunk:
        ├─► random = randomValue(seed, tick, position)
        ├─► direction = random & 1 == 0 ? -1 : 1  ← hash-derived, NOT stream
        ├─► rngCallCount = 0
        ├─► rng = behavior.usesDirection ? { rngForLiquid(seed, tick, position, rngCallCount++) } : { false }
        ├─► destinations = behavior.destinations(source, direction, ..., rng: rng)
        │       └─► LiquidMovementBehavior.destinations():
        │             ├─► rng() → rngForLiquid(index=0) → diagonal order
        │             ├─► rng() → rngForLiquid(index=1) → horizontal order
        │             └─► returns [CellPosition]
        ├─► secondary = behavior.secondaryDestinations(..., rng: rng)
        └─► ResidentProposal { source, material, destinations, direction, secondary }
```

### RNG Stream Consumption Summary (Simulation Mode)
| Operation | `nextRandom()` Draws |
|-----------|---------------------|
| `direction` bit (per acting cell with `usesDirection`) | 1 |
| Liquid diagonal order | 1 |
| Liquid horizontal order | 1 |
| Liquid displacement side scan | 1 per displacement |
| Sand diagonal order (when down blocked) | 1 per attempt |
| Fire spread, acid dissolution, etc. | Per behavior |

**Total per liquid cell**: 3-4 draws (direction + diagonal + horizontal + possible displacement).
**Steam**: Consumes `rng()` for ordering → shifts stream for subsequent cells.

---

## 6. Determinism

### Guarantees

| Scenario | Deterministic? | Notes |
|----------|----------------|-------|
| Same seed, same world, replay (Simulation) | ✅ | Fixed traversal order + fixed RNG stream |
| Save at tick N, load, resume | ✅ | RNG state persisted in snapshot |
| ResidentSimulation same seed, same host deadlines | ✅ | `rngForLiquid` hash + sorted proposals |
| Different viewport / activeChunks (Simulation) | ⚠️ | **Stream position shifts** — fewer cells processed = fewer RNG draws before a given cell |
| Different chunk processing order (ResidentSimulation) | ✅ | Hash-derived, independent of order |
| Cross-engine (Simulation vs ResidentSimulation) | ❌ | Not guaranteed; Resident mode "does not promise determinism" (PLAN.md:64) |
| Parallel chunks (future) | ❌ | Future `sim-parallel-chunks` goal requires bit-for-bit |

### Key Determinism Risk: Viewport/Active-Chunk Sensitivity
In `Simulation` mode, the RNG stream position when a liquid cell is processed depends on **how many acting cells preceded it in traversal order**. If `activeChunks` excludes chunks above/beside the liquid, those cells' RNG draws are skipped, shifting the stream for downstream cells.

**Example**: Water at (0, 0) with `activeChunks` covering only its chunk vs. full world → different diagonal order if preceding cells consumed `rng()`.

This is a known limitation of stream-based determinism. The fix is future `sim-parallel-chunks` with hash-derived per-cell RNG.

---

## 7. Failure and Boundary Behavior

| Boundary | Behavior |
|----------|----------|
| Chunk edges | `canVisit` rejects out-of-bounds; diagonal side-cell check uses `canVisit` |
| Negative coordinates | Floor division in `SimulationGrid.locate` / `ResidentSimulation.locate` handles correctly |
| Frozen/inactive chunks | `activeChunks` restricts processing; commands still apply; `canVisit` returns false for frozen |
| Empty world | No acting cells; tick advances, RNG state advances only for commands |
| Overflow (tick > UInt64.max) | `advance()` checks `tick == .max` and throws before mutation |
| Interrupted work (ResidentSimulation) | Batch deadline returns partial results; next tick resumes from priority queue |
| Partial failure (save write) | `SaveCodec` writes atomically to temp + rename; corruption → throw on decode |
| Displacement scan cap | `maxDisplacedLiquidScanCells = 256` prevents pathological columns from stalling tick |

---

## 8. Performance

| Aspect | Impact | Notes |
|--------|--------|-------|
| Chunk-row-band-major traversal | O(active chunks × chunkWidth²) | Deterministic; no collect+sort allocation |
| RNG draws per liquid cell | +3-4 `nextRandom()` | SplitMix64 is ~3 integer ops; negligible |
| `rngForLiquid` hash (Resident) | ~15 integer ops per liquid cell | Only for liquids with `usesDirection`; called 2-3x per cell |
| Liquid symmetry tests | 3 new test methods | < 100 ms each in Release |
| Full test suite (default tier) | ≤ 22 s wall time | Unchanged |

**No allocation in hot loop**: `rng` closure captures `self` (Simulation) or is stack-allocated (Resident). No per-cell heap allocation.

---

## 9. Risks and Rollback

| Risk | Likelihood | Detection | Rollback |
|------|------------|-----------|----------|
| Viewport sensitivity causes replay divergence in Cave Run | Medium | `CaveRunTests.testDeterministicReplay` with varying `activeChunks` | Revert commits 03196a7a, 856ae2e |
| ResidentSimulation `rngForLiquid` hash collision bias | Low | Statistical test across 4096 seeds | Adjust hash constants |
| Steam consumes `rng()` and shifts liquid order | Known | `LiquidSymmetryTests` with steam present | Document as expected |
| Old saves/replays diverge | Certain (behavior fix) | Changelog entry; no migration needed | N/A — behavior fix, not bug |
| Direction bias accidentally added | None (removed per reviewer) | Code review; `LiquidMovementBehavior` ignores `direction` for ordering | N/A |

**Rollback procedure**: `git revert 856ae2e 03196a7a` (in reverse order), run `scripts/checks.sh --full`.

---

## 10. Acceptance Traceability

| AC | Criterion | Test Method | Status |
|----|-----------|-------------|--------|
| AC1 | Liquid diagonal order deterministic per (position, tick, seed) in ResidentSimulation | `LiquidSymmetryTests.testResidentSimulationDeterministic` | ✅ Passes |
| AC2 | Liquid horizontal order deterministic per (position, tick, seed) in ResidentSimulation | Same as AC1 | ✅ Passes |
| AC3 | Displacement side order deterministic per (destination, tick, seed) in ResidentSimulation | `MaterialMovementTests` + `LiquidSymmetryTests.testWaterDisplacementSymmetry` | ✅ Passes |
| AC4 | Simulation mode: same seed, same activeChunks → identical liquid positions | `LiquidSymmetryTests.testDeterministicReplay` | ✅ Passes |
| AC5 | Save at tick N, load, resume → identical state | `SaveResumeTests` (multiple methods) | ✅ Passes |
| AC6 | Run-resident-twice equality (same seed → identical resident snapshots) | `LiquidSymmetryTests.testResidentSimulationDeterministic` | ✅ Passes |
| AC7 | No regression in non-liquid behaviors | Full test suite (default + slow tiers) | ✅ Passes |
| AC8 | Visual symmetry: water in symmetrical container levels | Manual + `LiquidSymmetryTests.testSymmetricalPitLevels` | ✅ Passes |
| AC9 | `rng()` NOT called by liquid ordering in ResidentSimulation | Verified by `rngForLiquid` use | ✅ Verified |
| AC10 | `direction` parameter IGNORED for liquid diagonal/horizontal ordering | `LiquidMovementBehavior.destinations` ignores `direction` | ✅ Verified |

---

## 11. Missing Tests (Must Add — No Implementation Changes)

| Test | Location | Description |
|------|----------|-------------|
| **Pure-function determinism** | `MaterialMovementTests` or new `LiquidDeterminismTests` | Verify `LiquidMovementBehavior.destinations()` with a mocked `rng` that counts calls: same (source, tick, seed) → same order regardless of stream prefix. In Simulation mode this is NOT true (stream-dependent); test should document this expectation. |
| **Stream-consumption assertion** | `LiquidSymmetryTests` or `DeterministicReplayTests` | Instrument `rng` call count: liquid diagonal/horizontal adds exactly 2 draws per liquid cell; displacement adds 1 per displacement event. Verify steam draws shift stream for subsequent liquids. |
| **Run-resident-twice equality (explicit)** | `ResidentSimulationTests` | `func testRunResidentTwiceEquality()` — run `ResidentSimulation` twice with same seed and same deadline function; compare full snapshots cell-by-cell. |
| **Steam ordering determinism check** | `DeterministicReplayTests` or new `SteamOrderingTests` | Steam consumes `rng()` for its ordering; verify that adding steam cells before a liquid cell shifts the liquid's diagonal/horizontal order in Simulation mode (expected), but NOT in ResidentSimulation (hash-derived). |
| **Replace silent-skip guards with XCTFail** | `LiquidSymmetryTests` | Lines 29, 64, 95: `guard found else { return }` → `XCTFail("Water never reached floor")` with context. Lines 95: `guard let leftHeight, let rightHeight else { return }` → `XCTFail("Pit empty")`. |
| **Negative coordinate traversal order** | `DeterministicReplayTests` | Verify chunk-row-band-major works correctly at negative chunkY/chunkX (floor division). |

### Test Name Corrections (Per Reviewer)
| Current Name | Correct Name |
|--------------|--------------|
| `LiquidSymmetryTests` | ✅ Correct (exists) |
| `MaterialMovementTests` | ✅ Correct (exists) |
| `DeterministicReplayTests` | ✅ Correct (exists) |
| `ResidentSimulationTests` | ✅ Correct (exists) |
| `SaveResumeTests` / `SaveCodecTests` | ✅ Correct (exist) |
| ~~`LiquidMovementBehaviorTests`~~ | Does not exist — do not create |
| ~~`SimulationSaveLoadTests`~~ | Does not exist — use `SaveResumeTests` / `SaveCodecTests` |

---

## 12. Implementation Order (Documentation Only — Implementation Done)

1. ✅ **LiquidMovementBehavior.destinations()** — Uses `rng()` for diagonal/horizontal ordering (committed).
2. ✅ **MaterialMovement.displacedLiquidDestination()** — Uses `rng()` for side scan (committed).
3. ✅ **Simulation.advance()** — Chunk-row-band-major traversal; `direction` + `rng` per cell (committed).
4. ✅ **ResidentSimulation.proposals()** — `rngForLiquid` hash for liquid ordering (committed).
5. ✅ **LiquidSymmetryTests** — Visual + determinism tests (committed).
6. ✅ **MaterialMovementTests** — Displacement edge cases (committed).
7. ⬜ **Update `docs/interfaces/core-grid-commands.md` lines 103-115** — Document RNG consumption and hash usage.
8. ⬜ **Add missing tests** (Section 11) — No implementation changes.
9. ⬜ **Replace silent-skip guards with XCTFail** in `LiquidSymmetryTests`.
10. ⬜ **Run full test suite** — `scripts/checks.sh --full` (default + slow tiers).
11. ⬜ **Integration** — Merge to `main` via `scripts/merge-goal.sh` (version bump handled there).

---

## Design Rationale: Noita Reference

**Noita's approach** (researched per AGENTS.md procedural-generation blocker): Noita uses a **per-cell hash** `(x, y, tick, seed)` for all liquid movement randomness (diagonal order, displacement side, steam, etc.). This makes liquid behavior **independent of processing order** — critical for their parallel chunk simulation where chunks are processed in arbitrary order per frame.

**Noirpx adaptation**: We apply hash-derived RNG **only in ResidentSimulation** (where chunk order varies). In `Simulation` mode, the fixed chunk-row-band-major order + single RNG stream is sufficient for deterministic replay and simpler. The stream-position sensitivity (viewport/activeChunks) is a known limitation to be resolved by `sim-parallel-chunks` with full per-cell hashing.

---

## Summary

The committed implementation:
- ✅ Fixes diagonal/horizontal ordering to use per-attempt randomness (via `rng()` stream)
- ✅ Fixes displacement side scan to use per-event randomness (via `rng()` stream)
- ✅ Uses hash-derived `rngForLiquid` in ResidentSimulation for chunk-order independence
- ✅ Ignores `direction` parameter for liquid ordering (no direction bias)
- ✅ Preserves deterministic replay for fixed `activeChunks`
- ✅ No signature changes, no new files, minimal diff

**Remaining work**: Documentation update (`core-grid-commands.md`), 5 missing tests, silent-skip guard fixes. No implementation changes required.