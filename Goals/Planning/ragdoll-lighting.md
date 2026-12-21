---
id: ragdoll-lighting
title: Witch casts shadows; wand tip is a light
status: planning
priority: 58
complexity: 6
track: noita
depends: [ragdoll-render-layer, emissive-light-merging, projectile-origin-and-light-interpolation]
blocked-by: []
areas: [rendering, renderer]
runner: claude
group: ""
---

## Why

Creatures do not occlude light today; the attenuation mask comes only from snapshot cells (LightingPass
`lightMasks`, MetalRenderer.swift:894-899). The wand tip is a natural emitter but `emissive-light-merging`
merges emitters per kind in 4x4 blocks, and lights are not interpolated.

## Scope

- Add the body's cells to the attenuation mask (CPU mask edit, kernel cost unchanged).
- The wand tip is an emissive light that is exempt from merging and follows the interpolated tip position.
- Order: cells first (option a is already free from the render layer), then body shadows.

## Acceptance

- The witch's body shades the cells behind it from a nearby light; the CPU light map is otherwise byte-identical.
- GPU lighting p50 rises by at most 0.1 ms on the cave scene.
- Showcase scenario: wand glow on cave walls; rendered MP4 path is part of the QA evidence.
