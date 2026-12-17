---
id: material-presentation-catalog
title: One presentation row per material for colors, names and lighting
status: inprogress
priority: 45
complexity: 6
runner: claude
track: noita
depends: [material-property-catalog]
blocked-by: []
areas: [rendering, renderer, hud]
---

## Why
PLAN.md pillar 1 (a living material world that data extends). SimulationCore material definitions come from one `MaterialProperties` catalog, but the presentation of a material is still spread over six per-material tables in GamePresentation, so a new material needs six edits and a mistake in one shows only as a wrong color or a missing name.

## Scope
Declare each material's presentation data once, one row per `Material`, in a new `MaterialPresentation` table in `Sources/GamePresentation/`, and make the existing readers take their values from it:
- `FixturePixels` (`Sources/GamePresentation/FixturePixels.swift`): overlay color `materialColor` (line 162), the four-color cell palettes and `palettePointers` (lit and burning variants for pitch and oil), `isShimmerMaterial`, `emissiveLight` (line 140). `MaterialAtlas` already derives from `palettePointers` and needs no switch.
- `MaterialOptics.of` (`Sources/GamePresentation/MaterialOptics.swift`, line 27): penetration depth and transmission.
- `RenderLightSource.LightType.emissiveMaterialType` (`Sources/GamePresentation/RenderFrame.swift`, line 211): the light category.
- Display names: `Material.wandName` (`Sources/GamePresentation/WandCasting.swift`, line 105, also the brush title and `MaterialProbe` via `materialName`) and `HUDAccessibility.materialName` (`Sources/GamePresentation/HUDAccessibility.swift`, line 323). The two tables differ today ("Lamp oil" and "Oil", "Rock" and "Solid", "Magic liquid" and "Magic Liquid"), so the row carries both strings and both stay byte-identical.

Non-goals: the HUD swatch table `DisplayColor.materialPalette` (`DisplayList.swift`, line 32), owned by Todo `hud-swatch-overlay-color-parity`, which can read the new row afterwards; `WorldMap` point-of-interest flags (`WorldMap.swift`, line 217: a gold, magic liquid and sanctuary wall detection rule, not a material's look), shader or Metal changes, `MaterialOptics` values, any new color or name, creature colors. The simulation side (`MaterialCatalog.swift`) stays as it is.

## Acceptance
- Adding a material is one enum case, one simulation catalog row and one presentation row: a probe case without a presentation row fails the build at the table's exhaustive switch.
- A test iterates every `Material` case and finds its presentation row.
- Before the change, a test records for every material (all 21): `materialColor`, the four `cellColor` palette entries lit and burning, shimmer flag, `emissiveLight` lit and burning, `MaterialOptics`, light category, `wandName`, accessibility name; after the change the same values are equal. The test stays as a pin.
- `swift test` for GamePresentation and a `HUDRender --catalog` render before and after are byte-identical; the headless `scripts/noirpx-headless goto` frames of a cave with water, lava, oil and fire are pixel-identical.
