---
id: projectile-creature-interaction
title: Projectiles damage, knock back, and apply status to creatures
status: planning
priority: 20
track: noita
depends: [projectile-entities, creature-species-framework, creature-defenses-and-status, health-damage-system]
areas: [sim-rules, spells, entities]
---

## Why

PLAN.md pillars 2 (Spellcraft) and 3 (Hostile caves) require projectiles to actually harm creatures. `projectile-entities` (p18) and `creatures` (p35) exist but projectiles pass through creatures without effect. No combat loop exists: player cannot kill enemies, enemies cannot be damaged by spells. This is the core combat mechanic.

## Scope

- **Hit detection** (in `ProjectileEntity.advance`):
  - After material collision check, test AABB vs creature hitboxes (from `CreatureSpecies.hitbox`)
  - Piercing projectiles: continue after hit (max `pierceCount`); non-piercing: destroy on first hit
  - Friendly fire: `ownerId` check (0 = world, skip if same faction)
- **Damage application** (via `HealthDamageSystem`):
  - Base damage = `blueprint.baseDamage + entity.damageBonus`
  - Armor reduction: `damage = max(1, damage - creature.armor)` (from `creature-defenses-and-status`)
  - Damage type: `Physical | Fire | Acid | Electric | Explosion | Magic` (from `ProjectileBlueprint.damageType`)
  - Weakness/resistance: `CreatureSpecies.damageMultipliers[DamageType]`
  - Call `HealthDamageSystem.applyDamage(creatureId, damage, type, source: .projectile)`
- **Knockback**:
  - Velocity impulse = `projectile.velocity.normalized * knockbackForce * (1.0 / creature.mass)`
  - Applied to `Creature.velocity` (new field); decays over ticks
  - Large creatures: reduced knockback; flying creatures: airborne knockback
- **Status effects** (via `creature-defenses-and-status`):
  - Fire projectile → `Burning` (ticks, damage/tick, spreads to nearby materials)
  - Acid projectile → `Corroded` (armor reduction, acid trail on movement)
  - Electric projectile → `Stunned` (movement disabled, attacks disabled)
  - Magic projectile → `Polymorphed` (transform to sheep, duration)
- **Death handling**:
  - `health ≤ 0` → `state = .dead`, spawn `DeathEvent`
  - `gold-pickups` (p40) drops gold at position
  - `creature-corpse-loot-carry` (p42) drops corpse for loot
  - `explosion-propagation` if death explosion flag
- **Integration**:
  - `audio-creature` plays hit/death sounds
  - `GPUParticleSystem` blood/hit particles
  - `run-summary` (p44) tracks kills

## Acceptance

- Fire Bolt → crawler catches fire, takes damage over time, dies, drops gold
- Chainsaw → basher hit multiple times, armor reduces damage, knockback pushes it back
- Electric projectile → crystalstalker stunned for 60 ticks, vulnerable
- Acid projectile → emberwing corroded, armor melts, leaves acid trail
- Piercing projectile → hits 3 scuttlers in line, each takes full damage
- Friendly fire: player's projectile doesn't hurt player (ownerId check)
- Deterministic: same seed, same fight → identical health, position, death tick
- Sandbox scenario `ProjectileCreatureCombat` — player vs 5 creature types, all die in 3000 ticks