---
id: character-paint-flask-hud
title: Show flask counts and the paint source on the HUD
status: todo
priority: 42
complexity: 4
epic: interface
depends: [flask-only-liquid-inventory, run-readout]
blocked-by: []
areas: [hud, ui, app-host]
runner: claude
---

## Why
PLAN.md pillar 2 (the player character and its tools). The HUD flask row (`Sources/GamePresentation/HudBar.swift`, docs/interfaces/hud.md lines 70-82) draws material swatches without counts, so a player cannot see how many cells of each liquid are left, nor which source the paint input will spend.

## Scope
Draw a count beside each swatch of the flask and highlight the selected paint source in the existing flask row; the counts come from the flask in the run readout (`state.run`, `RunReadout`), and `DisplayListState` carries the selected source (`Sources/GamePresentation/DisplayListState.swift`); add a UI catalog entry with several liquids and a selection in `Sources/HUDRender/UICatalog.swift`. Same layout on macOS and iOS (touch targets unchanged). Out of scope: paint input, shop refills, swatch color source (Todo `hud-swatch-overlay-color-parity`).

## Acceptance
- Collecting and painting change the shown counts; a spent liquid leaves the row.
- An empty flask draws exactly what the HUD draws today (catalog image identical).
- The selected source is highlighted; the catalog has an entry with several liquids and one selected.
- Existing HUDRender tests pass unmodified.
