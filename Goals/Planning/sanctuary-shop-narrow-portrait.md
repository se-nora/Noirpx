---
id: sanctuary-shop-narrow-portrait
title: Sanctuary shop clears the player on narrow portrait canvases
status: planning
priority: 50
complexity: 5
track: noita
depends: [sanctuary-panel-clears-player]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). The goal `sanctuary-panel-clears-player` proved that on 3x iPhone portrait (235x511 canvas) and iPad portrait (341x455 canvas) no placement of the sanctuary panel with touch-size rows clears the room, so those canvases keep the old bottom-centre layout and still cover part of the room, possibly the player. Ask the owner whether portrait iPhone is a main way to play before ranking this above UI polish.

## Scope
Give `SanctuaryPanelComponent` a collapsible, paged or otherwise shorter layout for 3x iPhone portrait (1179x2556 drawable) and iPad portrait (2048x2732 drawable), so that the player's screen rect (`SanctuaryPanelComponent.playerScreenRect`) stays clear at five and six rows. Touch targets keep their size. Offers, keys and action tags do not change. Out of scope: Mac and landscape layouts, the wand assembly panel (`wand-assembly-panel-clears-player`).

## Acceptance
- The six-row clearance test passes on those two drawables with their safe-area insets; it replaces the fallback pin test `testPanelFallsBackWhereNothingClearsThePlayer`.
- The existing sanctuary panel fit tests (`SanctuaryPanelLayoutTests`) pass.
- A headless capture at one of those drawables shows the shop with the player visible.

## Result

Written at delivery.
