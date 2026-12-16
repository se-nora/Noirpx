---
id: flask-only-liquid-inventory
title: The flask is the only liquid inventory
status: todo
priority: 38
complexity: 6
track: noita
depends: []
blocked-by: []
areas: [character, sim-rules, persistence-core]
runner: claude
---

## Why
Nora decided the flask is the only liquid inventory: the palette from `character-paint-inventory` is removed rather than saved. PLAN.md pillar 2 (the player character and its tools). `CaveRun.collectFluid` (`Sources/SimulationCore/Session/CaveRun.swift`, line 1670) adds a collected cell to both the flask and `materialPalette`, while `pourFluid` takes it from the flask only. Collect, pour back, collect again therefore copies a palette cell each round (up to 99). The flask is saved (`SaveCodec` run state, `flaskContents`) and the palette is not (docs/interfaces/save-format.md line 457), so a reload keeps the flask and loses the palette. Only water, oil, acid and blood are collectible (`Flask.collectibleLiquids`, `Sources/SimulationCore/Session/Flask.swift`), so the 8-material palette cap is unreachable, and `MaterialDiscovery` (GamePresentation) only filters the brush picker, not the palette.

## Scope
The flask is the run's only liquid inventory; the material palette goes.
- Remove `materialPalette`, `paletteCount`, `paletteMaterials`, `paintFromPalette`, `addToPalette` and the palette field of `CarriedRunState` from `Sources/SimulationCore/Session/CaveRun.swift`, with their tests and doc entries. `collectFluid` fills the flask only.
- `CaveRun` gains one call that places a chosen flask material at a cell in reach and spends one flask cell, checked against the pre-tick snapshot so one target spends at most one cell per tick. This is the call `character-paint-input-macos` and `character-paint-input-ios` use.
- No save change: the flask is already saved (`flaskContents`), `SaveCodec.rulesVersion` stays.
- The collectible set stays water, oil, acid, blood (lava, steam, slime and magic liquid stay uncollectible, written in `docs/interfaces/cave-world-and-cave-run.md`); the `MaterialDiscovery` gate is documented as presentation-only.
- PLAN.md lines 891-894 are rewritten to the one-inventory design, recording why: one owner per collected cell, no copy on collect and pour, nothing unsaved.
- Out of scope: paint input, HUD, shop offers (flask refills are the flask fills of `sanctuary-shop-mix`), `DisplayColor.materialPalette` (the render color table, owned by `hud-swatch-overlay-color-parity`).

## Acceptance
- A test shows collect, pour, collect again cannot raise the flask count above the cells actually taken from the world.
- A test places a flask material with the new call: the cell appears, the flask count drops by one, and a second call on the same target in the same tick spends nothing.
- The flask after save and load equals the flask before it (round-trip test); no `rulesVersion` change.
- `grep -rn "paintFromPalette\|paletteCount\|paletteMaterials\|addToPalette" Sources AppleHost Tests` returns nothing. After `hud-swatch-overlay-color-parity`, `CaveRun.materialPalette` (different concept, intentionally unchanged) is the only remaining `materialPalette`.
- `docs/interfaces/cave-world-and-cave-run.md`, `docs/interfaces/save-format.md` and PLAN.md describe the flask as the one inventory.
