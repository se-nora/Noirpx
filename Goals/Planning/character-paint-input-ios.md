---
id: character-paint-input-ios
title: Paint collected liquids on iOS through the paint mode
status: planning
priority: 45
complexity: 6
track: noita
depends: [character-paint-inventory, material-palette-accounting-and-persistence, character-paint-input-macos, touch-cast-button]
blocked-by: [nora-decision-palette-vs-flask]
areas: [input-adapters-ios, app-host, ui]
runner: claude
---

## Why
PLAN.md pillar 2 (the player character and its tools). Collected liquids can be spent only through the core API; on iOS the touch painting in `AppleHost/InputMetalView_iOS.swift` (`paint(touch)`, one painting touch) places the free dev brush. A touch player cannot choose or place stocked liquid.

## Scope
Reuse the paint mode that Todo `touch-cast-button` adds rather than a second mode toggle: in paint mode a radial menu (opened by a long press on the paint control) lists the liquid inventory and the free brush as sources, and a touch paints the selected source through the same worker command as `character-paint-input-macos`, at most once per target per tick. Out of scope: macOS input, HUD counts, shop refills, new touch layouts (owned by `touch-aim-drag`, `touch-virtual-stick`, `touch-cast-button`).

## Acceptance
- The radial menu lists exactly the stocked liquids plus the free brush and selects one.
- A touch on an empty cell in reach places the selected liquid and spends one cell, once per target per tick.
- Movement, aim and cast touches keep working (existing iOS input tests pass unmodified).
- The paint worker command is shared with macOS; no second spend path exists.

## Blocked
Which liquid inventory model does the run use? Today one collected cell counts in both the flask and the material palette (PLAN.md lines 891-894, merged 0.273.0 `character-paint-inventory`). A pour returns only the flask's copy, so collect, pour, collect again adds a palette cell each round, and a save keeps the flask and drops the palette.
1. The flask is the only liquid inventory: the palette is removed and paint spends flask cells. Recommended: no save change, and the flask fills of Todo `sanctuary-shop-mix` cover refills (`sanctuary-palette-refills` is then dropped). This removes the palette merged in 0.273.0.
2. Flask and palette stay as two stocks: a collect fills the flask only, an explicit transfer moves cells into the palette, and the palette is saved (`SaveCodec.rulesVersion` bump).
3. Something else.
