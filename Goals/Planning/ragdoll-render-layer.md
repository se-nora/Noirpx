---
id: ragdoll-render-layer
title: Sub-pixel witch raster lit by the light map
status: planning
priority: 56
complexity: 7
track: noita
depends: [ragdoll-publish, particle-layer-blend-dedupe, blast-flash-ring-single-blend]
blocked-by: []
areas: [rendering, renderer]
runner: claude
group: ""
---

## Why

The world renders at about 4 to 8 pixels per cell; the witch is designed at 4 sub-pixels per cell (36 px tall).
`LayerOutput` is one pixel per cell and composites use fixed layer indices (RenderGraph.swift:71-83, 205-304;
MetalRenderer.swift:745-818), so a full 4x layer does not fit. The HUD texture (MetalRenderer.swift:863-866,
1453-1468) is the precedent for a non-cell-sized texture sampled by UV.

## Scope

- A pure GamePresentation function rasterises a sprite-local buffer (about 40x48 sub-pixels) from the joints:
  capsules, circles and polygons, cel shading and a 1 px outline, palette from `w36.py` `COLORS`. Never allocate
  a full-viewport array per frame.
- Metal: upload it as a small texture, sample it in `fragmentMain` before `noirpxLit` by a world-rect uniform,
  nearest filtering, so the light map's linear sampler gives smooth light across the sprite.
- CPU and capture path (CaptureComparison/ScenarioRender.swift): composite after the nearest upscale and multiply by
  the light map, so showcase MP4s show the character.
- Placement uses `LightingPass.projectionCamera` so it follows camera rounding and zoom.

## Acceptance

- CPU vs Metal frame difference for scenes with the witch stays <= 2/255.
- The sprite buffer is rendered into a reused buffer (no per-frame allocation).
- Showcase scenario: witch in a lit cave and in darkness; rendered MP4 path is part of the QA evidence.
- Frame time with the witch is within 0.1 ms of the same scene without it.
