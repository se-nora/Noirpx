---
id: world-sky-parallax-stack
title: Layered parallax sky above the surface
status: todo
priority: 31
complexity: 6
epic: graphics
depends: [world-background-rendering, world-surface-opening, surface-daylight, renderer-atlas-effective-incremental]
blocked-by: []
areas: [rendering, renderer, app-host]
group: world-sky-parallax-stack
runner: claude
refinement-costs: 8.05
refinement-costs-architect: 2.72
refinement-costs-manager: 4.77
refinement-costs-po: 0.56
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): above ground the
background is distant scenery, with a sun, hills and clouds that scroll slower
than the camera to give depth, as in Noita. The underground biome background
is world-locked; this is its above-ground counterpart. It replaces the flat
day-blue fill that `surface-daylight` puts behind open air.

## Scope

- Behind the surface's open air, back to front: a gradient sky (fixed to the
  screen), a whole sun disc, at least 3 hill or mountain ridge layers that
  haze paler with distance, and 1 cloud layer (a second is optional). Colours
  and shapes are procedural integer patterns in code, no assets. Haze and tint
  are baked into each layer's colour; only clouds need opacity.
- One fixed day look. There is no night, moon or time of day: nothing in the
  game produces one, so a night value would be dead code.
- A pixel is one cell of the viewport grid before upscaling. Layers move with
  the rounded camera cell by integer factors in 1/256 (horizontal and
  vertical), floored the same way for negative cameras, anchored to the
  surface goal's constant horizon depth and to the centre column so landscape
  and portrait agree there. Camera zoom is ignored, as the rasters ignore it.
- The sky depends on the camera, so it never goes into cached chunk pixels:
  the material base leaves open-air empty cells as coverage holes (alpha 0),
  one shared function paints the sky behind them as the first render-graph
  layer (`Sources/GamePresentation/BackgroundPass.swift` today), and the
  image uploaded or exported is opaque. It builds on the chunk pixel cache of
  `renderer-atlas-effective-incremental`.
- The same function serves the Metal host, the render graph and scenario
  capture. `docs/interfaces/host-and-input.md` "Background" rule is updated.
- Sky pixels lie only in open air, which `surface-daylight` composites at
  base colour, so no lighting change is needed and point lights cannot change
  them.
- Keep the cost bounded: each ridge pixel written once (nearest first), one
  gradient colour per row, clouds only in their own rows, no work when no
  open air is in view.
- Fire and steam above the surface keep their own opaque colour.
- Out of scope: night, time of day, weather, cloud drift over time, any light
  on the sky, per-biome or registry-driven sky data, surface props,
  vegetation and creatures, the underground background, and any simulation,
  digest or save change.

## Acceptance

- A test moves the camera by D cells on each axis, including negative
  coordinates: every layer shifts by D x factor / 256 within 1 cell, and each
  farther layer moves strictly less than the nearer one.
- Open-air empty cells show sky, dug cells below the surface show the biome
  background, material always covers the sky, and a fully underground view
  has no sky pixel.
- A long horizontal pan shows no tiling seam, and in every column no plain
  gradient pixel appears between the nearest ridge and the terrain.
- A headless surface state at spawn (a route in `scripts/headless-states/`)
  shows the gradient, the whole sun, all 3 ridges and a cloud, no cave
  pattern or gap above the terrain, and witch and terrain silhouettes that
  read clearly against the sky. A test finds each layer above a stated
  minimum pixel share in that view, with distinct colours.
- Adding a point light changes no open-air pixel on the render graph, in
  scenario capture and in a hosted `MetalRendererTests` case.
- The same camera and seed give identical sky bytes, the live renderer and
  scenario capture agree, and landscape and portrait agree on the centre
  column.
- Exported images are alpha 255 everywhere; a frame without a surface (Cave
  Run) is byte-identical to before; underground captures and existing
  scenario fingerprints do not move.
- A `NOIRPX_BENCHMARK=1` benchmark reports the cost with the sky, with the sky
  off and for an underground view; underground stays within run-to-run
  spread. `## Result` records the numbers as local Mac only, with iPhone
  performance and portrait framing marked unverified.
- A visual check in the headless streamed run and a time-boxed showcase
  scenario that pans across the surface and then below it, with a recorded
  fingerprint.

## Result
