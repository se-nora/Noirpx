---
id: sanctuary-shop-phone-layout
title: Full sanctuary shop on landscape touch phones is paged by kind and clears the HUD controls
status: todo
priority: 25
complexity: 6
track: noita
depends: [sanctuary-shop-keyboard-reach]
blocked-by: []
areas: [ui, hud, app-host]
runner: claude
refinement-costs: 2.06
refinement-costs-architect: 0.70
refinement-costs-manager: 1.36
---

## Why
PLAN.md pillar 4 (descent and run structure). After `sanctuary-shop-mix` the full shop has up to 13 offers. On a landscape phone the kinds split across 3 or 4 columns, the panel can cover the inventory and palette touch buttons and the HUD bar, and a faint wand label shows through the panel backing. The merged goal accepted this as a trade-off recorded in `docs/interfaces/hud.md` and PLAN.md; this goal removes it.

## Scope
A paged shop, reusing the page function, action tag and host page state from `sanctuary-shop-keyboard-reach`.

- With touch controls, when the unpaged shop cannot clear the room and the top-left controls but a page can, draw only the current page: 2 columns by 3 lines, up to five offers plus one touch-size `More 1/3` cell that sends `.sanctuaryShopPage`. Without touch controls all rows stay drawn.
- The pager is a cell, not a header button: a 44 px header pager would lift the panel top to about 50 px, and the HUD bars reach 72 px.
- Arithmetic from the layout code, not measured: the page is 206 px tall on 852x393 and 667x375 (327 and 301 px free beside the room) and 294 px on 1170x540 (458 px free).
- The wand label stops showing because the panel no longer overlaps the strip. Leave `HUDPanelStyle.background` alone.
- The spec decides whether the shop stays paged for the rest of the visit when a purchase drops it to six offers (rows would otherwise move under the finger).
- The same rule also pages iPhone SE portrait (375x667). `SanctuaryPerkPanel` positions itself from the shop rect, so check `sanctuary-perk-choice-phone`.
- Replace the tests that pin the four-column layout (for example `testFourColumnShopLeavesPauseAndMapReachable`, the column counts in `testFullShopStaysInsideSafeArea` and `testSmallPortraitPhoneShopLeavesTheTopControlsReachable`).
- Rewrite the PLAN.md decision "The shop panel grows columns, not off the screen" and the matching limitation in `docs/interfaces/hud.md`.
- Kind headers are optional, only if there is room. Touch targets keep their size. Offers, prices and buy tags do not change.
- Out of scope: portrait 235x511 and 341x455 (`sanctuary-shop-narrow-portrait`), keyboard input.

Rejected: a scrolling list (needs drag input and clipped hit regions, and hides how many offers exist); better column grouping (13 rows of 44 px do not fit beside the room).

No showcase scenario fits, because the panel is hidden during scenario playback; say so in `## Result`.

## Acceptance
- With 13 offers, including the longest wand name, on 852x393, 667x375, 1170x540 and 1278x589 touch layouts, no page overlaps the room, the top-left touch controls, `WandSlotStrip.reservedFrame` or the HUD bar.
- Every offer is on exactly one page and no kind is split across pages.
- Buy rows and `More` are at least the touch target, and tapping `More` visits every page and wraps.
- Shops of six or fewer offers keep their rects (`testCompactShopKeepsItsRects` passes).
- Different titles on one page stay different after shortening.
- `UICatalog` has a 13-offer picture of each page at 852x393; each was opened and shows no wand label through the backing.

## Result

Written at delivery.
