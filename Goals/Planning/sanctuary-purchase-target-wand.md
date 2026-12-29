---
id: sanctuary-purchase-target-wand
title: A sanctuary purchase goes to the active wand
status: planning
priority: 50
complexity: 5
track: noita
depends: [level-complete-transition-wiring, sanctuary-shop-mix]
blocked-by: [nora-decision-active-wand-switch]
areas: [sim-rules, persistence-core, app-host, hud]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
PLAN.md pillar 4 (descent and run structure). `CaveRun.purchaseSanctuaryOffer` (`Sources/SimulationCore/Session/CaveRun.swift`, lines 1531-1571) always writes to `wands[0]` (a bought spell via `slotIndexForNewSpell`, a bought wand replaces it). The run starts with two wands, but `wands[1]` is an inert secondary: no code switches the active wand, and wand-edit write-back (0.262.0) lists secondary wands as out of scope. So there is no choice to give yet; the goal's premise needs a way to hold and select several wands.

## Scope
Written for answer 1 of the Blocked section; under answer 2 the scope is a target-wand argument on the purchase call plus a wand pick in the sanctuary panel, with no active-wand index and no save change.

Introduce one active-wand index on `CaveRun` (default 0, saved with the run state, changed by an input command and shown on the HUD wand slot) and make the casting wand, the wand editor and the sanctuary purchase all use it. Reuses the offer-kind enum and buy tag from `sanctuary-shop-mix` (no second tag). Out of scope: shop prices, offer generation, picking up wands from creatures (`creature-carried-wand-drop`).

## Acceptance
- A purchased spell lands in the active wand and in no other; a bought wand replaces the active wand only.
- Switching the active wand changes which wand casts and which is edited; the other keeps its spells.
- The active index survives save and load (`SaveCodec.rulesVersion` bump and load test of an older save).
- With a single wand the behavior and digests are unchanged.

## Blocked
How does the player choose the wand a sanctuary purchase goes to? The run holds two wands, but only `wands[0]` casts, is edited and receives purchases; nothing switches wands today.
1. Add an active-wand switch to the run (a key, a touch control, the HUD wand slot shows it, saved): casting, the wand editor and purchases all use the active wand. Recommended. This is a new player-visible feature.
2. Add no switch: the sanctuary panel asks for the target wand on each purchase. The second wand still cannot cast.
