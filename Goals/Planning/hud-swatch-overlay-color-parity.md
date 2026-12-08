---
id: hud-swatch-overlay-color-parity
title: Decide whether HUD material swatches match the overlay and cell colours
status: planning
priority: 40
track: noita
depends: [overlay-color-channel-order]
blocked-by: []
areas: [hud, rendering]
---

## Why

`overlay-color-channel-order` made projectile, debris, and blast-flash colours
agree with the cell palettes. The HUD material swatches
(`DisplayList.materialPalette`) are a third table and still differ, for example
fire (255,106,50) there against (231,76,60) in the world. A player picking a
material from the HUD sees one colour and then sees another in the world.

## Scope

- Decide whether the swatches should equal the cell/overlay colours, or stay a
  separate, deliberately brighter HUD palette.
- If they should match, read the colour from the one shared source instead of
  keeping a second literal table, and pin it with a test over
  `Material.allCases`.
- Out of scope: cell palettes, overlay byte order, HUD layout.

Open questions:

- Is the brighter HUD palette intentional (contrast on the dark panel)? If so,
  document that on `materialPalette` and drop this goal.
- Do swatches for light-emitting materials show the lit or the unlit colour?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
