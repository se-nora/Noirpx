---
id: character-kick
title: Character kick action
status: inprogress
priority: 50
complexity: 5
track: noita
depends: [character-dig]
blocked-by: []
areas: [character]
runner: claude
group: character-controller
---

## Why

Physical interaction (kick) enables spell recoil, creature knockback, and pushing rigid bodies/debris. The rigid body system already supports character contact impulses (enqueued by `CaveRun` after character advance); this adds a player-initiated forward kick.

## Scope

Add a `kick` input to `CaveRun.advance` that applies an impulse to rigid bodies and movable material in a forward-facing rectangle:

- **Trigger**: Pressed kick input (separate from dig/paint)
- **Area**: Rectangle in front of character (width: character width, height: character height, offset 1 cell forward)
- **Targets**: 
  - Rigid bodies overlapping the rectangle → enqueue `RigidBodyCommand.applyImpulse` for next tick (magnitude: configurable, e.g., 512 Q8 = 2 cells/tick)
  - Movable material (sand, water, oil, etc.) in rectangle → enqueue `SimulationCommand` to apply velocity impulse (future: material velocity field)
- **Direction**: Away from character center (horizontal for grounded, aimed for airborne)
- **Cooldown**: 15 ticks (prevents spam)
- **Determinism**: Same seed + inputs = bit-identical; uses existing `enqueueCharacterContactImpulse` path for rigid bodies

## Acceptance

- Kick applies impulse to rigid bodies in front-facing rect; same seed + inputs = bit-identical
- Kick cooldown prevents spam (15 ticks)
- Deterministic replay test passes
- `health-damage-system` (creature knockback) and `spell-system` (spell recoil) can consume the same impulse path
- No presentation-layer mutation; all via `CaveRun` commands