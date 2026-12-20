---
id: perk-runtime-wiring
title: The app applies perk values to the live wand, mana pool and HUD
status: inprogress
priority: 23
complexity: 5
track: noita
depends: [perk-expansion, sanctuary-perk-choice]
blocked-by: []
areas: [app-host, hud, ui]
runner: claude
---

## Why

Perk rules live in `SimulationCore`, but the app's Cave Run controller keeps its
own `WandController` and mana pool, and the HUD levitation meter and perk panel
text do not cover the newer perks. Once a perk can be picked in play, the pick
has to reach what the player sees and casts with.

## Scope

1. After a pick, a new level and a save load, the app's live `WandController`
   and mana pool reflect the run's perk values (mana regen, spell cost,
   recharge).
2. The HUD levitation meter uses `effectiveMaxLevitationEnergy`.
3. The perk panel text covers all perks.
4. The HUD spell cost (`InGameComponents.swift`) shows the effective cost, not
   the base `manaCost`, so it matches what `spellEfficiency` actually spends.
5. The `WandController` block in `docs/interfaces/spells-crafting.md` also
   lists `init(wand:manaPool:seed:wandIndex:)`.

## Acceptance

- AppleHostTests: after picking `fasterManaRegen`, `spellEfficiency` or
  `quickHands` through the action tag, the live controller's regen, cost or
  recharge changes and stays changed after the next level and after a load.
- Test: with `levitationMaster` active, the published bundle and HUD list show
  energy against a maximum of 270.
- `fasterManaRegen` does not stack after load followed by
  `reapplyActivePerks`.

## Note from wand-sanctuary-assemble-ui

Two places leave the perk's wand regen baseline (`CaveRun.baseWandManaRegen`)
wrong, found by reading the code (untested):

- `CaveRun.restore` does not restore the baseline and calls
  `reapplyActivePerks` before the wands are rebuilt. After a load, a wand
  assembled in the sanctuary can be boosted twice on leaving it.
- A wand bought through `purchaseSanctuaryOffer` replaces `wands[0]` without
  updating the baseline, so the next reapply gives it the old wand's regen.

`CaveRun.assembleWand` already writes the composed wand's base regen into the
baseline.

## Result
