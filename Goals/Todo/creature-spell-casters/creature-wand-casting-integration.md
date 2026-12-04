---
id: creature-wand-casting-integration
title: Creature wand casting integration (CaveRun)
status: todo
priority: 33
complexity: 5
track: noita
depends: [creature-wand-casting-core, projectile-creature-interaction]
blocked-by: []
areas: [entities, spells, sim-rules]
group: creature-spell-casters
---

## Why

A caster creature that can't actually spawn projectiles into the world is just a turret with stats. This goal wires the caster's WandController into CaveRun so projectiles spawn, fly, collide with materials, and damage the player through the existing hit pipeline.

## Scope

### In this slice

1. **CaveRun creature tick wiring** — for each alive creature with `wandController != nil`, call `wandController.tick()` each tick; convert `PendingCast[]` to `Creature.ProjectileSpawn[]` and append to `pendingProjectiles`.
2. **Projectile spawn from caster** — existing `spawnProjectile(blueprint:origin:target:ownerId:)` path handles the rest (flight, gravity, collision, material footprint, hit detection).
3. **Player damage** — enemy projectile hits player body via `lastProjectilePaths` → `character.applyDamage()` → health reduction; `lastDamageCause = .projectile`; death → `outcome = .died`.
4. **Deterministic fixture** — test fixture with caster + player; asserts player takes damage within N ticks of LOS; digest identical across two runs.

### Out of scope

- Wand editing UI for enemies — enemies get hardcoded wand loadouts from species catalog.
- Boss spellbooks, multiple spell types per creature — single species, single wand loadout for this slice.
- Knockback, status effects on hit — `projectile-creature-interaction` stretch goal.

## Acceptance

- Caster creature "hexmage" spawned at fixed position fires firebolt at player within 60 ticks of LOS.
- Player health decreases after enemy projectile hit; `lastDamageCause == .projectile`.
- Enemy projectile deposits fire material on terrain impact (uses projectile-material-interaction path).
- `sessionDigest` identical across two runs of the same seed for 300 ticks.
- Test asserts projectile path cells overlap terrain and deposit `.fire` cells at impact.

## Evidence Required

- `swift test --filter CasterIntegrationTests` passes.
- Visual confirmation (screenshot sequence) of projectile flight in Cave Run.
