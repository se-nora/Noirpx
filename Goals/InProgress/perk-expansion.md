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