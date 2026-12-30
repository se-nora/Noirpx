---
id: surface-daylight
title: Daylight on the surface, fading into the cave ambient
status: todo
priority: 31
complexity: 5
epic: graphics
depends: [world-surface-opening]
blocked-by: []
areas: [rendering, renderer, app-host]
group: world-sky-parallax-stack
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): the only light besides
lamps and emitters is the cave ambient of 0.15, so a new surface would show
near-black terrain and a near-black witch in open air. With this goal the
surface is daylit, open air is day blue instead of cave wall, and the light
fades into darkness as the player goes down. It also keeps the later parallax
sky (`world-sky-parallax-stack`) from shipping over black ground.

## Scope

- The render frame carries an optional surface profile for streamed runs (none
  for Cave Run), per visible column: the surface depth from
  `world-surface-opening`'s `surfaceDepth(atX:)` and a daylight level derived
  from it. Open air means depth < surface depth.
- Daylight level: full in open air and on the terrain cells touching it,
  falling to 0 over about 16 cells by distance to the nearest generated
  open-air cell (not by depth in the column, or cliff faces go dark). It
  ignores material and digging.
- The level is added to the accumulated light before the clamp on every path
  that applies light: `Sources/GamePresentation/LightingPass.swift` (CPU map),
  the Metal `lightingCompute` kernel and host, the render graph, the witch
  layer and scenario capture. It can travel in the glint texel's `w` channel,
  so no new texture is needed. Self-light floor and water glint are unchanged.
- `BackgroundPattern.fill` paints open-air empty cells a flat day blue,
  world-locked like the cave styles, so chunk pixels may cache it.
- `docs/interfaces/host-and-input.md` "Background" rule is updated.
- One fixed day; player and coloured lights are meant to vanish in full
  daylight and show again through the fade.
- Out of scope: sun direction, occlusion-aware sunlight (shafts, overhang
  shadows), night and time of day, the parallax sky, biome ambient colour
  underground (`streamed-biome-ambient-light`), and any simulation, digest or
  save change.

## Acceptance

- Rock, the witch and a creature at or above the surface render at their base
  colours on the render graph, in scenario capture and in a hosted
  `MetalRendererTests` case.
- Light never increases with distance from open air; a cliff-face cell beside
  air is fully lit; beyond the fade the light map equals the one without
  daylight.
- CPU and Metal light maps agree within the existing parity tolerance with
  daylight, a wand light and an emitter in the fade zone.
- Adding a point light changes no open-air pixel, including those bordering
  terrain.
- Empty open-air cells are day blue and dug holes below the surface show the
  biome background; `rasterizeChunk` and the full raster agree.
- Frames without a surface are byte-identical to before; digests and saves are
  unchanged.
- A headless surface screenshot shows lit terrain and witch with no cave wall
  pattern above ground, and a time-boxed showcase walks from the surface into
  a cave.

## Result
