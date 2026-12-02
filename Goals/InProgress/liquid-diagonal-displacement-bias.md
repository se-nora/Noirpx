---
id: liquid-diagonal-displacement-bias
title: Fix liquid diagonal & displacement bias — down-left/down-right and displacement must be symmetric
status: inprogress
priority: 3
track: sim-engine
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

The previous `liquid-horizontal-bias-bugfix` only addressed same-Y horizontal moves. Two deeper biases remain:

1. **Diagonal bias**: `LiquidMovementBehavior.offsets()` returns `[(0,-1), (direction,-1), (-direction,-1), ...]`. Each cell gets a random `direction` (±1) per tick, so it consistently tries down-right first (if direction=1) or down-left first (if direction=-1). Noita: down-left and down-right should be **randomly ordered each attempt**, not tied to a per-cell direction flag.

2. **Displacement bias**: `MaterialMovement.displacedLiquidDestination()` line 14: `for dx in [direction, -direction]` — when liquid pushes into another liquid, it tries the `direction` side first. Same issue: per-cell directional preference leaks into displacement.

**Result:** Water still "prefers" one diagonal side and one displacement side per cell, creating visible asymmetric flow patterns (e.g., water consistently spreads more to one side of a pool).

## Scope

**Files to modify:**
- `Sources/SimulationCore/Materials/LiquidMovementBehavior.swift` — override `destinations()` to shuffle diagonal and horizontal candidates independently of `direction`
- `Sources/SimulationCore/Materials/MaterialMovement.swift` — `displacedLiquidDestination`: try both sides in random order, not `direction` order
- `Sources/SimulationCore/Materials/MovingBehavior.swift` — consider making `resolve()` shuffle equal-priority destinations (or handle in liquid-specific override)

**Algorithm:**
For liquids, destination priority should be:
1. Down (always first)
2. Down-left / down-right (random order each call)
3. Left / right (random order each call)

Displacement: when pushing sideways, try left/right in random order.

**Implementation approach:** Override `destinations(source:direction:canVisit:material:)` in `LiquidMovementBehavior` to build the candidate list with proper random ordering, ignoring the `direction` parameter for diagonal/horizontal ordering (use `direction` only for powders' diagonal priority if needed).

## Acceptance

- **Visual symmetry:** Water poured into a symmetrical container levels perfectly — no persistent left/right tilt
- **Diagonal spread:** Water falling onto a flat surface spreads equally left/right diagonally
- **Displacement symmetry:** Water pushing into water displaces equally left/right
- **No regression:** Liquids still flow down first, displace oil correctly, don't get stuck
- **Deterministic per seed:** Same seed → same result (randomness derived from simulation RNG, not system RNG)

## Verification

Manual:
1. Dig a symmetrical U-pit, pour water from center → surface stays level
2. Pour water on flat solid floor → spreads symmetrically in both directions
3. Fill a chamber with water, add more at center → displacement ripples symmetrically

Automated:
- Add test: `testWaterDiagonalSymmetry` — flat floor, water source at center, after N ticks left/right extent difference < 5%
- Add test: `testWaterDisplacementSymmetry` — water column pushing into water pool, measure left/right displacement balance
- Keep existing `MaterialMovementTests` and `LiquidDensityTests` passing
