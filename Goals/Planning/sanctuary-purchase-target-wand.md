---
id: sanctuary-purchase-target-wand
title: A sanctuary purchase goes to a wand the player chooses
status: planning
priority: 50
complexity: 5
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [sim-rules, ui, hud]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). Every sanctuary purchase goes to
the run's first wand and rebuilds the wand controller from it, so a player with
several wands cannot choose which one is upgraded.

## Scope
Let a purchase target a chosen wand. Out of scope: shop prices, offer
generation.

## Acceptance
- A purchased spell lands in the chosen wand and in no other.
- Buying leaves the active wand selection unchanged.

Open before Todo: how the player chooses the target wand (the active wand, or a
pick in the sanctuary panel).

## Result

Written at delivery.
