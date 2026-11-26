---
id: rendering-pipeline-foundation
title: Rendering pipeline foundation
status: planning
priority: 42
track: noita
depends: []
blocked-by: []
areas: [rendering, platform]
group: ""
---

## Why

PLAN.md pillar 2 lists "rendering pipeline (partial Metal)" as incomplete. The current `GamePresentation` has basic Metal setup but lacks a structured render graph: material tiles, creature sprites, particle systems, lighting, post-process, and UI layers. A proper pipeline separates simulation state publishing from rendering consumption, supports interpolation for smooth visuals at any frame rate, and is testable headless.

## Scope

- `RenderFrame` published by simulation: material grid dirty rects, creature states, particle emitters, light sources, camera transform
- Render graph: layers (background, materials, creatures, projectiles, particles, lighting, UI)
- Material rendering: tile atlas, animated materials (water, lava, fire), biome tinting
- Creature rendering: sprite sheets, animation state machine, facing, hit flash
- Particle system: GPU-driven, simulation-spawned emitters (explosion, blood, magic, environmental)
- Lighting: dynamic point lights (fire, lava, spells), ambient, light occlusion by materials
- Camera: follow character with lerp, shake on explosions/impacts, zoom
- Interpolation: simulation runs at fixed 60 Hz; renderer interpolates between last two published frames
- Headless test mode: render graph executes without Metal device (validates frame structure)

Out of scope: specific shader effects, post-process stack (bloom, CRT), UI framework, asset pipeline.

## Acceptance

- Simulation publishes `RenderFrame` each tick; renderer consumes without mutating simulation
- Materials, creatures, projectiles, particles render in correct layers with interpolation
- Dynamic lights affect materials and creatures; light occlusion works
- Camera follows character smoothly with shake/zoom effects
- Headless test validates frame structure without GPU
- 60 FPS on target Mac (M1+) at 1920x1080 with full world