---
id: character-paint-input-ios
title: Paint collected liquids on iOS through the paint mode
status: todo
priority: 45
complexity: 3
epic: controls
depends: [flask-only-liquid-inventory, character-paint-input-macos, touch-adapter-host-wiring]
blocked-by: []
areas: [app-host, ui]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
PLAN.md pillar 2 (the player character and its tools). Collected liquids can be spent only through the core API; on iOS a world touch in paint mode places the free dev brush. A touch player cannot choose or place liquid from the flask.

## Scope
Reuse the paint switch that `touch-cast-button` draws and `touch-adapter-host-wiring` connects; no second mode switch. The paint source (the free brush or one of the flask's materials) is chosen in the existing material picker. With a flask source selected, a world touch in paint mode paints it through the same worker command as `character-paint-input-macos`, at most once per target per tick. Out of scope: macOS input, HUD counts, shop refills, move, aim and fire controls.

## Acceptance
- The material picker offers exactly the flask's materials plus the free brush as paint sources and selects one.
- A touch in paint mode on an empty cell in reach places the selected liquid and spends one flask cell, once per target per tick.
- With paint mode off a world touch spends nothing; an empty flask or a target out of reach changes nothing.
- Movement, aim and fire keep working (existing iOS input tests pass unmodified).
- The paint worker command is shared with macOS; no second spend path exists.
