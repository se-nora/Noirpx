---
id: player-typed-damage
title: Player typed damage routing for status triggers
status: inprogress
priority: 48
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
runner: claude
group: health-damage-system
---

## Why

`CaveRun` player damage is currently flat and untyped: fire/lava/acid deal 1 damage per tick, contact/explosion/fall deal flat amounts, with no `DamageType` attached. Creatures already have a full typed damage pipeline using `DamageType` for status side-effects. The player should map each `DamageCause` to a `DamageType` so that status effects (burning, poisoned, stunned) can trigger from the correct damage type. **M4 scope is flat HP damage only** — no player `ResistanceProfile`, armor, or resistance multipliers (perks provide immunity; full profiles are M5).

## Scope

- Map each `DamageCause` → `DamageType` for status triggering only:
  - `fire` / `lava` → `DamageType.fire` (triggers burning)
  - `acid` → `DamageType.acid` (triggers poisoned)
  - `contact` / `fallDamage` / `fellBelowLimit` / `fallingIce` → `DamageType.physical` (no status)
  - `explosion` → `DamageType.explosive` (triggers stunned)
- Keep flat HP damage per existing design (1/tick for fire/lava/acid, flat amounts for others)
- Keep `damageProtectionTimer` (30 ticks) as the invincibility gate between damage events
- Fire immunity perk (`perkFireImmunity`) continues to block fire/lava/acid damage and status
- Explosion immunity perk (`perkExplosionImmunity`) blocks explosion damage and stunned
- All deterministic: same damage sequence = same health trajectory

## Acceptance

- `DamageCause.fire`/`lava` maps to `DamageType.fire`; `DamageCause.acid` maps to `DamageType.acid`; `DamageCause.contact`/`fallDamage`/etc. map to `DamageType.physical`; `DamageCause.explosion` maps to `DamageType.explosive`
- Player takes flat HP damage (unchanged amounts) — no resistance multipliers, no armor absorption
- `damageProtectionTimer` prevents same-tick double damage (material + fall)
- Damage clamps health at 0; `causeOfDeath` set on death
- Deterministic replay test: identical damage sequence produces identical health timeline
- No presentation-layer mutation; all via `CaveRun` state