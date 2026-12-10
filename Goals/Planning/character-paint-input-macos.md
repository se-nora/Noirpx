---
id: character-paint-input-macos
title: Paint from the material palette with keyboard and mouse
status: planning
priority: 40
complexity: 5
track: noita
depends: [character-paint-inventory, material-palette-accounting-and-persistence]
blocked-by: []
areas: [app-host]
runner: claude
---

## Why
`CaveRun.paintFromPalette` places collected liquids, but no host input reaches
it, so a macOS player cannot use the material palette.

## Scope
Number keys select a palette material (`CaveRun.paletteMaterials` order) and
holding the paint input places it at the cursor through
`paintFromPalette(material:at:)`. The host paints at most once per target per
tick: the core checks the pre-tick snapshot, so a repeated same-tick call on one
target spends a cell each time. Out of scope: iOS input, palette HUD, sanctuary
refills, paint audio.

## Acceptance
- With collected water, selecting it by number key and holding the paint input
  on an empty cell in reach adds water there and lowers the count by one per
  painted cell.
- Holding the input on one target across several host frames of the same tick
  spends one cell.
- With no palette material selected, the existing number-key behavior is
  unchanged.

Open before Todo: number keys already pick the dev brush material
(`GameModel.selectMaterialShortcut`), so decide how palette selection replaces or
coexists with it and which input is the paint button.
