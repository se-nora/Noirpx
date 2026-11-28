---
id: player-status-effects
title: Player status effects
status: planning
priority: 38
track: noita
depends: [character-controller]
blocked-by: []
areas: [sim-rules, character]
---

## Why
Fire, acid, lava, poison gas exist but player only takes raw HP. Status effects (burning, poisoned, frozen, stunned) make material interactions *feel* distinct and create the "everything is dangerous" loop. `health-damage-system` in Planning bundles this but depends on `character-controller`; status effects can deliver first.

## Scope
- `StatusEffect` component: type, duration, intensity, source
- Per-tick application: burning (fire DOT + spread), poisoned (acid DOT), frozen (slow + brittle shatter), stunned (input lock)
- Immunity/resistance multipliers per damage type
- Visual state flags for renderer
- Deterministic tick-down and expiry

## Acceptance
- [ ] Standing in fire applies `burning` (3s, 5 DPS), spreads to adjacent flammable cells
- [ ] Submerged in acid applies `poisoned` (4s, 3 DPS)
- [ ] Frozen water contact applies `frozen` (2s, slow + shatter on hit)
- [ ] Point-blank explosion applies `stunned` (1s, no input)
- [ ] Identical exposure sequence = identical effect timeline (replay test)