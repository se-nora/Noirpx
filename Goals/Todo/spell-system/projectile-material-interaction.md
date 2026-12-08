---
id: projectile-material-interaction
title: Projectile material interaction
status: todo
priority: 40
complexity: 6
track: noita
depends: [projectile-physics, material-property-catalog]
blocked-by: []
areas: [sim-rules, spells]
runner: claude
group: spell-system
---

## Why

Projectiles move (projectile-physics) but do not yet interact with the material grid: no destruction, no footprint placement, no explosions. PLAN.md's M4 loop requires projectiles to collide with materials and shape the world (digging, explosions, fire/lava spread). `ProjectileBlueprint.primaryMaterial`/`secondaryMaterial` and the footprint already exist; they need to be applied on impact.

## Scope

On projectile impact with the material grid:
- Destroy/dig soft cells along the impact footprint per `primaryMaterial`/`secondaryMaterial`.
- Place the footprint material on impact.
- Trigger explosions where the blueprint defines them.
- Respect material-property-catalog (diggability, flammability, etc.).
- Deterministic: same seed + inputs = bit-identical world changes.

Out of scope: creature damage (already on `main`), status effects on materials (follow-up), rendering/particles.

## Acceptance

- [ ] Projectiles collide with the material grid and stop/dig on impact.
- [ ] Impact places the footprint material (primary/secondary).
- [ ] Explosions trigger per blueprint definition.
- [ ] Material catalog properties (diggable, flammable) are respected.
- [ ] Deterministic replay: same seed + inputs = bit-identical material changes.
- [ ] No presentation-layer mutation of simulation state.
- [ ] `swift test --parallel -c release` passes on integration.