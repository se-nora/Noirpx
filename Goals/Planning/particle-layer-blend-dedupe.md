---
id: particle-layer-blend-dedupe
title: One shared source-over blend for the particle layer
status: planning
priority: 40
track: noita
depends: [overlay-color-channel-order]
blocked-by: []
areas: [rendering, renderer]
---

## Why

`RenderGraph.blendParticleLayerOver` and two copies in `MetalRenderer`
(near lines 676 and 1341) repeat the same source-over blend. Three copies of
per-channel arithmetic can drift apart, which is the class of bug
`overlay-color-channel-order` just removed for the blast flash.

## Scope

- Move the particle-layer blend into one shared function, next to
  `FixturePixels.blendBlastFlash`, and call it from `RenderGraph` and both
  `MetalRenderer` sites.
- Output stays byte-identical; existing render and Metal tests pass unmodified.
- Out of scope: changing the blend formula, the flash blend, lighting.

Open questions:

- Do the two `MetalRenderer` copies truly match `RenderGraph`'s rounding, or
  has one already drifted? A byte-identical claim needs a test before the
  merge of the copies.
- Is the right home `FixturePixels` or a small blend helper in the render
  graph module?

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
