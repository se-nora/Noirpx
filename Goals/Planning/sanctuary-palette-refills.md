---
id: sanctuary-palette-refills
title: Sanctuary shop restocks paint liquids
status: planning
priority: 50
complexity: 4
track: noita
depends: [material-palette-accounting-and-persistence, sanctuary-shop-mix]
blocked-by: [nora-decision-palette-vs-flask]
areas: [sim-rules, ui]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). Gold cannot restock the liquids a player paints with. Todo `sanctuary-shop-mix` already adds flask-fill offers (a fill replaces the carried flask contents with one material at an offered count, capped at capacity) inside one offer-kind enum and one indexed buy tag.

## Scope
Under option 1 of the inventory question (flask is the only inventory) this goal is covered by `sanctuary-shop-mix` and is dropped, with its open questions (materials offered, cells and price) answered there. Under option 2 it adds a palette-refill offer kind to the shop-mix enum (`CaveRun.purchaseSanctuaryOffer`, line 1531): deterministic from seed and level, respecting 8 materials and 99 cells, adding cells and charging gold only when something is added. Out of scope: paint input, HUD, shop prices of spells and wands.

## Acceptance
- A refill offer adds its cells, deducts its price and is removed from the shop.
- A purchase that could add nothing charges no gold.
- The same seed and level give the same offers; spell, wand, perk and flask-fill offers do not change.

## Blocked
Which liquid inventory model does the run use? Today one collected cell counts in both the flask and the material palette (PLAN.md lines 891-894, merged 0.273.0 `character-paint-inventory`). A pour returns only the flask's copy, so collect, pour, collect again adds a palette cell each round, and a save keeps the flask and drops the palette.
1. The flask is the only liquid inventory: the palette is removed and paint spends flask cells. Recommended: no save change, and the flask fills of Todo `sanctuary-shop-mix` cover refills (`sanctuary-palette-refills` is then dropped). This removes the palette merged in 0.273.0.
2. Flask and palette stay as two stocks: a collect fills the flask only, an explicit transfer moves cells into the palette, and the palette is saved (`SaveCodec.rulesVersion` bump).
3. Something else.
