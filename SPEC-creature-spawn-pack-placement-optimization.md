---
id: creature-spawn-pack-placement-optimization
title: CreatureSpawn pack placement optimization (reintegrate 552548e0ac)
status: planned
priority: 20
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
spec-version: 1
---

## Why

Commit 552548e0ac ("CreatureSpawn: optimize pack placement loops (local change)") was a direct commit on `main` that optimized the `tryPlacePack` function in `Sources/SimulationCore/Session/CreatureSpawn.swift`. The optimization replaced nested `ClosedRange` loops (`-ring...ring`) with simple `while` loops and hoisted invariant computations to local variables, reducing Swift generic metadata overhead and closure captures. It was reverted by goal `revert-creature-spawn-direct-commit` because it bypassed the integration process (no goal, no review, no version bump). The optimization itself is still desirable — unit tests show CPU at 100% from long-running creature spawn processes — but it must be reintegrated through the proper goal cycle.

## Scope

Apply the optimization from 552548e0ac to `Sources/SimulationCore/Session/CreatureSpawn.swift` in the `tryPlacePack` function:

1. Replace nested `for dx in -ring...ring` / `for dy in -ring...ring` loops with explicit edge-by-edge `while` loops (top, bottom, left, right)
2. Hoist all invariant computations to locals before the loop: leader position, species dimensions, layout bounds, exclusion zones, liquid kind, spawn rules
3. Use indexed `while` loop for exclusion zone checks over a local array copy (avoid closure captures)
4. Inline floor, body, rules, distance, and fall-limit checks in the loop (no extra function calls per iteration)
5. Replace `for pos in memberPositions` with indexed `while` loop for placing pack members

## Changes

### File: Sources/SimulationCore/Session/CreatureSpawn.swift

**Function: `tryPlacePack` (lines ~566-671)**

Current implementation uses nested `ClosedRange` loops with `continue`/`break`:
```swift
var memberPositions: [CellPosition] = []
var ring = 1
while memberPositions.count < packSize - 1 {
    for dx in -ring...ring {
        for dy in -ring...ring {
            if max(abs(dx), abs(dy)) != ring { continue }
            // ... validation with multiple continue/break
        }
    }
    ring += 1
    if ring > 5 { break }
}
```

Optimized implementation uses explicit edge traversal with `while` loops:
```swift
let maxRing = 5
let spacing = packDef.spacing
let lx = leader.pos.x
let ly = leader.pos.y
let sWidth = species.width
let sHeight = species.height
let lWidth = layout.width - 1
let lHeight = layout.height - 1
let exclusionCount = exclusionZones.count
let exZones = exclusionZones  // local copy to avoid captures
let isLiquidKind = leader.entry.spawnRules.contains("inSlime") || leader.entry.spawnRules.contains("inWater")
let spawnRules = leader.entry.spawnRules

while memberPositions.count < packSize - 1 && ring <= maxRing {
    let r = ring
    let negR = -r
    
    // Top and bottom edges (dx varies, dy = -r and +r)
    var dx = negR
    while dx <= r {
        // Top edge: check position, validate, add if valid
        // Bottom edge: check position (if different from top), validate, add if valid
        dx += 1
    }
    if memberPositions.count >= packSize - 1 { break }
    
    // Left and right edges (dy varies, dx = -r and +r), skip corners
    var dy = negR + 1
    while dy <= r - 1 {
        // Left edge: check position, validate, add if valid
        // Right edge: check position, validate, add if valid
        dy += 1
    }
    if memberPositions.count >= packSize - 1 { break }
    ring += 1
}
```

**Placement loop replacement:**
```swift
// Current:
for pos in memberPositions {
    selected.append(CreatureSpawn(position: pos, kind: kind))
    kindSelectedCounts[kind] = (kindSelectedCounts[kind] ?? 0) + 1
}

// Optimized:
var i = 0
let memberCount = memberPositions.count
while i < memberCount {
    selected.append(CreatureSpawn(position: memberPositions[i], kind: kind))
    kindSelectedCounts[kind] = (kindSelectedCounts[kind] ?? 0) + 1
    i += 1
}
```

## Determinism Verification

The optimization must preserve bit-for-bit deterministic behavior:
- Same seed → identical spawn positions and kinds
- Existing test `testDeterminismAcrossSeedsBiomesLevels` validates this across 10 seeds × 8 biomes × 3 levels
- New test: add `testPackPlacementDeterministic` specifically for pack spawning with various pack sizes

## Edge Cases Covered

1. **Max ring limit (5)**: Loop terminates at ring 5 even if pack not fully placed
2. **Exclusion zones**: Indexed while loop over local array copy, no closure captures
3. **Floor check**: Inlined, checks full species width, respects liquid kind
4. **Body check**: Inlined, checks full species rect for empty cells
5. **Spawn rules**: Inlined via `satisfiesRules(spawnRules, pos, species, materialAt)`
6. **Distance from spawn pad**: Chebyshev ≥ 10, inlined
7. **Fall limit**: `my > fallLimit + 2`, inlined
8. **Corner deduplication**: Top/bottom edges include corners; left/right edges skip corners via `negR + 1` to `r - 1`
9. **Bottom edge duplicate avoidance**: Only process bottom edge if `my2 != my1` (when ring=0, but ring starts at 1 so always different)

## Test Plan

### Existing Tests (must pass)
- `testDeterminismAcrossSeedsBiomesLevels` - full determinism verification
- `testSpawnUniquenessAndSpacing` - no overlaps, cross-kind spacing ≥ 8
- `testPackSpawningAcrossBands` - pack clustering behavior
- `testExclusionZones` - exclusion zone compliance
- `testValidFloorsAndEmptyBodies` - floor/body validation

### New Focused Tests (to add)
1. `testPackPlacementDeterministic` - same seed produces identical pack member positions
2. `testPackPlacementMaxRing` - pack members stop at ring 5 even if not all placed
3. `testPackPlacementExclusionZones` - pack members respect exclusion zones
4. `testPackPlacementSingleMember` - packSize=1 returns true immediately (leader only)

### Benchmark (optional)
- Add benchmark comparing old vs new `tryPlacePack` in `SimBenchmarkMetricsTests`

## Risk Assessment

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Determinism regression | Low | High | Full test suite + new focused determinism test |
| Logic error in edge traversal | Medium | High | Manual trace of ring 1, 2, 5; unit tests |
| Missed corner/edge case | Low | Medium | Compare output with reference implementation on 1000 seeds |
| Performance regression | Low | Medium | Benchmark; original commit showed improvement |

## Rollback Plan

If tests fail or determinism is broken:
1. Revert changes in feature branch worktree
2. Run full test suite to confirm original behavior restored
3. Re-analyze optimization logic

## Acceptance Criteria

- [ ] `tryPlacePack` uses simple integer `while` loops only (no `ClosedRange`/`...` ranges)
- [ ] Invariant values hoisted to locals before the loop
- [ ] Exclusion zone checks use indexed `while` loop over local array copy
- [ ] Floor, body, rules, distance, fall-limit checks inlined in loop
- [ ] Pack member placement uses indexed `while` loop
- [ ] All existing tests pass (`swift test --parallel -c release`)
- [ ] New focused tests pass
- [ ] Determinism verified: same seed produces identical spawns before/after
- [ ] `merge-goal.sh` merges cleanly with minor version bump