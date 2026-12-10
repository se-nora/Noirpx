---
id: character-paint-input-ios
title: Paint from the material palette on iOS with a radial menu and touch
status: planning
priority: 45
complexity: 6
track: noita
depends: [character-paint-inventory, material-palette-accounting-and-persistence]
blocked-by: []
areas: [input-adapters-ios, app-host]
runner: claude
---

## Why
The material palette is a core API with no touch input, so an iOS player
cannot choose or place collected liquids.

## Scope
A radial menu selects a palette material (`CaveRun.paletteMaterials` order)
and touch painting places it through `paintFromPalette(material:at:)`, at most
once per target per tick. Out of scope: macOS input, palette counts HUD,
sanctuary refills.

## Acceptance
- The radial menu lists exactly the materials the palette holds and selects one.
- Touch painting on an empty cell in reach places the selected material and
  spends one cell, once per target per tick.
- Existing movement, aim and cast touches keep working.

Open before Todo: how the radial menu opens, how painting shares the screen with touch aim and
cast, and whether the touch-control goals must land first.
