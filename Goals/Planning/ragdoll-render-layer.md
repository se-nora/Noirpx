---
id: ragdoll-render-layer
title: Sub-pixel witch raster lit by the light map
status: planning
priority: 9
complexity: 8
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
- Placement uses `LightingPass.projectionCamera` so it follows camera rounding and zoom, and the same previous
  frame and alpha as the camera.
- Hard cutover, in the same change that first draws the witch (`ragdoll-publish` leaves it here): remove all
  three flat-block draws (MaterialPassCPU.swift, used by the app; `FixturePixels.rasterize`, used by MP4s and
  captures; `FixturePixels.rasterizeFromRenderFrame`, used by parity tests). The hazard contrast marks sit on top
  of the block today: draw them over the sprite, from the published frame instead of `camera.targetCenter`.
- Update the PLAN.md entry saying only creatures and projectiles are drawn between ticks.
- If a refinement splits this goal, no merge may leave the player undrawn or drawn twice.

## Acceptance

- CPU vs Metal frame difference for scenes with the witch stays <= 2/255.
- The sprite buffer is rendered into a reused buffer (no per-frame allocation).
- Frame time with the witch is within 0.1 ms of the same scene without it.
- `grep -rn e6e2b4 Sources` finds nothing.
- Hazard marks stay on the same cells and are visible over the sprite, in both run types; their black or white
  choice may change. Tests that assert the flat block's pixels are rewritten (FireOverlayTests.swift,
  GamePresentationTests.swift, RenderGraphTests.swift); no mark-cell assertion changes its cells.
- Moving 4 cells per tick, at alpha 0.5 the witch is drawn at the midpoint; her screen position stays consistent
  while the camera follows at alphas 0 to 1; a new run or teleport draws her without a blend.
- Showcase scenario: the witch walks, steps up and jumps, in a lit cave and in darkness; the rendered MP4 path
  is part of the QA evidence.
- The pass watches the running app and records how creature and projectile motion looks against the witch.
- `scripts/checks.sh --full` passes.
