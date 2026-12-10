---
id: sanctuary-palette-refills
title: Sanctuary shop offers material palette refills
status: planning
priority: 50
complexity: 4
track: noita
depends: [character-paint-inventory]
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why
The sanctuary shop sells only spells and a wand, so gold cannot restock the
material palette between levels.

## Scope
Add deterministic refill offers to the sanctuary shop inventory that add cells
to the palette through `CaveRun.purchaseSanctuaryOffer`, respecting 8 materials
and 99 cells per material. Out of scope: paint input, palette HUD, saving the
palette.

## Acceptance
- A refill offer adds its cells, deducts its price and is removed from the shop.
- A purchase that could add nothing (cap or slot limit) charges no gold.
- The same seed and level produce the same offers, and the existing spell and
  wand offers do not change.

Open before Todo: which materials are offered (all palette materials or only collected ones),
cells per offer, price, and the offer type the shop API needs for a refill.
Also open: collecting, pouring back and collecting again copies one palette cell each time (up to 99)
for free, so decide whether that stays before pricing refills.
