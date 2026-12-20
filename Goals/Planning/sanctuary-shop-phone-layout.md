---
id: sanctuary-shop-phone-layout
title: Full sanctuary shop on landscape phones keeps kinds together and clears the HUD controls
status: planning
priority: 25
complexity: 5
track: noita
depends: []
blocked-by: []
areas: [ui, hud]
runner: claude
---

## Why
PLAN.md pillar 4 (descent and run structure). After `sanctuary-shop-mix` the full shop has up to 13 offers. On a landscape phone the kinds split across 3 columns, the left edge clips the MAP and PAL touch buttons, and a faint wand label shows through the panel backing. The merged goal accepted these as a trade-off recorded in `docs/interfaces/hud.md` and PLAN.md; this goal removes it.

## Scope
Decide first the layout: a scrolling list or a two-page shop. Then implement it for landscape phone canvases in `SanctuaryPanelComponent` so each kind stays together, the panel clears the MAP and PAL buttons, and the backing hides the wand label. Optional kind headers if the layout has room. Add a 13-offer `UICatalog` picture for the phone canvas. Touch targets keep their size. Offers, keys and action tags do not change. Out of scope: portrait canvases (`sanctuary-shop-narrow-portrait`), macOS keyboard reach (`sanctuary-shop-keyboard-reach`).

## Acceptance
- A layout test on the landscape phone drawable with 13 offers: every row fits, rows of one kind are contiguous, and no row overlaps the MAP or PAL buttons.
- The 13-offer catalog picture shows the shop with no wand label bleeding through the backing.
- The existing sanctuary panel fit tests pass.

## Result

Written at delivery.
