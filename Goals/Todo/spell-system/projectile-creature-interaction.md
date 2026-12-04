---
id: projectile-creature-interaction
title: Projectile creature interaction
status: todo
priority: 45
complexity: 5
track: noita
depends: [projectile-physics, health-damage-system]
blocked-by: []
areas: [sim-rules, spells]
group: spell-system
---

## Why

Projectiles can move and hit materials, but cannot yet hurt creatures. PLAN.md M4 requires projectile spells to fight creatures: hit → apply damage → creature dies. Core damage (hit→damage→die) is M4 required; status and knockback are M4 stretch, deferred to a follow-up after `creatures` and `health-damage-system` mature.

## Scope

On projectile impact with a creature:
- Resolve a hit and apply damage via `health-damage-system`.
- Creature dies when health reaches zero (core M4 required).
- Status application and knockback are stretch/follow-up (not in this goal).
- Deterministic: same seed + inputs = bit-identical damage outcomes.

Out of scope: creature status effects, knockback, creature AI reactions (follow-up goals), rendering.

## Acceptance

- [ ] Projectiles damage creatures on hit via health-damage-system.
- [ ] Creatures die when damage depletes health (hit → damage → die).
- [ ] Same seed + inputs = bit-identical damage/death outcomes.
- [ ] No presentation-layer mutation of simulation state.
- [ ] `swift test --parallel -c release` passes on integration.