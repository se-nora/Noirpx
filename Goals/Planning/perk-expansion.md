---
id: perk-expansion
title: Add 12+ new perks for build variety
status: planning
priority: 35
track: noita
depends: []
blocked-by: []
areas: [survival-kit]
---

## Why

Only 6 perks exist (fireImmunity, extraLevitation, maxHealth, fasterManaRegen, explosionImmunity, goldMagnet). Noita has dozens. More perks = compounding replay value and build variety. Perk system exists (`PerkEffect` protocol, `PerkEffectFactory`, `PerkGenerator`, sanctuary integration), zero area conflicts, safe parallel work.

## Scope

Design and implement 12+ new original perks (examples):
- `meleeImmunity` — immune to contact damage from creatures
- `projectileRepulsion` — projectiles deflect within 1 cell radius
- `bloodMoney` — gold drops increased 50%, but max health -1
- `glassCannon` — spell damage +100%, but damage taken +50%
- `spellEfficiency` — mana cost -25%, cast delay -1
- `greed` — gold magnet radius doubled, but no health pickups spawn
- `thickSkin` — damage reduction 1 (min 0), but movement speed -10%
- `quickHands` — wand swap instant, recharge time -25%
- `alchemist` — flask capacity +1, liquid mixing creates new materials
- `necromancer` — killed creatures rise as allies (capped at 3)
- `levitationMaster` — levitation energy +50%, climb speed +1
- `explosiveBullets` — projectile hits create small explosion

For each perk:
- Add `PerkType` case, `PerkEffect` implementation
- Register in `PerkEffectFactory`
- Add to sanctuary `PerkGenerator` pool with weighted probability
- Update `docs/interfaces/cave-world-and-cave-run.md` with perk table

Out of scope: perk UI redesign, perk synergies, negative perk curses.

## Acceptance

- [ ] Each new perk has observable effect in a run (unit + integration test)
- [ ] Perk pool weights balanced; no duplicate picks per sanctuary visit
- [ ] Perks apply/remove correctly on sanctuary enter/exit and level transition
- [ ] Save/load preserves perk state (already handled by `CaveRun.saveCodec`)
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds