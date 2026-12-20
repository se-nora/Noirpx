---
id: sanctuary-shop-keyboard-reach
title: Every sanctuary shop offer is reachable from the macOS keyboard
status: planning
priority: 24
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [ui, hud, input]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). After `sanctuary-shop-mix` the shop lists spells (3 to 5) before wands, flask fills and perks, but only the first 6 rows have buy keys (G H J K L U). Flasks and perks sit past those rows, so on macOS they can be bought only with the mouse. Hotkey labels also show only on the left column of the two-column shop.

## Scope
Decide first how the keyboard reaches every row: more keys, paging, or a row cursor that moves with arrows and buys with a confirm key. Then implement the choice for the macOS sanctuary panel: key routing in the input layer, the hotkey labels in `SanctuaryPanelComponent` (both columns), and `docs/interfaces/hud.md`. Offers, prices and the indexed `buySanctuaryOffer:<i>` tag do not change. Out of scope: touch and gamepad input, panel layout on phones (`sanctuary-shop-phone-layout`).

## Acceptance
- A test buys the offer at every index of a 13-offer shop through the chosen keyboard path.
- Hotkey or cursor feedback is visible on every row in a headless capture of the full shop.
- Existing sanctuary panel and input tests pass.

## Result

Written at delivery.
