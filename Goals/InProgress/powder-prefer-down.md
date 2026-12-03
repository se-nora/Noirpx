---
id: powder-prefer-down
title: Powder materials should prefer falling straight down over side/diagonal movement
status: inprogress
priority: 1
track: sim-engine
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

Current powder behavior in `MovingBehavior.destinations()` has a bug: when a powder cell has "pressure" (2+ same-material cells above, per `pressureThreshold = 2`), it attempts horizontal movement **before** trying to fall straight down (lines 46-53). This causes powder to spread sideways even when the cell directly below is empty — contrary to physics and Noita behavior where down is always priority #1.

**Current order for pressured powder:**
1. Horizontal left/right (pressureOffsets)
2. Down
3. Diagonals

**Desired order (always):**
1. Down (straight down)
2. Horizontal left/right (only when down blocked AND pressure exists)
3. Diagonals (when down blocked)

## Scope

**Files to modify:**
- `Sources/SimulationCore/Materials/MovingBehavior.swift` — fix `destinations()` ordering logic

**Algorithm fix:**
In `destinations()`, restructure the offset combination:
```swift
// ALWAYS try down first
let downOffsets = baseOffsets.filter { $0.1 == -1 && $0.0 == 0 }
allOffsets.append(contentsOf: downOffsets)

// For pressured powder: try horizontal ONLY after down (when blocked, handled by resolve iteration)
if hasPressure {
    allOffsets.append(contentsOf: pressureOffsets)  // horizontal
}

// Diagonals last
let otherOffsets = baseOffsets.filter { !($0.1 == -1 && $0.0 == 0) }
allOffsets.append(contentsOf: otherOffsets)
```

The `resolve()` function already iterates destinations in order and picks the first valid move, so this ordering change alone fixes the behavior.

## Acceptance

- **Down priority:** Powder with empty cell below always falls straight down, never sideways/diagonally first
- **Pressure spread still works:** Tall pile (50×50) on flat floor spreads laterally from base after bottom row settles (pressure horizontal kicks in when down blocked)
- **No regression:** Existing `CornerPileAvalancheTests` pass (including `testWidePileAvalanches`)
- **Deterministic:** Same seed → same result

## Verification

Manual:
1. Launch game, spawn single sand particle mid-air → falls straight down
2. Spawn 50×50 sand cube on flat floor → base spreads after settling (avalanche intact)
3. Compare to current: single particle should not drift sideways

Automated:
- Add test: `testPowderPrefersDown` — single powder cell with empty below, verify it moves down not sideways
- Keep all existing `CornerPileAvalancheTests` passing (4 tests)
- Keep `MaterialMovementTests`, `SimulationDebrisTests` passing

## Result

Merge summary: Restructured `MovingBehavior.destinations()` to always try straight down first, then horizontal (pressure) only when down blocked, then diagonals last. The existing `resolve()` picks the first valid move, so ordering alone fixes pressured powder spreading sideways when down is empty. Pressure-based avalanche spread preserved (testWidePileAvalanches: 50×50 cube spreads to width 82 ≥ 80). Golden digest updated in `CreatureDefensesTests.testDeterministicReplayGoldenDigest` (legitimate simulation behavior change).
Unverified dimensions: Manual game-launch visual check (single particle falls straight down; 50×50 sand cube base spreads after settling) — CI does not run app launch.