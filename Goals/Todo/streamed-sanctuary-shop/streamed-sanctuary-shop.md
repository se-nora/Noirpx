---
id: streamed-sanctuary-shop
title: Shop inside the in-world sanctuaries
status: todo
priority: 21
complexity: 2
runner: claude
track: noita
depends: [streamed-run-gold, streamed-shop-core, streamed-shop-panel, streamed-shop-wand-editing, streamed-shop-flask-offers, streamed-shop-perk-offers, streamed-killed-record-save]
blocked-by: []
areas: [sim-rules, hud, app-host, persistence-core]
group: streamed-sanctuary-shop
refinement-costs: 7.04
refinement-costs-architect: 1.93
refinement-costs-manager: 4.24
refinement-costs-po: 0.87
---

## Why
PLAN.md pillar 4 (descent and run structure). Cave Run's sanctuary sells offers
between levels; the in-world sanctuaries of the streamed world only heal, so the
gold a streamed run collects cannot be spent. This parent closes when the
streamed shop matches what the Cave Run shop gives a player.

## Scope
No code. The pass checks that the merged sub-goals together meet the acceptance
below and records it in `## Result`.

- `streamed-shop-core`: spending, per-room stock, spell and wand purchase,
  reroll, save format.
- `streamed-shop-panel`: the counter and the shop panel in the app. With
  `streamed-shop-core` this is the first version a player can use.
- `streamed-shop-wand-editing`: wand editing at the counter.
- `streamed-shop-flask-offers`: flask fills, once the streamed run has a flask.
- `streamed-shop-perk-offers`: perks for gold, once streamed runs have perks.
- `streamed-killed-record-save` is listed so the default-run switch also waits
  for it: a reload brings killed creatures back, so their gold can be farmed for
  offers. The shop sub-goals do not wait for it.

Settled for all sub-goals: the panel opens by standing at a counter zone on the
sanctuary hall floor (no new input), the world keeps running while it is open,
and prices are Cave Run's.

Non-goals: assembling wands from parts (streamed runs still discard wand-part
drops), the walkable Cave Run room (`sanctuary-gameplay-space`).

## Acceptance
- Every sub-goal in `depends` is merged.
- Merged tests show an offer bought with gold in a streamed sanctuary at Cave
  Run prices, and the same stock after leaving and after save and load;
  `## Result` names them.

## Result

Written at delivery.
