---
id: streamed-shop-flask-offers
title: Sell flask fills at the streamed shop
status: todo
priority: 22
complexity: 3
runner: claude
track: noita
depends: [streamed-shop-panel, streamed-run-flask]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud]
group: streamed-sanctuary-shop
---

## Why
PLAN.md pillar 4 (descent and run structure). Cave Run's shop sells flask fills;
once streamed runs have a flask, its shop should too.

## Scope
- Offer the Cave Run flask fills in the streamed shop: core purchase, sold state
  in the room record and save, and the panel row.
- Adding the offers must not change which spells and wands a room sells.
- Non-goals: new fill materials or prices, flask behaviour itself
  (`streamed-run-flask`), perk offers.

## Acceptance
- A test buys a fill at Cave Run's price; flask contents and gold change under
  Cave Run's rules, and a refused purchase changes nothing.
- The sold offer and the flask contents survive save and load.
- A `UICatalog` picture shows the flask row in the streamed shop.
- The `streamed-sanctuary-shop` showcase scenario also buys a fill and pours it.

## Result

Written at delivery.
