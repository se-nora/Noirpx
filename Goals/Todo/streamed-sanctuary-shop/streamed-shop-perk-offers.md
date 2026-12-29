---
id: streamed-shop-perk-offers
title: Sell perks for gold at the streamed shop
status: todo
priority: 23
complexity: 4
runner: claude
track: noita
depends: [streamed-shop-panel, streamed-sanctuary-perks]
blocked-by: []
areas: [sim-rules, persistence-core, app-host, hud]
group: streamed-sanctuary-shop
---

## Why
PLAN.md pillar 4 (descent and run structure). Cave Run's shop sells perks beside
the free choice; `streamed-sanctuary-perks` brings the free choice only.

## Scope
- Offer Cave Run's perk offers in the streamed shop: core purchase, the room
  record and save, and the panel rows.
- Cave Run draws perk offers from the perks already held, and the streamed shop
  regenerates offers rather than storing them: store the drawn perks, or draw
  without held-perk input, so a reload cannot change the stock.
- The shop record stays independent of the heal bit and of the free choice.
- Non-goals: new perks or prices, the free choice itself, flask offers.

## Acceptance
- A test buys a perk at Cave Run's price; it takes effect and gold drops by the
  price. A refused purchase changes nothing.
- The shop never offers a perk already held or the room's free choice.
- Perk stock and sold state are the same after taking another perk, leaving, and
  save and load.
- A `UICatalog` picture shows the perk rows in the streamed shop.
- The `streamed-sanctuary-shop` showcase scenario, or a new one, buys a perk and
  shows its effect within its time box.

## Result

Written at delivery.
