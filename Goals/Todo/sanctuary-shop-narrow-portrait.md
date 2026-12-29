---
id: sanctuary-shop-narrow-portrait
title: Sanctuary shop keeps the player visible on narrow portrait canvases
status: todo
priority: 50
complexity: 5
track: noita
depends: [sanctuary-shop-phone-layout]
blocked-by: []
areas: [ui, hud]
runner: claude
refinement-costs: 2.06
refinement-costs-architect: 0.70
refinement-costs-manager: 1.36
---

## Why
PLAN.md pillar 4 (descent and run structure). `sanctuary-panel-clears-player` showed that on 3x iPhone portrait (235x511 canvas) and iPad portrait (341x455 canvas) no placement of the whole panel with touch-size rows clears the room, so those canvases fall back to a layout that covers part of the room, possibly the player.

## Scope
A short variant of the paged shop from `sanctuary-shop-phone-layout`, used only when its page does not clear the player.

- One button row, `Continue` and `More`. `Assemble Wand`, `Edit Wand` and `Reroll` move to a last tools page. Offer rows may shrink to the 44 pt target.
- Titles are the hard part: columns on 235x511 are about 100 px, which leaves about six characters beside `300 gold`. The page names the kind once and rows drop the word `gold`.
- Arithmetic from the layout code, not measured (space below the room, height needed): 235x511: 147, 143 px; 341x455: 139, 107 px; 215x466 (1290x2796): about 128, 128 px. If 215x466 misses, shrink the button row to 44 pt as Reroll's row already does.
- Offers, prices and buy tags do not change. Out of scope: macOS and landscape layouts, the wand assembly panel (`wand-assembly-panel-clears-player`).

Rejected: a collapsible panel (still covers the player when open); shorter rows alone (13 offers need seven lines, about 167 px even on 341x455).

Open, not blocking: whether portrait iPhone is a main way to play. It affects only the ranking, so this stays at priority 50.

No showcase scenario fits, because the panel is hidden during scenario playback; say so in `## Result`.

## Acceptance
- With 5, 6 and 13 offers on 235x511 and 341x455 with their safe-area insets, no page overlaps `SanctuaryPanelComponent.playerScreenRect`; this replaces `testPanelFallsBackWhereNothingClearsThePlayer`.
- The same holds on 215x466, or a test pins the exception and `## Result` gives its arithmetic.
- `Continue` is on every page, and `Assemble Wand`, `Edit Wand`, `Reroll` and every offer are reachable by tapping.
- Every hit region is at least 44 pt, and different titles on one page stay different after shortening.
- A portrait picture of each page shows the room uncovered.
- The existing sanctuary panel fit tests (`SanctuaryPanelLayoutTests`) pass.

## Result

Written at delivery.
