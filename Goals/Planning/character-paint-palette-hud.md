---
id: character-paint-palette-hud
title: Show material palette counts on the HUD
status: planning
priority: 42
complexity: 4
track: noita
depends: [character-paint-inventory]
blocked-by: []
areas: [app-host, ui]
runner: claude
---

## Why
A player cannot see which materials the palette holds or how many cells are
left.

## Scope
Publish `CaveRun.paletteMaterials` and `paletteCount(for:)` to hosts and draw
the materials with their counts on the HUD for macOS and iOS, with a UI catalog
entry in `Sources/HUDRender/UICatalog.swift`. Out of scope: paint input,
sanctuary refills.

## Acceptance
- Collecting and painting change the shown counts, and a spent material leaves
  the HUD.
- An empty palette draws nothing new.
- The UI catalog has an entry with several palette materials.

Open before Todo: HUD placement on both platforms and whether the selected material is
highlighted here or by the input goals.
