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
refinement-costs: 2.87
refinement-costs-manager: 2.87
---

## Why
PLAN.md pillar 4 (run structure): sanctuary gold should be earned. Today the
`golden_touch` spell turns mana into shop money without limit. Read from the
code, not run:

- Each cast costs 18 mana and leaves seven gold cells
  (`Sources/SimulationCore/Spells/RecipeRegistry.swift`).
- Both run types pay for any gold cell the character reaches, whatever made it
  (`CaveRun.collectGold`, `StreamedRun.goldCellsInReach`).
- The spell is crafted from three gold and magic liquid, and placing items in
  the crafting grid consumes nothing (`GameModel.placeInCraftingGrid`).
  Sanctuary shops also sell it (`SanctuaryShopSpellPinTests`).
- Cave Run collects gold inside a sanctuary too, and no core code stops a cast
  there.

Making gold is the spell's intent (`spell-impact-effects`); whether that gold
should pay is open.

## Owner question
Should gold made by a spell pay like found gold?

- A (recommended): no. It is only material. The spell still makes gold, and a
  run's money has to be found, as it does once the brush can no longer paint
  gold (`run-brush-no-gold`).
- B: yes, up to a limit set at refinement. A higher mana cost alone would slow
  the income but not bound it.
- C: yes, as it is. This goal is then dropped.

A and B both need the game to tell spell gold from found gold, which it cannot
today.

## Acceptance
Written when this is refined, after the answer.

## Result
Written at delivery.
