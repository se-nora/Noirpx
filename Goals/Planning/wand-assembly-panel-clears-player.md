---
id: wand-assembly-panel-clears-player
title: Wand assembly panel leaves the player and room visible
status: planning
priority: 50
complexity: 4
track: noita
depends: [sanctuary-panel-clears-player]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). `sanctuary-panel-clears-player` made the sanctuary shop keep clear of the player, but `WandAssemblyPanelComponent` is unchanged and on landscape canvases can still cover the room and the player.

## Scope
Apply the same placement tiers (Beside the room, Below the room, Below relaxed, then the old layout as fallback) to `WandAssemblyPanelComponent`, using `SanctuaryPanelComponent.playerScreenRect` for the player's screen rect. Touch targets keep their size. Out of scope: the sanctuary shop panel, narrow portrait canvases (`sanctuary-shop-narrow-portrait`), assembly rules and keys.

## Acceptance
- A layout test: the assembly panel frame does not overlap the player rect on Mac and landscape-phone canvases.
- The existing assembly fit tests (`WandAssemblyPanelLayoutTests`) pass.
- A headless capture of the assembly screen shows the player visible.

## Result

Written at delivery.
