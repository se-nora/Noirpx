---
id: wand-assembly-panel-clears-player
title: Wand assembly panel leaves the player and room visible
status: todo
priority: 50
complexity: 5
epic: spells-and-wands
depends: [sanctuary-panel-clears-player]
blocked-by: []
areas: [ui, hud]
runner: claude
refinement-costs: 2.14
refinement-costs-architect: 1.05
refinement-costs-manager: 1.09
---

## Why
PLAN.md pillar 4 (descent and run structure). `sanctuary-panel-clears-player`
made the sanctuary shop keep clear of the player, but
`WandAssemblyPanelComponent` still centres itself below the wand strip. By
reading the layout code (not observed on screen) it covers the player's room on
touch landscape canvases such as 852x393, 667x375, 1278x589 and 1170x540. The
Mac window without touch controls is already clear.

## Scope
`Sources/GamePresentation`: place the assembly panel beside the room, then below
it, using `SanctuaryPanelComponent.playerScreenRect`; today's layout is the
fallback.
- Move the beside and below areas of the sanctuary `shopLayout` into a shared
  helper, with no change to the shop's behaviour.
- The two-column panel (414 wide) does not fit beside the room on 852x393 or
  667x375. Add a narrower form with the status message wrapped under the stats
  table. Try two columns, then the narrow form, in each area. The shop's relaxed
  tier (cut titles) does not apply.
- Touch targets keep their size. Add a catalog entry
  `sanctuary-wand-assembly-phone` (852x393, touch, safe insets) and update
  `docs/interfaces/hud.md`.

Out of scope: the sanctuary shop panel, narrow portrait canvases
(`sanctuary-shop-narrow-portrait`), assembly rules and keys.

## Acceptance
- A layout test on 852x393, 667x375, 1278x589 and 1170x540 with touch: the panel
  does not intersect the player rect, HUD cluster, wand strip or touch buttons
  and stays in the safe area, with no parts, a full bag and every message kind
  (ready, missing, too many spells, refused).
- No text is cut, and `testCyclingAPartNeverMovesASelector` passes unmodified.
- The Mac canvas without touch keeps its current frame, 235x511 keeps today's
  layout, and shop layout tests pass unmodified. Only the 375x667 portrait row
  of the existing assembly tests may change (the narrow form fits below the
  room there); other `WandAssemblyPanelLayoutTests` cases pass unchanged.
- When extra HUD lines leave no room, the panel uses today's layout (tested).
- `scripts/noirpx-headless goto sanctuary-wand-assembly --size 667x375
  --scale 1` shows the player uncovered (at the default Mac size it is clear
  already, so that proves nothing). If the route cannot run at that size, the
  catalog picture is the evidence and `## Result` says why.

## Result
Written at delivery.
