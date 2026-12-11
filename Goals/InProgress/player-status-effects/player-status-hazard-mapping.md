---
id: player-status-hazard-mapping
title: Player material contact applies status effects
status: inprogress
priority: 26
complexity: 4
track: noita
depends: [player-status-effect-slots]
blocked-by: []
areas: [sim-rules, character]
runner: claude
group: player-status-effects
---

## Why

Player material contact deals HP damage on every tick (per touching cell for lava and acid, a flat 0.033 HP for fire, held in thousandths) with no status effects. Fire should apply burning, acid should apply poisoned, ice should apply frozen, and explosion should apply stunned. This makes material interactions *feel* distinct and creates the "everything is dangerous" loop from PLAN.md pillar 5. Depends on `player-status-effect-slots` for the slot and tick infrastructure.

## Scope

- In `CaveRun.advance` material damage section (after `advanceCreatures`, before fall damage), map hazardous material contact to status applications:
  - Fire/lava contact → apply `burning` (3s = 180 ticks, potency 5 DPS for fire; lava contact also applies burning per creature table conventions)
  - Acid contact → apply `poisoned` (4s = 240 ticks, potency 3 DPS)
  - Ice contact while wet → apply `frozen` (2s = 120 ticks, potency 0; movement/attack block comes from the tick pipeline)
  - Explosion damage → apply `stunned` (1s = 60 ticks, potency 0)
- Status application uses the refresh rule (`max` on remainingTicks/potency) so re-exposure extends rather than stacking
- Existing raw HP damage from materials continues to apply (statuses are additive, not a replacement)
- Fire immunity perk (`perkFireImmunity`) blocks fire/lava/acid damage and status application, consistent with current behavior
- Explosion immunity perk (`perkExplosionImmunity`) blocks explosion status

Out of scope:
- Spread of burning to adjacent flammable cells — follow-up goal
- Shatter on hit while frozen — follow-up goal
- Wet status from water contact — follow-up goal (frozen requires wet as a precondition)
- Creature status mapping (already implemented)

## Acceptance

- [ ] Standing in fire for ≥1 tick applies `burning` (180 ticks, potency 5)
- [ ] Standing in acid for ≥1 tick applies `poisoned` (240 ticks, potency 3)
- [ ] Standing on ice while wet applies `frozen` (120 ticks)
- [ ] Point-blank explosion applies `stunned` (60 ticks)
- [ ] Re-exposure to the same hazard refreshes duration via `max` rule (does not stack)
- [ ] Fire immunity perk blocks fire/lava/acid status application
- [ ] Explosion immunity perk blocks explosion `stunned`
- [ ] Raw HP damage from materials still applies alongside statuses
