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

What this pass did:
- Added `WandPerkValues.init(activePerks:)`; `CaveRun.wandPerkValues` delegates to it.
- The HUD LV bar maximum now reads `bundle.character.effectiveMaxLevitationEnergy` (AppleHost/GameModel.swift, HUDRender, CaptureComparison).
- The wand strip and the inventory show the effective mana cost (`manaCostRun` in `Sources/GamePresentation/InGameComponents.swift`).
- New UI catalog entry `hud-levitation-master`.
- Fixed docs: `spells-crafting.md` lists `init(wand:manaPool:seed:wandIndex:)` and `WandPerkValues.init(activePerks:)`; also `cave-world-and-cave-run.md` and `hud.md`.

Already on main before this pass (found by the PO brief): `applyNewRun` sets `perkValues` at every run install; restore rebuilds the wands before `reapplyActivePerks`; the shop wand purchase writes `baseWandManaRegen[0]`; `PerkText` covers all 13 perks. So the two suspected baseline bugs were already fixed; the new tests pin them (three SimulationCore single-boost tests, hosted `SanctuaryPerkHostTests` extended to 12 tests, HUD tests).

Checks: review APPROVE (round 2). Tester PASS: focused 264 XCTest passed; `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick` exit 0 (4183 XCTest passed, 49 skipped, 65 swift-testing passed); hosted `SanctuaryPerkHostTests` 12/12; HUDRender catalog before/after identical except the new `hud-levitation-master.png`.

Showcase scenario: none, exempt. The change is wiring, HUD and tests only; `Tests/ScenarioFingerprints` and `Sources/SandboxScenarios` are untouched.

Unverified:
- (a) The effective spell cost on the HUD has no picture, because no catalog entry or headless state has `spellEfficiency` active; its evidence is `StandardHUDTests.testManaCostTextShowsTheEffectiveCost`.
- (b) No real cast was observed with the perks; the checks read the controller's `perkValues` and regen fields.
- (c) Hosted AppleHostTests are outside `checks.sh --quick`; delivery runs the full checks.
- (d) Nothing was run on iOS; no performance figures.
- (e) The visual check is recorded UNVERIFIED for (a).

Follow-ups filed: `perk-effective-recharge-display` (inventory wand header shows the effective recharge) and `perk-visual-evidence-route` (a route or catalog entry that shows the effective cost).
