---
id: character-controller
runner: claude
title: Character controller
status: todo
priority: 50
complexity: 3
epic: player
depends: [character-dig, character-kick, character-input-buffer, character-coyote-time, character-wall-climb, character-stamina, character-liquid-coupling, character-paint-inventory]
blocked-by: []
areas: [sim-rules, character]
group: character-controller
---

## Why

PLAN.md pillar 1 lists "character controller (not yet queued)" as a missing core feature. The current `CaveRun` has basic movement, jumping, step-up, levitation, and damage but lacks wall-cling/climb, dig action, kick action, input buffering, stamina, liquid current coupling, and paint-from-inventory. A complete character controller enables full player agency: movement, jumping, climbing, material interaction (dig, paint, kick), and responds to simulation forces (explosions, rigid bodies, liquid flow).

This parent goal tracks the full feature set. Sub-goals deliver the smallest coherent slices for M4 (Noita-like core loop) and beyond.

## Scope

**M4 Minimum (first three sub-goals):**
- Dig action: remove cell at cursor within flask reach
- Kick action: forward impulse to rigid bodies/material
- Jump input buffer (5 frames)

**Post-M4 (follow-up sub-goals):**
- Wall-cling, climb, slide down walls (with stamina cost)
- Stamina resource (separate from levitation energy)
- Liquid current coupling (pushed by flowing materials)
- Paint from material inventory (palette + flask UI)

All updates happen in the fixed tick; rendering interpolates. No direct mutation of simulation state from presentation layer.

Out of scope: spell casting (separate goal), animation state machine (presentation layer).

## Acceptance

- All sub-goals merged and passing checks
- Character moves left/right, jumps, wall-clings, and climbs in deterministic replay given identical inputs
- Dig/kick/paint actions modify the material grid through simulation commands
- Explosion impulses and rigid body collisions move the character; same seed + inputs = bit-identical trajectory
- Contact damage from creatures, fire, lava, acid, fall damage all apply correctly