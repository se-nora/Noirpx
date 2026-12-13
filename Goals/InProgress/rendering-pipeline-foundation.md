---
id: rendering-pipeline-foundation
title: Rendering pipeline foundation
status: inprogress
priority: 42
complexity: 3
track: noita
depends: [render-frame-contract, render-graph-infrastructure, material-tile-atlas, creature-sprite-rendering, gpu-particle-system, dynamic-lighting-occlusion, camera-follow-interpolation]
blocked-by: []
areas: [rendering, platform, sim-engine]
group: ""
runner: claude
---

## Why

PLAN.md pillar 2 lists "rendering pipeline (partial Metal)" as incomplete. The current `GamePresentation` has basic Metal setup but lacks a structured render graph: material tiles, creature sprites, particle systems, lighting, post-process, and UI layers. A proper pipeline separates simulation state publishing from rendering consumption, supports interpolation for smooth visuals at any frame rate, and is testable headless.

This parent goal tracks the full rendering pipeline foundation. It is broken into independent sub-goals that can run in parallel after the contract and graph infrastructure are established.

## Scope

**Parent goal (this file):** Coordinates the overall rendering pipeline foundation. Does not implement anything directly.

**Sub-goals (implemented separately):**

1. `render-frame-contract` (P0): Define `RenderFrame` struct published each tick with material dirty rects, creature states, particle emitters, light sources, camera transform. Simulation publishes; renderer consumes without mutating. Headless test validates structure.

2. `render-graph-infrastructure` (P0): Layer enum (background, materials, creatures, projectiles, particles, lighting, UI), `RenderGraph` with ordered passes, `RenderContext` (viewport, frame index, interpolation alpha). Extract current CPU raster passes into graph. Headless mode executes graph without Metal device, validates layer outputs.

3. `material-tile-atlas` (P1): Replace per-cell CPU palette with GPU tile atlas (single 2D atlas). Animated materials (water, lava, fire, steam, acid, blood, slime, magicLiquid) via frame index in shader. Biome tinting via uniform/per-chunk palette offset.

4. `creature-sprite-rendering` (P1): Sprite sheet atlas per creature kind (procedural at startup). Animation state machine: idle, walk, attack, hurt, death. Facing (left/right). Hit flash (white overlay, 4 ticks).

5. `gpu-particle-system` (P1): Simulation spawns emitters (explosion, blood, magic, environmental) in RenderFrame. GPU vertex shader with instanced draw updates particles (position, velocity, lifetime, color). Render as quads in particle layer.

6. `dynamic-lighting-occlusion` (P1): Light sources in RenderFrame (fire, lava, spells, creatures). Light occlusion by solid materials (screen-space ray-march in fragment shader). Ambient uniform. Replace current full-frame lightMap with point light buffer + occlusion.

7. `camera-follow-interpolation` (P1): Camera in RenderFrame has target, position, velocity, zoom, shake offset. Follow with configurable lerp. Shake on explosion/impact events (amplitude, decay, duration). Zoom on events. Interpolation: renderer holds last two RenderFrames, interpolates positions at display rate.

## Acceptance

- All sub-goals merged to main
- Simulation publishes `RenderFrame` each tick; renderer consumes without mutating simulation
- Render graph executes headless without Metal device, validates frame structure
- Materials, creatures, projectiles, particles render in correct layers with interpolation
- Dynamic lights affect materials and creatures; light occlusion works
- Camera follows character smoothly with shake/zoom effects
- Headless test validates frame structure without GPU
- 60 FPS on target Mac (M1+) at 1920x1080 with full world