---
id: material-velocity-pressure
title: Material velocity, terminal velocity, and velocity-based pressure system
status: inprogress
priority: 5
track: sim-engine
depends: []
blocked-by: []
areas: [sim-engine]
---

## Why

Currently material movement (powders, liquids, gases) is purely discrete per-tick: a cell either moves to an adjacent cell or doesn't. There's no concept of velocity, momentum, or continuous acceleration. This limits realism and prevents behaviors like:

- Materials accelerating under gravity until terminal velocity
- High-velocity materials penetrating further or displacing more aggressively
- Pressure propagation based on kinetic energy / velocity delta rather than just static "height of pile"
- Materials with different terminal velocities (sand vs water vs gold)

**Desired model:**
- Each cell has a velocity vector (x, y) in sub-cell units per tick (e.g., Q8 fixed-point = 1/256 cell per tick)
- Gravity accelerates velocity.y each tick (configurable per material)
- Terminal velocity caps maximum fall speed per material
- Pressure = velocity delta between this cell and the cell below (or neighbor)
- High pressure → horizontal displacement, or velocity transfer if direction is free

## Scope

**Core data structures (new):**
- `Sources/SimulationCore/Session/SimulationChunk.swift` (or extend `SimulationChunk` in `Simulation.swift`): add `velocities: COWArray<CellVelocity>` parallel to `cells`
- `Sources/SimulationCore/Session/CellVelocity.swift` — already exists for audio; reuse/extend for material velocity (Q8 FixedPoint x, y)

**Material definitions (extend):**
- `Sources/SimulationCore/Materials/MaterialBehavior.swift` or per-material files: add `gravityFactor: Int` (Q8, default 256 = 1 cell/tick²), `terminalVelocity: Int` (Q8, default varies: sand ~512, water ~768, gas ~1024)

**Simulation step changes:**
- `Simulation.advance()` material pass:
  1. **Gravity phase**: for each acting cell, `velocity.y = min(velocity.y + gravityFactor, terminalVelocity)`
  2. **Pressure phase**: compute pressure = velocity delta to neighbor(s); propagate/share
  3. **Movement phase**: convert velocity to candidate destinations (sub-cell → discrete cell steps), resolve with existing `MovingBehavior.destinations()` / `resolve()` but velocity-aware

**Pressure system:**
- For each cell with velocity, compute `pressureDown = velocity.y - velocityBelow.y` (if below occupied)
- If `pressureDown > pressureThreshold` and below is occupied:
  - Share pressure with left/right neighbors: `pressureSide = pressureDown / 2`
  - If side cell free → displace there (horizontal move)
  - If side cell occupied but displaceable (liquid) → attempt displacement
- If pressure very high (`> highPressureThreshold`) AND target direction free:
  - Add pressure to velocity in that direction (accelerate sideways)
  - This models "squirting" out under high pressure

**Files to modify/create:**
- `Sources/SimulationCore/Session/Simulation.swift` — add velocity arrays, integrate gravity/pressure/movement phases
- `Sources/SimulationCore/Session/SimulationChunk.swift` (or inline) — velocity storage
- `Sources/SimulationCore/Materials/MaterialBehavior.swift` — add `gravityFactor`, `terminalVelocity` properties
- `Sources/SimulationCore/Materials/*Behavior.swift` — per-material gravity/terminalVelocity overrides
- `Sources/SimulationCore/Materials/MovingBehavior.swift` — velocity-aware destination/resolution
- `Sources/SimulationCore/Materials/MaterialMovement.swift` — pressure-based displacement logic

## Acceptance

- **Gravity acceleration:** Sand dropped from height accelerates each tick until terminal velocity (~2 cells/tick)
- **Terminal velocity:** Different materials have different max speeds (sand < water < gas)
- **Pressure displacement:** Tall sand pile base spreads horizontally due to pressure (velocity delta), not just static height count
- **High-pressure squirting:** Water under high pressure (deep column) shoots sideways when gap opens
- **Deterministic:** Same seed → identical velocity values and movement (fixed-point arithmetic)
- **No regression:** Existing `CornerPileAvalancheTests`, `LiquidDensityTests`, `MaterialMovementTests` pass
- **Performance:** Velocity array adds ~8 bytes/cell; tick budget stays within current limits (profile with 10k active cells)

## Verification

Manual:
1. Drop single sand particle from y=200 → watch velocity increase each tick until terminal, then constant speed
2. Pour water into deep U-tube → pressure equalizes, water shoots up other side
3. Spawn 100×100 sand cube → base spreads faster/wider due to velocity-based pressure

Automated:
- Add test: `testMaterialVelocityAcceleration` — single cell falls, velocity increases by gravityFactor each tick until terminalVelocity
- Add test: `testMaterialTerminalVelocity` — verify sand terminal ~512, water ~768 (Q8)
- Add test: `testVelocityPressureDisplacement` — column of sand on solid floor, bottom cell velocity.y > 0, verify horizontal pressure displacement
- Keep all existing sim-engine tests passing