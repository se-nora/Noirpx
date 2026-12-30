---
id: golden-touch-money
title: Golden Touch is not an unlimited money source
status: planning
priority: 38
track: noita
depends: []
blocked-by: []
areas: [sim-rules]
runner: claude
---

## Why
PLAN.md pillar 4 (run structure): sanctuary gold should be earned. The `golden_touch`
spell (`Sources/SimulationCore/Spells/RecipeRegistry.swift`) is crafted from three gold
and magic liquid, placing items in the crafting grid consumes nothing
(`GameModel.placeInCraftingGrid`), and each cast leaves seven gold cells. Collecting
them would turn mana into shop money. This is inferred from the code; reproduce it
first. Making gold is the spell's intent (`spell-impact-effects`); whether that gold
should pay is open.

## Owner question (ask when this is picked up)
Should gold made by a spell pay like found gold?
- A: no. It is only material.
- B: yes, with a limit or a higher cost.
- C: yes, as it is. This goal is then dropped.

## Acceptance
Written when this is refined, after the answer.

## Result
Written at delivery.
