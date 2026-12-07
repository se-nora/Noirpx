---
id: health-damage-system
title: Unified health, damage, armor, and status system for player and creatures
status: planning
priority: 16
track: noita
depends: [player-health, player-status-effect-slots, creature-defenses-and-status, player-typed-damage]
areas: [sim-rules, character, entities]
---

## Why

PLAN.md pillars 4 (Descent/run structure) and 5 (Survival kit) require a unified health/damage system. `player-health` (p16, done) added basic HP, `creature-defenses-and-status` (p37, done) added creature armor/status, but no single `HealthDamageSystem` routes all damage sources (material, projectile, explosion, contact, fall) through consistent armor, resistance, status application, and death handling for both player and creatures. Without it, combat and hazards are disconnected.

## Scope

- **HealthDamageSystem** (new `SimulationCore` type, used by `CaveRun` and `StreamedRun`):
  - `applyDamage(target: DamageTarget, amount: Int, type: DamageType, source: DamageSource, position: CellPosition)`
  - `DamageTarget = .player | .creature(UInt64) | .entity(UInt64)` (for future destructibles)
  - `DamageType = Physical | Fire | Acid | Electric | Explosion | Magic | Fall | Crushing`
  - `DamageSource = Material | Projectile | Explosion | Contact | Fall | World`
- **Armor & resistance** (unified for player and creatures):
  - `effectiveDamage = max(1, amount - armor)` (armor from `PlayerState.armor` or `Creature.armor`)
  - Resistance multiplier: `PlayerState.resistances[DamageType]` / `CreatureSpecies.damageMultipliers[DamageType]`
  - `finalDamage = Int(Float(effectiveDamage) * resistance)`
- **Status application** (delegates to `PlayerStatusEffectSlots` / `Creature.statuses`):
  - `Fire` → `Burning` (damage/tick, spreads to adjacent flammable materials)
  - `Acid` → `Corroded` (armor -1/tick, leaves acid on movement)
  - `Electric` → `Stunned` (no movement/attack, duration)
  - `Explosion` → `Concussed` (movement speed -50%, aim shake)
  - `Magic` → `Polymorphed` / `Confused` / `Levitating` (via `levitation-flasks`)
  - `Material` contact → material-specific (lava→Burning, acid→Corroded, poison→Poisoned)
- **Health modification**:
  - `heal(target, amount)` — caps at maxHealth; triggers `HealEvent`
  - `setMaxHealth(target, newMax)` — for perks, level-ups
- **Death**:
  - Player: `AppScreen = .died`, `RunSummary` generated, save slot marked dead
  - Creature: `state = .dead`, `DeathEvent` → gold drop, corpse, experience
  - Entity: removed, debris spawned
- **Events** (for audio, UI, replay):
  - `DamageEvent(target, amount, type, source, position)`
  - `HealEvent(target, amount)`
  - `DeathEvent(target, killerId?, position)`
  - `StatusAppliedEvent(target, status, duration)`
- **Integration**:
  - `CaveRun.advance` → material contact damage (lava, fire, acid, poison gas)
  - `ProjectileEntity.advance` → `projectile-creature-interaction`
  - `explosion-propagation` → explosion damage
  - `character-controller` → fall damage, contact damage
  - `flasks` (p42) → drinking heals/applies status
  - `perks` (p55) → maxHealth, resistances, armor

## Acceptance

- Player stands in lava → Burning applied, HP drops 5/tick, death at 0, run ends
- Creature hit by fire projectile → Burning, takes damage, armor reduces initial hit
- Player drinks health flask → heal event, HP restored, capped at max
- Explosion at player position → Explosion damage + Concussed status, knockback
- Fall from 50 cells → Fall damage (height-based), no armor reduction
- All damage sources produce `DamageEvent` with identical structure (deterministic replay)
- `player-status-replay-test` (p31) passes: same seed, same hazards → identical health timeline
- Sandbox scenario `HealthDamageSystem` — player vs all damage types in 1500 ticks