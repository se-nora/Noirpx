---
id: character-paint-input-macos
title: Paint collected liquids on macOS with a paint-source key
status: planning
priority: 40
complexity: 5
track: noita
depends: [character-paint-inventory, material-palette-accounting-and-persistence]
blocked-by: [nora-decision-palette-vs-flask]
areas: [app-host, simulation-worker]
runner: claude
---

## Why
PLAN.md pillar 2 (the player character and its tools). `CaveRun.paintFromPalette` places collected liquids, but no host input reaches it: the left mouse button (`AppleHost/InputMetalView_macOS.swift` paint path, `GameModel.paint`/`paintStroke`) paints the free, unlimited dev brush, and number keys only pick that brush (`GameModel.selectMaterialShortcut`, line 974). A macOS player cannot spend collected liquid.

## Scope
Add a paint source to the macOS host: the free brush (today's behavior) or a stocked liquid from the run's liquid inventory (`material-palette-accounting-and-persistence` decides which inventory). `X` cycles the source (unused in the key list, docs/interfaces/hud.md lines 180-190); number keys keep selecting the dev brush. With a stocked liquid selected, left-click paints through a new `SimulationWorker` command (beside `.paint`, `AppleHost/SimulationWorker.swift`, line 1027) that calls the run's spend-and-place API, at most once per target cell per tick (the core checks the pre-tick snapshot, so a repeat on one target would spend a cell each time). Out of scope: iOS, HUD counts, shop refills, paint audio.

## Acceptance
- With collected water, cycling the source to water and holding left-click on an empty cell in reach adds water there and lowers the count by one per painted cell.
- Holding on one target across several host frames of one tick spends one cell.
- With the free brush selected, number keys and mouse painting behave as before (existing `GameModelSandboxTests` and input tests pass unmodified).
- A headless test drives the new command through the worker and reads the count.

## Blocked
Which liquid inventory model does the run use? Today one collected cell counts in both the flask and the material palette (PLAN.md lines 891-894, merged 0.273.0 `character-paint-inventory`). A pour returns only the flask's copy, so collect, pour, collect again adds a palette cell each round, and a save keeps the flask and drops the palette.
1. The flask is the only liquid inventory: the palette is removed and paint spends flask cells. Recommended: no save change, and the flask fills of Todo `sanctuary-shop-mix` cover refills (`sanctuary-palette-refills` is then dropped). This removes the palette merged in 0.273.0.
2. Flask and palette stay as two stocks: a collect fills the flask only, an explicit transfer moves cells into the palette, and the palette is saved (`SaveCodec.rulesVersion` bump).
3. Something else.
