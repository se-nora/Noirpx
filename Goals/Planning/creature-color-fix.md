---
id: creature-color-fix
title: Fix creature palette red/blue swap (emberwing draws blue, light is orange)
status: planning
priority: 16
track: noita
depends: [biome-creature-rosters]
blocked-by: []
areas: [rendering, creature-rendering]
---

## Why

Feedback log (2026-12-05T22:45:42): "fix the creature colors, but don't fix it by how color is created, red/blue was swapped and this was apparently fixed". The `emissive-self-light-readability` goal (p30, planning) captures this as decision G3: "`creatureColorsByPaletteKey` appears to be written with red and blue swapped (emberwing draws blue, its light is orange). Fix all creature colours (recommended), no, or emberwing only." This goal implements the fix once G3 is answered "yes" (recommended).

## Scope

**Rendering (GamePresentation/FixturePixels.swift):**
- Audit `creatureColorsByPaletteKey` and `creatureColor(kind:)` mappings
- Swap red/blue channels where needed so emberwing draws orange/red (matching its light color)
- Verify all 12+ creature kinds (crawler, basher, scuttler, bounder, skitter, emberwing, slimeskimmer, crystalstalker, spitling, chargeshade, burstback, turretmoth, healmender, cowardmite, suicidegrub, smallWorm, largeWorm, broodmaw, broodmite, splitwing, splitling) have correct palette colors
- Update `lighter(color:)` for attack brightening to use corrected base

**Tests:**
- Unit test: each `CreatureSpecies` paletteKey maps to expected RGB (golden values)
- Visual regression: `CaptureComparison --scenario CreaturesLavaTrench` shows correct colors

## Acceptance

- Emberwing renders as orange/red (not blue); its emissive light matches
- All creature kinds render with intended palette colors (no channel swaps)
- `creatureColor(kind:)` returns corrected colors for all kinds
- Golden digest test for `CreaturesLavaTrench` scenario passes with corrected colors
- `swift test --parallel -c release` passes

## Result

Written at delivery.