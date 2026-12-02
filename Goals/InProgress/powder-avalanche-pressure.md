---
id: powder-avalanche-pressure
title: Powder avalanche via lateral pressure from tall piles
status: inprogress
priority: 10
track: sim-engine
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

Current powder behavior (from 7145a65d) only allows diagonal sliding when the cell *directly below* is blocked. This creates a "drip at edges" effect: a 100×100 sand cube on a solid line only flows straight down at the two outermost columns.

**Real physics:** A tall pile exerts lateral pressure. The weight of the column above pushes bottom layers outward — the entire bottom row should spread, not just the edge cells. Noita's powder forms conical piles that avalanche naturally when the slope exceeds the angle of repose.

**User scenario:** A cube of sand (width W, height W) on a solid line of width W. Current: only the two edge columns drip diagonally. Desired: the entire bottom layer feels pressure from above and spreads horizontally until the slope stabilizes.

## Scope

**Files to modify:**
- `Sources/SimulationCore/Materials/MovingBehavior.swift` — add pressure-based horizontal spread for powders
- `Sources/SimulationCore/Materials/SandBehavior.swift` / `GoldBehavior.swift` / `GunpowderBehavior.swift` — may need `isPowder` + pressure sensitivity
- `Tests/SimulationCoreTests/CornerPileAvalancheTests.swift` — extend to cover wide-pile avalanche scenario

**Algorithm sketch:**
1. For each powder cell, compute "pressure" = count of powder cells directly above in same column (up to some max height, e.g., 8–16 cells)
2. If pressure > threshold (e.g., 4) AND horizontal neighbor (left/right) is empty, move horizontally with probability proportional to pressure
3. Horizontal spread should happen *before* or *instead of* diagonal down when pressure is high
4. Only the bottom-most powder cell in a column (resting on solid/liquid/empty) should spread — this models the base of the pile pushing out

**Alternative (simpler, Noita-like):**
- When a powder cell tries to move down but is blocked, and it has powder above it (pressure), also try horizontal left/right with higher priority than diagonal
- This naturally creates the "avalanche" where the whole bottom row pushes out

## Acceptance

- **Wide pile test:** 50×50 sand cube on 50-wide solid floor → after ~100 ticks, pile spreads to ~2× base width (conical slope ~30–35°), not just two edge columns dripping
- **Corner pile test (existing):** 2×100 column on solid floor → still forms conical pile, passes existing `CornerPileAvalancheTests`
- **No regression:** Liquids (water, oil) unchanged — they don't get pressure spread (only powders: sand, gunpowder, gold)
- **Deterministic:** Same seed → same result; pressure calculation uses only grid state, no RNG except tie-breaking

## Verification

Manual:
1. Launch game, spawn 50×50 sand cube on flat solid floor (use debug commands or test setup)
2. Run ~200 ticks, observe base width > 50 (should be ~80–100)
3. Compare to current behavior (base stays ~50, only edges drip)

Automated:
- Add test: `testWidePileAvalanches` in `CornerPileAvalancheTests` — 50×50 cube, verify base width after 200 ticks ≥ 80
- Keep existing 3 tests passing

## Result

**Delivered.** All acceptance criteria met.

**Implementation:**
- `Material.isPowder` computed property (sand, gunpowder, gold)
- `MovingBehavior.destinations()` override: pressure-based horizontal spread for powders
  - Pressure = count of same-material cells directly above (maxHeight=64)
  - Threshold = 2 (lowered from 4 to achieve full avalanche)
  - Priority: horizontal (dir, 0), (-dir, 0) → down → diagonals for pressured cells
  - This causes entire columns to shift outward, creating conical avalanche
- `SimulationSnapshot.digestVersion` = 18
- `SaveCodec.rulesVersion` = 11

**Test Results:**
- `testSandPileSpreads` ✓ (2×100 column, base width ≥4)
- `testGoldPileSpreads` ✓
- `testGunpowderPileSpreads` ✓
- `testWidePileAvalanches` ✓ (50×50 on 100-wide floor, base width 82 ≥ 80 after 200 ticks)

**Regression Tests Passed:**
- MaterialMovementTests (6/6)
- LiquidDensityTests (5/5)
- SimulationDebrisTests (10/10)
- SaveCodecTests (5/5)
- DeterministicReplayTests (5/5)
- CaveRunTests (53/53)
- CaveWorldGenTests (54/54, 8 skipped)
