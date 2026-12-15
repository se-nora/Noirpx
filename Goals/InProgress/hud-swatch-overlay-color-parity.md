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
- `grep -rn "materialPalette" Sources/GamePresentation Sources/HUDRender Tests/GamePresentationTests AppleHost` returns nothing.
- `HUDRender --catalog <dir>` pictures before and after are attached in the QA
  evidence; the changed pictures differ only in swatch pixels (and outlines,
  if added).
- Showcase: no sandbox scenario fits (playback draws no material swatches);
  `## Result` says so and the UI catalog pictures are the visual evidence.
- `scripts/checks.sh --full` passes; the macOS app builds and launches.

## Result

### Per-component outline decisions

- **Crafting panel**: Contrast-based outlines enabled. Panel background is `rgba(40, 40, 40, 255)`. Materials whose world color contrasts less than 3:1 against this background receive a 1px white or black stroke (whichever contrasts more).
- **Wand edit panel**: Contrast-based outlines enabled. Slot background is `rgba(40, 40, 40, 255)`, same logic as crafting.
- **World map legend (below-map)**: Contrast-based outlines enabled for Gold and Magic Liquid swatches only. Panel backdrop is `rgba(10, 10, 20, 255)`. Non-material swatches (Sanctuary, Biome, Spawn) have no outline.
- **World map legend (on-map)**: Contrast-based outlines enabled for Gold and Magic Liquid swatches only. Panel is `rgba(0, 0, 0, 200)` (translucent). Alpha is excluded from contrast calculations per the RGB-only convention. Non-material swatches unchanged.
- **Material picker**: Unconditional dim stroke (`HUDPanelStyle.dim = rgba(160, 160, 160, 255)`) on all swatches. No contrast-based logic; the stroke is always present.
- **Flask (HudBar)**: Unconditional stroke `rgba(60, 60, 60, 255)` on all flask material swatches. No contrast-based logic; the stroke is always present.

### Sandbox scenario

No sandbox scenario fits this change. Scenario playback (`state.sandboxPlayback`) draws no material swatches — it renders world geometry only, without HUD panels, crafting, wand edit, world map, material picker, or flask. The UI catalog pictures are the visual evidence for this goal.

### Visual evidence summary

In addition to swatch pixels, the world-map POI cell color (`mapCellColor` at line 194) and POI marker color (`poiColor` at line 203) also change because they use `.material(.gold)` and `.material(.magicLiquid)` respectively. Pixel diffs for those legend entries reflect the new world-material color fidelity.
