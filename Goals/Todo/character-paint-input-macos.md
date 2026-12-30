---
id: character-paint-input-macos
title: Paint collected liquids on macOS with a paint-source key
status: todo
priority: 40
complexity: 5
epic: controls
depends: [flask-only-liquid-inventory]
blocked-by: []
areas: [app-host, simulation-worker]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
PLAN.md pillar 2 (the player character and its tools). Collected liquid sits in the flask, but no host input spends it as paint: the left mouse button (`AppleHost/InputMetalView_macOS.swift` paint path, `GameModel.paint`/`paintStroke`) paints the free, unlimited dev brush, and number keys only pick that brush (`GameModel.selectMaterialShortcut`, line 974). A macOS player cannot spend collected liquid.

## Scope
Add a paint source to the macOS host: the free brush (today's behavior) or a material in the flask, the run's only liquid inventory (`flask-only-liquid-inventory`). `X` cycles the source (unused in the key list, docs/interfaces/hud.md lines 180-190); number keys keep selecting the dev brush. While the sanctuary panel claims `X` for paging (`sanctuary-shop-keyboard-reach`), the panel wins and the source does not change. With a stocked liquid selected, left-click paints through a new `SimulationWorker` command (beside `.paint`, `AppleHost/SimulationWorker.swift`, line 1027) that calls the flask place-and-spend call from `flask-only-liquid-inventory`, at most once per target cell per tick (the core call enforces this; the host does not resend a target within one tick). Out of scope: iOS, HUD counts, shop refills, paint audio.

## Acceptance
- With water in the flask, cycling the source to water and holding left-click on an empty cell in reach adds water there and lowers the flask count by one per painted cell.
- Holding on one target across several host frames of one tick spends one cell.
- With the free brush selected, number keys and mouse painting behave as before (existing `GameModelSandboxTests` and input tests pass unmodified).
- A headless test drives the new command through the worker and reads the count.
