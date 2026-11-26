---
id: character-controller
title: Character controller
status: planning
priority: 50
track: noita
depends: []
blocked-by: []
areas: [sim-rules, character]
group: ""
---

## Why

PLAN.md pillar 1 lists "character controller (not yet queued)" as a missing core feature. The current `CaveRun` has a basic character position and health but no movement, jumping, climbing, or interaction logic. A proper character controller enables player agency: movement, jumping, climbing, material interaction (dig, paint, kick), and responds to simulation forces (explosions, rigid bodies, liquid flow).

## Scope

Implement a deterministic character controller as part of the simulation step:
- State: position (sub-cell), velocity, grounded/clinging/airborne flags, stamina, input buffer
- Movement: walk, jump, variable-height jump, wall-cling, climb, slide down walls
- Material interaction: dig (remove cells), paint (place material from inventory), kick (impulse to rigid bodies/material)
- Simulation coupling: pushed by explosions, rigid bodies, liquid currents; takes contact damage from creatures/hazards
- All updates happen in the fixed tick; rendering interpolates

Out of scope: spell casting (separate goal), inventory UI, animation state machine (presentation layer).

## Acceptance

- Character moves left/right, jumps, wall-clings, and climbs in a deterministic replay given identical inputs
- Dig/paint/kick actions modify the material grid through simulation commands
- Explosion impulses and rigid body collisions move the character; same seed + inputs = bit-identical trajectory
- Contact damage from creatures, fire, lava, acid, fall damage all apply correctly
- No direct mutation of simulation state from presentation layer