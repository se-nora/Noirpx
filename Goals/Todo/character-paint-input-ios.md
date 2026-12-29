---
id: character-paint-input-ios
title: Paint collected liquids on iOS through the paint mode
status: todo
priority: 45
complexity: 6
track: noita
depends: [flask-only-liquid-inventory, character-paint-input-macos, touch-cast-button]
blocked-by: []
areas: [input-adapters-ios, app-host, ui]
runner: claude
refinement-costs: 0.39
refinement-costs-general-purpose: 0.36
refinement-costs-manager: 0.03
---

## Why
PLAN.md pillar 2 (the player character and its tools). Collected liquids can be spent only through the core API; on iOS the touch painting in `AppleHost/InputMetalView_iOS.swift` (`paint(touch)`, one painting touch) places the free dev brush. A touch player cannot choose or place liquid from the flask.

## Scope
Reuse the paint mode that Todo `touch-cast-button` adds rather than a second mode toggle: in paint mode a radial menu (opened by a long press on the paint control) lists the flask's materials and the free brush as sources, and a touch paints the selected source through the same worker command as `character-paint-input-macos`, at most once per target per tick. Out of scope: macOS input, HUD counts, shop refills, new touch layouts (owned by `touch-aim-drag`, `touch-virtual-stick`, `touch-cast-button`).

## Acceptance
- The radial menu lists exactly the flask's materials plus the free brush and selects one.
- A touch on an empty cell in reach places the selected liquid and spends one flask cell, once per target per tick.
- Movement, aim and cast touches keep working (existing iOS input tests pass unmodified).
- The paint worker command is shared with macOS; no second spend path exists.
