---
id: character-liquid-coupling
title: Character pushed by liquid currents
status: todo
priority: 30
complexity: 8
runner: claude
track: noita
depends: [material-reactions, liquid-flow-velocity-exploration]
blocked-by: [material-reactions]
areas: [character, sim-rules]
group: character-controller
---

## Why

Noita's liquids have velocity fields that push the player. This couples character movement to the material simulation's flow dynamics. Requires a liquid flow-velocity query per cell. `material-reactions` (merged)
did not provide one and nothing on `main` exposes liquid flow yet;
`liquid-flow-velocity-exploration` designs it and writes the goal(s) that
implement it, which this goal will depend on.

## Scope

Add liquid current coupling to `FixtureCharacter.advance`:

### Simulation Interface
- New query: `Simulation.liquidVelocity(at: CellPosition) -> FixedPoint` (Q8 cells/tick)
- Returns (0, 0) for non-liquid cells; for liquids, returns flow velocity from material step
- Only active for materials with `Material.hasFlowVelocity == true` (water, lava, blood, slime, oil, acid, steam, magicLiquid)

### Character Integration
- After character vertical movement, sample liquid velocity at character body center (or feet center)
- Apply drag: `character.velocity += liquidVelocity * dragFactor` (dragFactor = 0.25 Q8 = 64)
- Clamp added velocity to `maxLiquidPush = 4` quarter-cells/tick (1 cell/tick)
- Only applies when character is NOT grounded (airborne or clinging)
- Liquid velocity is deterministic from simulation state (no RNG)

### Determinism
- Liquid velocity derived from simulation tick state; same seed + inputs = bit-identical
- No new RNG consumption

## Acceptance

- Character pushed by flowing water/lava/blood/slime/oil/acid/steam/magicLiquid
- Push magnitude scales with liquid flow velocity (from material sim)
- Max push capped at 1 cell/tick
- Only affects airborne/clinging character (not grounded)
- Deterministic replay test passes
- Uses the liquid flow-velocity query defined by `liquid-flow-velocity-exploration`
- No presentation-layer mutation