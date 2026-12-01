---
id: wand-casting-core
title: Wand casting core
status: inprogress
priority: 20
track: noita
depends: []
blocked-by: []
areas: [sim-rules, spells]
group: spell-system
---

## Why

`WandController.castSpell` is a stub: wands have stats (wand-stats, 0.47.0) and projectiles exist (projectile-entities, 0.40.0), but there is no real cast evaluation turning input into a spawned projectile. Casting is the entry point of the spell system and must be deterministic (per-wand SplitMix64 RNG) before physics, recoil, or interactions can build on it.

## Scope

Evaluate a cast from wand stats and input:
- Read equipped wand stats: cast delay, recharge time, spread, mana cost, capacity.
- Spend mana, enforce cooldown/recharge between casts.
- Apply spread to aim direction.
- Spawn the projectile via `Simulation.spawnProjectile` with per-wand SplitMix64 RNG so the same seed + inputs spawn bit-identical projectiles.
- Expose a cast event so recoil can consume it.

Out of scope: wand UI, spell book UI, modifier application (belongs to spell-modifier-* goals), recoil application (belongs to recoil-application).

## Acceptance

- [ ] Character can equip a wand and cast spells on input; a projectile spawns.
- [ ] Wand stats (cast delay, recharge, spread, mana, capacity) affect casting behavior.
- [ ] Same wand + seed + inputs = bit-identical projectile spawn (deterministic RNG).
- [ ] Cast event is emitted for consumers (e.g. recoil).
- [ ] No presentation-layer mutation of simulation state.
- [ ] `swift test --parallel -c release` passes on integration.