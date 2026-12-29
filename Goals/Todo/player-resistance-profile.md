---
id: player-resistance-profile
title: Apply a ResistanceProfile to player damage
status: todo
priority: 70
complexity: 3
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
runner: claude
refinement-costs: 1.83
refinement-costs-general-purpose: 1.35
refinement-costs-manager: 0.48
---

## Why

PLAN.md M5 (run structure and perks) and the typed player damage goal: creatures
scale damage through `ResistanceProfile` while player immunities are separate
checks. After this change player damage passes through the same profile type.
Nothing changes in play; later perks and gear can give partial resistance.

## Scope

- `CaveRun` derives the player's `ResistanceProfile` from the character flags
  (no new saved state): `perkFireImmunity` gives `.fire` 0 and `.acid` 0,
  `perkExplosionImmunity` gives `.explosive` 0. Everything else is 1.0.
  `StreamedRun` passes an empty profile unless it has these immunities by then,
  in which case it uses the same derivation.
- `PlayerVitals.damage` applies it on its single path, by
  `cause.damageType`: resistance first, then `DamageScale`.
  - Multiplier 1.0: the integer passes through unchanged, with no floating
    point.
  - Multiplier 0: no health change and no `lastDamageCause`.
  - Otherwise: round half away from zero, as `Creature.applyDamage` does,
    saturating.
  - `kill(cause:)` is not scaled. Healing is never scaled.
- The checks that today skip fire, lava and acid damage, their burning and
  poisoned statuses, explosion damage and blast stun become "multiplier above
  0". Poison status damage (`.poison`) is still not blocked by fire immunity.
- Melee immunity stays a check on the contact cause. A `.physical` entry would
  also block falls and shots.
- Update the doc comments that say the damage type changes no amount
  (`PlayerVitals.swift`, `PlayerDamageTypeTests`).
- No save layout, rules version or digest change.

Out of scope: armor, new perks, creature profiles, any change to immunities.

## Acceptance

- [ ] Existing `PlayerDamageTypeTests`, `PlayerDamageModelTests` and perk tests
      pass with no change to their assertions.
- [ ] Scenario fingerprints are unchanged.
- [ ] Unit tests with a 0.5 `.fire` multiplier: fire and lava damage are halved
      with the documented rounding, through both `damage` and
      `applyMaterialContact`.
- [ ] A test fixes the order with `DamageScale.halfAgain`.
- [ ] A test: multiplier 0 changes no health and records no cause.
- [ ] Zero new warnings.

## Result

Written at delivery.
