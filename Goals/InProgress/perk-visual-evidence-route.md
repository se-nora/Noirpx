---
id: perk-visual-evidence-route
title: A picture of a run with spellEfficiency and quickHands active
status: inprogress
priority: 41
complexity: 4
track: noita
depends: []
blocked-by: []
areas: [hud, ui, tooling]
runner: claude
---

## Why
The effective spell cost on the wand strip and the inventory has no picture: no UI catalog entry and no headless state has `spellEfficiency` active, so its only evidence is a unit test (`StandardHUDTests.testManaCostTextShowsTheEffectiveCost`). A reviewer cannot see that the HUD shows the cost the cast spends.

## Scope
Add a committed headless route in `scripts/headless-states/` or a `HUDRender` catalog entry (`Sources/HUDRender/UICatalog.swift`) that shows a run with `spellEfficiency` and `quickHands` active, with the effective cost (12 mp) visible on the wand strip and in the inventory. Follow AGENTS.md "Knowing what is on screen": a route plus a line in `docs/game-states.md`; a catalog entry follows the UI screen catalog rule. Out of scope: new perk rules, HUD layout changes, and the effective recharge display (Todo `perk-effective-recharge-display`).

## Acceptance
- The route (`scripts/noirpx-headless goto <state>`) or the catalog entry renders a PNG whose wand strip and inventory show 12 mp for a spell whose base cost differs, with both perks active.
- `docs/game-states.md` lists the route, or the catalog test covers the entry.
- A catalog or route render without the perks is unchanged from today.
- Existing HUDRender tests pass unmodified.

## Result

`HUDRender --catalog` has two new pictures of a run holding `spellEfficiency` and `quickHands` with Blood Boil (base 15 mp) selected: `hud-perk-effects.png` shows "Blood Boil 12mp" on the wand strip, and `inventory-perk-effects.png` shows it in the inventory. They are two entries because the strip is not drawn while the inventory is open. `UICatalogTests.testPerkEffectsEntriesShowTheEffectiveManaCost` covers both. The other 52 catalog PNGs are byte-identical, and no app source changed.

Checks: HUDRender tests 30 passed, 2 skipped (env-gated); `scripts/checks.sh --quick` 4603 passed, 52 skipped, plus 65 swift-testing tests, 0 warnings in the package build (`--quick` does not build the apps).

No showcase scenario: this adds evidence tooling and a test only, with no visible or behavioral change to the game.

Not verified:
- The running app with these perks: no headless route grants them or sets the wand, so the pictures are catalog renders (visual check recorded as unverified).
- `quickHands` changes nothing either picture shows; only the test's state assertion proves it is active. The inventory's recharge figure stays the base value (Todo `perk-effective-recharge-display`).
- Phone layouts and physical devices.
