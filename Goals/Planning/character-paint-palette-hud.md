---
id: character-paint-palette-hud
title: Show liquid counts and the paint source on the HUD
status: planning
priority: 42
complexity: 4
track: noita
depends: [character-paint-inventory, material-palette-accounting-and-persistence]
blocked-by: [nora-decision-palette-vs-flask]
areas: [hud, ui, app-host]
runner: claude
---

## Why
PLAN.md pillar 2 (the player character and its tools). The HUD flask row (`Sources/GamePresentation/HudBar.swift`, docs/interfaces/hud.md lines 70-82) draws material swatches without counts, so a player cannot see how many cells of each liquid are left, nor which source the paint input will spend.

## Scope
Draw a count beside each swatch of the liquid inventory and highlight the selected paint source in the existing flask row; `DisplayListState` carries the counts and the selected source (`Sources/GamePresentation/DisplayListState.swift`); add a UI catalog entry with several liquids and a selection in `Sources/HUDRender/UICatalog.swift`. Same layout on macOS and iOS (touch targets unchanged). Out of scope: paint input, shop refills, swatch color source (Todo `hud-swatch-overlay-color-parity`).

## Acceptance
- Collecting and painting change the shown counts; a spent liquid leaves the row.
- An empty inventory draws exactly what the HUD draws today (catalog image identical).
- The selected source is highlighted; the catalog has an entry with several liquids and one selected.
- Existing HUDRender tests pass unmodified.

## Blocked
Which liquid inventory model does the run use? Today one collected cell counts in both the flask and the material palette (PLAN.md lines 891-894, merged 0.273.0 `character-paint-inventory`). A pour returns only the flask's copy, so collect, pour, collect again adds a palette cell each round, and a save keeps the flask and drops the palette.
1. The flask is the only liquid inventory: the palette is removed and paint spends flask cells. Recommended: no save change, and the flask fills of Todo `sanctuary-shop-mix` cover refills (`sanctuary-palette-refills` is then dropped). This removes the palette merged in 0.273.0.
2. Flask and palette stay as two stocks: a collect fills the flask only, an explicit transfer moves cells into the palette, and the palette is saved (`SaveCodec.rulesVersion` bump).
3. Something else.
