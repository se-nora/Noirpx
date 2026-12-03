# Architecture Spec: Powder Prefers Down

## Goal
Powder materials with an empty cell directly below always fall straight down first, before any horizontal or diagonal movement.

## Design

### Problem
The original `MovingBehavior.destinations()` ordered movement offsets incorrectly for pressured powder (pressure ≥ 2):
- **Old order (pressured):** horizontal → down → diagonals
- **Old order (normal):** down → horizontal → diagonals

This caused pressured powder to spread sideways even when the cell directly below was empty — contrary to physics and Noita behavior where down is priority #1.

### Solution
Restructure `destinations()` to **always** try straight down first, regardless of pressure:
1. **Down** `(0, -1)` — straight down, always first
2. **Horizontal** `(direction, 0), (-direction, 0)` — only for pressured powder (pressure ≥ 2), tried after down
3. **Diagonals & other** `(±direction, -1)` and gunpowder fast-fall `(0, -2)` — last

The existing `resolve()` iterates destinations in order and picks the first valid move, so ordering alone fixes the behavior.

### Pressure Logic (Unchanged)
- `computePressure()` counts consecutive same-material powder cells directly above, capped at `pressureMaxHeight = 64`
- `pressureThreshold = 2` — only cells with ≥2 powder above become "pressured"
- Pressured cells gain horizontal offsets `(direction, 0), (-direction, 0)`
- Pressure computation and threshold are **not modified**

### Diagonal Filtering (Unchanged)
- Non-powder movers (liquids, etc.) require side cell empty for diagonal moves
- Powders only require diagonal target empty
- This filtering happens in the final `compactMap` and in `resolve()`, both unchanged

## Data Flow

```
destinations(source, direction, canVisit, material, rng)
    → computePressure() [if isPowder]
    → build allOffsets in priority order:
        1. downOffsets = baseOffsets.filter { dx==0, dy==-1 }
        2. pressureOffsets = [(direction,0), (-direction,0)] (iff hasPressure)
        3. otherOffsets = baseOffsets.filter { !(dx==0, dy==-1) }
    → filter via compactMap:
        - canVisit(target)
        - non-powder diagonal side-cell check
        - target empty or displaceable
    → return [CellPosition] in priority order

resolve(source, current, destinations, ...)
    → iterates destinations IN ORDER
    → first valid move wins
    → returns MaterialAction
```

## Contract Impact

| Contract | Impact |
|----------|--------|
| `MovingBehavior.destinations()` | Return order changed; same signature, same filtering semantics |
| `MovingBehavior.resolve()` | Unchanged; consumes ordered destinations |
| `MaterialBehavior` subclasses | Unchanged; `offsets(direction:)` provides base offsets |
| Simulation tick | Unchanged; deterministic ordering preserved |
| Snapshot/digest | Unchanged; same final state for same inputs |

No public API changes. No new types. No serialization changes.

## File Map

| File | Change |
|------|--------|
| `Sources/SimulationCore/Materials/MovingBehavior.swift` | Reorder `allOffsets` construction in `destinations()`; update comments |
| `Tests/SimulationCoreTests/MaterialMovementTests.swift` | Add `testPowderPrefersDown` (already present) |

**Only these two files change.** No other materials, behaviors, or systems touched.

## Boundary Behavior

### Pressure Spread at Pile Base
- Tall pile (50×50) on flat floor: bottom row has pressure (cells above) but down blocked by floor
- `resolve()` tries down → blocked → tries horizontal → spreads laterally
- Upper rows: down empty → fall straight down → no horizontal until they settle
- Result: conical pile with angle of repose ~30–35°, base width ≥ 80 for 50-wide base

### Diagonal Rules
- **Powders (sand, gunpowder, gold):** diagonal allowed if target empty; side cells ignored
- **Non-powders (water, oil, etc.):** diagonal requires target empty **and** side cell empty
- Unchanged; verified by `testPowderDiagonalSlidesPastOccupiedSide` and `testDiagonalMovementCannotPassAnOccupiedSideForLiquids`

### Gunpowder Fast-Fall
- `GunpowderBehavior.offsets()` returns `[(0,-2), (0,-1), (direction,-1), (-direction,-1)]`
- Fast-fall `(0,-2)` is in `otherOffsets` (diagonals group), tried **after** horizontal when pressured
- If down `(0,-1)` blocked but fast-fall `(0,-2)` empty: pressured gunpowder spreads horizontally first
- This is acceptable; fast-fall is a secondary down movement, not primary

### Edge Cases
- **Pressure at world boundary:** `computePressure` stops at `canVisit` boundary; capped at 64
- **Single isolated powder cell:** pressure = 0 → no horizontal offsets → falls straight down
- **Powder on liquid:** `canDisplace(.water, dy: -1)` → sand displaces water up; down still tried first

## Determinism & Performance Risk

| Risk | Assessment |
|------|------------|
| Determinism | **No risk.** Same offsets, same filter logic, same RNG usage. Order change is pure reordering of deterministic candidates. Same seed → same result. |
| Performance | **Negligible.** Same number of offsets computed, same filtering. Array construction order changed only. No new allocations, no hot-path complexity change. |
| Regression | **Low.** All existing tests pass. Pressure spread behavior preserved (just gated behind down check). |

## Verification Plan

### Automated Tests (Must Pass)
| Test | Purpose |
|------|---------|
| `MaterialMovementTests.testPowderPrefersDown` | Single powder cell with empty below → falls straight down, never sideways/diagonally (sand, gunpowder, gold) |
| `CornerPileAvalancheTests.testSandPileSpreads` | 2×100 corner column spreads to width ≥ 4 |
| `CornerPileAvalancheTests.testGunpowderPileSpreads` | Gunpowder pile spreads (fast-fall + pressure) |
| `CornerPileAvalancheTests.testGoldPileSpreads` | Gold pile spreads (harder, same movement) |
| `CornerPileAvalancheTests.testWidePileAvalanches` | 50×50 sand cube on 100-wide floor → base width ≥ 80 |
| `MaterialMovementTests` (all) | Displacement, diagonal rules, direction independence |
| `SimulationDebrisTests` (all) | Explosion debris, conservation, determinism, boundaries, caps |

### Manual Verification
1. **Launch game** (macOS app, Debug or Release)
2. **Spawn single sand mid-air** → observe: falls straight down, no wobble
3. **Spawn 50×50 sand cube** on flat floor → observe: base spreads laterally after bottom row settles, conical shape forms

### Determinism Check
- Run `CornerPileAvalancheTests.testWidePileAvalanches` with seed 0 twice → identical final snapshots (digest match)

## Rollback
Revert `MovingBehavior.destinations()` to previous ordering:
```swift
// OLD (buggy) ordering:
if hasPressure {
    allOffsets.append(contentsOf: pressureOffsets)  // horizontal FIRST
}
allOffsets.append(contentsOf: downOffsets)           // down SECOND
if !hasPressure {
    allOffsets.append(contentsOf: pressureOffsets)  // horizontal for normal
}
allOffsets.append(contentsOf: otherOffsets)          // diagonals last
```
Delete `testPowderPrefersDown` from `MaterialMovementTests.swift`.

## Blocking Questions
None. The spec is complete and implementable. The change is isolated to offset ordering in one method, with one focused test added. All acceptance criteria map to existing or new tests.

---

**Spec Status:** APPROVED for implementation
**Files to Modify:** `Sources/SimulationCore/Materials/MovingBehavior.swift`, `Tests/SimulationCoreTests/MaterialMovementTests.swift`
**Tests to Run:** `swift test --filter "CornerPileAvalancheTests|MaterialMovementTests|SimulationDebrisTests"`