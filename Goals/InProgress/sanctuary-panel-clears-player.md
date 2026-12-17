---
id: sanctuary-panel-clears-player
title: Sanctuary panel leaves the player and room visible
status: inprogress
priority: 30
complexity: 4
track: noita
depends: [level-complete-transition-wiring]
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). With five offers the sanctuary
panel covers most of the lower sanctuary room and reaches the player; the shop
can offer six rows, which hides the player.

## Scope
Change the placement or sizing of `SanctuaryPanelComponent` so the player and
the room stay visible at five and six rows on Mac and phone canvases, for
example by anchoring to a side or the top, or by using shorter rows when touch
controls are off. Touch targets keep their size. Offers, keys and action tags do
not change.

## Acceptance
- A layout test: at six rows the panel frame does not overlap the player's
  screen rect on Mac, phone-portrait and landscape-phone canvases.
- The existing sanctuary panel fit tests pass.
- A headless capture of a macOS Release run shows the sanctuary panel with the
  player visible.

## Result

Written at delivery.
