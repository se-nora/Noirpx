---
id: character-liquid-coupling
title: Character pushed by liquid currents
status: inprogress
priority: 30
complexity: 8
runner: claude
track: noita
depends: [liquid-chunk-flow-field]
blocked-by: [liquid-chunk-flow-field]
areas: [character, sim-rules]
group: character-controller
---

## Why

Noita's liquids have velocity fields that push the player. This couples character movement to the material simulation's flow dynamics. Requires a liquid flow-velocity query per cell.
`liquid-chunk-flow-field` implements the per-chunk flow field and the `SimulationSnapshot.liquidVelocity(at:)` query.
This goal depends on it.

## Scope

Add liquid current coupling to `FixtureCharacter.advance`:

### Simulation Interface
- New query: `SimulationSnapshot.liquidVelocity(at: CellPosition) -> FlowVelocity` (Q8 cells/tick)
- Returns (0, 0) for non-liquid cells; for liquids, returns mean displacement of moved liquid cells in the chunk this tick
- Active for liquid materials: water, lava, blood, slime, oil, acid, steam, magicLiquid (via `material.isLiquid`, no `hasFlowVelocity` flag)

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
- Uses the liquid flow-velocity query defined by `liquid-chunk-flow-field`
- No presentation-layer mutation

## Result
