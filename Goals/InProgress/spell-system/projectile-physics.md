---
id: projectile-physics
title: Projectile physics
status: inprogress
priority: 25
track: noita
depends: [wand-casting-core]
blocked-by: []
areas: [sim-rules, spells]
group: spell-system
---

## Why

Projectiles exist as entities (projectile-entities, 0.40.0) and `ProjectileBlueprint` already carries speed, gravityFactor, range, and flags (pierce exists), but there is no general projectile simulation loop applying velocity, gravity, bounce, or pierce. `bounce` and `friendlyFire` flags are M4 scope and still missing from `ProjectileBlueprint.Flags`. Deterministic, tick-locked projectile motion is required before material and creature interactions can be built.

## Scope

Simulate projectiles each fixed tick:
- Integrate position from velocity (Q8), apply gravityFactor per tick².
- Clamp to maxRange; expire projectiles out of bounds / past lifetime.
- Honor `pierce` (pass through) vs stop-on-impact.
- Add `bounce` and `friendlyFire` flags to `ProjectileBlueprint.Flags`; implement bounce off solid cells and friendly-fire hit rules.
- Keep simulation deterministic: same seed + inputs = bit-identical paths.

Out of scope: material destruction/explosions (projectile-material-interaction), creature damage (projectile-creature-interaction), recoil (recoil-application), rendering.

## Acceptance

- [ ] `bounce` and `friendlyFire` flags added to `ProjectileBlueprint.Flags`.
- [ ] Projectiles integrate velocity + gravity each tick and expire at range/bounds.
- [ ] Pierce passes through; non-pierce stops on first impact.
- [ ] Bounce reflects off solid cells per flag; friendlyFire governs hits on own projectiles/character.
- [ ] Deterministic replay: same seed + inputs = bit-identical paths.
- [ ] No presentation-layer mutation of simulation state.
- [ ] `swift test --parallel -c release` passes on integration.