---
id: hud-swatch-overlay-color-parity
title: HUD material swatches show the world's material colour from one source
status: inprogress
priority: 40
complexity: 2
track: noita
depends: [overlay-color-channel-order]
blocked-by: []
areas: [hud, ui, rendering]
---

## Why

The HUD keeps its own literal colour table for materials,
`DisplayColor.materialPalette` in `Sources/GamePresentation/DisplayList.swift`,
documented as independent of `FixturePixels.materialColor`. The two disagree:
fire is (255,106,50) in the HUD and (231,76,60) in the world, lava is pure
(255,0,0), acid pure (0,255,0). The table covers 16 of the `Material` cases;
the rest fall back to magenta through `DisplayColor.material(_:)` and to white
through `DisplayListRaster.drawSwatch`, two different fallbacks for the same
miss. A player who picks a material in the HUD (paint bar, wand edit,
crafting, world map legend) sees one colour and then another in the world,
and a new material silently gets a fallback swatch.

Projectiles, debris and the blast flash already read
`FixturePixels.materialColor`; the swatches are the last second table.

## Scope

- Assumption (no owner decision recorded; revert is one function): a swatch
  shows the material's flat world colour, `FixturePixels.materialColor`,
  unlit and without shimmer or burning state. The HUD is drawn unlit, so no
  brighter HUD variant is needed for contrast.
- `DisplayColor.material(_:)` converts from `FixturePixels.materialColor`
  through the shared 0xAABBGGRR accessors. `.empty` stays the transparent
  swatch (0,0,0,0). The literal `materialPalette` table goes.
- One lookup for every user: `DisplayListRaster.drawSwatch`, `HudBar.swift`,
  `InGameComponents.swift`, `WandEditLayout.swift`, `CraftingLayout.swift`,
  `WorldMapOverlay.swift`, `Sources/HUDRender/main.swift`. No magenta or white
  fallback remains, since the source is exhaustive over `Material`.
- A swatch whose colour is close to its panel background stays findable: if
  any material's colour differs from the panel fill by less than a contrast
  threshold named in the test, the swatch gets the existing stroke outline
  (decided per component at delivery, stated in `## Result`).

Non-goals: world material colours, overlay byte order, HUD layout, per-cell
colour variation, the world map's own terrain rendering beyond its legend
swatches.

## Acceptance

- Unit test looping over `Material.allCases`: `DisplayColor.material(m)` has
  the RGB of `FixturePixels.materialColor(m)` and alpha 255, except `.empty`,
  which is transparent.
- Unit test: a rasterized swatch item for fire has the bytes (231,76,60,255)
  at its centre pixel.
- `grep -rn "materialPalette" Sources Tests AppleHost` returns nothing.
- `HUDRender --catalog <dir>` pictures before and after are attached in the QA
  evidence; the changed pictures differ only in swatch pixels (and outlines,
  if added).
- Showcase: no sandbox scenario fits (playback draws no material swatches);
  `## Result` says so and the UI catalog pictures are the visual evidence.
- `scripts/checks.sh --full` passes; the macOS app builds and launches.

## Result

Written at delivery.
