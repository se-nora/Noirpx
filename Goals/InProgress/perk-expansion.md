---
id: perk-expansion
title: Add 12+ new perks for build variety
status: inprogress
priority: 30
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [survival-kit]
runner: claude
---

## Why

Only 6 perks exist (fireImmunity, extraLevitation, maxHealth, fasterManaRegen, explosionImmunity, goldMagnet). Noita has dozens. More perks = compounding replay value and build variety. The perk system infrastructure exists (`PerkEffect` protocol, `PerkEffectFactory`, `PerkGenerator`, sanctuary integration, `CaveRun.selectPerk`/`reapplyActivePerks`), zero area conflicts, safe parallel work against non-survival-kit goals.

## Scope

**In this slice** — add 6 new perks that work with existing systems (all changes in `Sources/SimulationCore/`):

1. **meleeImmunity** — immune to contact damage from creatures (`FixtureCharacter.perkMeleeImmunity`)
2. **spellEfficiency** — mana cost -25% on spell cast (`CaveRun.perkSpellEfficiency`)
3. **quickHands** — wand swap instant, recharge time -25% (`CaveRun.perkQuickHandsRechargeReduction`)
4. **levitationMaster** — max levitation energy +50% (`FixtureCharacter.perkLevitationMasterMultiplier`)
5. **bloodMoney** — gold drops +50%, max health -1 (`CaveRun.perkBloodMoneyGoldMultiplier`, `perkMaxHealthBonus` adjustment)
6. **glassCannon** — spell damage +100%, damage taken +50% (`CaveRun.perkGlassCannonSpellDamageMult`, `perkGlassCannonDamageTakenMult`)

For each perk:
- Add `PerkType` case + `description`
- Add `PerkEffect` implementation (`apply`/`revert`)
- Register in `PerkEffectFactory.make(for:)`
- Add to `PerkGenerator` unlocked pool (all perks always available, no tiering)
- Update `FixtureCharacter` perk fields if character-facing
- Update `CaveRun` perk fields + `selectPerk`/`reapplyActivePerks` if run-level state needed
- Add unit test (effect apply/revert) + integration test (observable effect in a run)
- Update `docs/interfaces/cave-world-and-cave-run.md` perk table

**Out of scope for this slice** (deferred to follow-up goals when dependencies land):
- `projectileRepulsion` — needs projectile-entities
- `alchemist` — needs material-reactions
- `necromancer` — needs creature-summoner-minions
- `explosiveBullets` — needs projectile-entities + explosions
- `thickSkin` (movement speed -10%) — no movement speed stat exists yet
- `greed` ("no health pickups spawn") — no health pickup system exists yet
- Perk UI redesign, perk synergies, perk unlock progression / tiered pools

## Acceptance

- [ ] 6 new `PerkType` cases added; `PerkType.allCases.count == 12`
- [ ] Each new perk has `PerkEffect` implementation with `apply`/`revert`
- [ ] All 12 perk types registered in `PerkEffectFactory.make(for:)`
- [ ] `PerkGenerator.generate` returns offers from expanded 12-perk pool, deterministic, unique types per offer set
- [ ] Each new perk has unit test verifying effect apply/revert (`Tests/SimulationCoreTests/PerkTests.swift`)
- [ ] Each new perk has integration test verifying observable effect in a `CaveRun` advance
- [ ] Perks apply/remove correctly on sanctuary enter/exit and level transition (`nextLevel`/`exitSanctuary` preserve `activePerks`)
- [ ] Deterministic replay identical with perks selected (same seed + inputs → same snapshots)
- [ ] `swift test --parallel -c release` passes
- [ ] Xcode macOS Debug build succeeds
- [ ] `scripts/checks.sh --quick` passes (simcore-layout, edit-convention)

## Result

Six perks added, 13 `PerkType` cases in total: `meleeImmunity`,
`spellEfficiency`, `quickHands`, `levitationMaster`, `bloodMoney`,
`glassCannon`. Spell cost and recharge reach a wand through
`WandController.perkValues`. Grounded recharge now fills levitation energy to
the effective maximum. New showcase scenario:
`perk-glass-cannon-melee-immunity`. Saves move to rules version 25, so older
saves are rejected.

The acceptance list above predates the current tree (12 cases, Xcode Debug
build). It is replaced by the product owner brief: 13 cases, rule tests against
controls, `scripts/checks.sh --quick` in the pass and the full checks at
merge.

Limits and unverified:

- No player can obtain a perk until `sanctuary-perk-choice` lands.
- The app's live `WandController` does not apply spell cost or recharge, and
  `fasterManaRegen` does not reach a built controller. The HUD levitation meter
  still uses 180 and the HUD shows the base spell cost. All of this is
  `perk-runtime-wiring`.
- No perk was observed in a launched app. The showcase video was rendered but
  not viewed; what it shows rests on the scenario test.
- `bloodMoney` costs 30 max health (one damage unit), not 1.
- `fasterManaRegen` can stack when perks are reapplied after a save load. This
  predates the change.
- A sandbox layout with a levitation perk starts at 180 energy, not at its
  maximum.
- The levitation recharge fix has tests on the branch but none was shown
  failing on the old code.