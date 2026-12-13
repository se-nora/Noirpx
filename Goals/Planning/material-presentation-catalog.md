---
id: material-presentation-catalog
title: One presentation row per material for colors and names
status: planning
priority: 45
complexity: 5
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [presentation]
---

## Why
SimulationCore material definitions come from one catalog, but GamePresentation still spreads each material's colors and names over separate per-material switches and tables, so adding a material takes more than one palette entry.

## Scope
Declare each material's presentation data (palette colors, display names, optics, emission, light category, map markers) once, one row per `Material`, in GamePresentation; existing readers take their values from it, including `MaterialOptics.swift`, `FixturePixels.swift`, `RenderFrame.swift` and `WorldMap.swift`. The first slice of this split is the simulation catalog from `material-property-catalog`.

## Acceptance
- Adding a material is one enum case, one simulation catalog row and one presentation row.
- A test iterates every `Material` case and finds its presentation row.
- Rendered colors and names are identical to before for every material.

## Result
