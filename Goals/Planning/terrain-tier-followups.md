---
id: terrain-tier-followups
title: Terrain tier readability, burning glow and hand digging
status: planning
priority: 55
complexity: 5
runner: claude
track: noita
depends: [material-terrain-tiers]
blocked-by: []
areas: [renderer, sim-rules]
---

## Why
Three points were left open when the terrain tiers landed.

## Scope
- Topsoil, dense rock and volcanic rock can hardly be told from the cave background in little light. Aim: they can be told apart from each other and from the background in an app capture.
- Which cells glow while burning is hard-coded in `LightingPass` and `RenderFrameBuilder`; it should come from the material's presentation data.
- Decide with the owner whether the core hand-dig action (`CaveRun.dig`) respects hardness, since today it removes metal. Settle this before `character-dig-input` ships, because that goal connects the action to input.
- Decide with the owner whether glass should shatter in blasts; today it resists like metal.
- Rename the test `testOnlyPitchAndOilHaveABurningLook` (`Tests/GamePresentationTests/MaterialPresentationTests.swift`): it now also expects coal and wood to glow while burning.

## Acceptance
- An app capture in little light shows topsoil, dense rock and volcanic rock apart from each other and from the background.
- Burning glow is read from the material's presentation data.
- The owner's decisions on hand digging and glass in blasts are recorded and applied.
