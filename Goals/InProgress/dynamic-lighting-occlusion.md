---
id: dynamic-lighting-occlusion
title: Dynamic point lights + occlusion
status: inprogress
priority: 13
track: noita
depends: [render-graph-infrastructure]
blocked-by: []
areas: [rendering, sim-engine]
group: rendering-pipeline-foundation
---

## Why

Current lighting (`FixturePixels.lightMap`) does CPU radial splats for emissive materials + player light, with no occlusion. For Noita-like atmosphere, dynamic point lights (fire, lava, spells, creature glow) must be blocked by solid materials, creating shadows and depth. This moves lighting to the GPU lighting pass with a material opacity mask for occlusion.

## Scope

- **Simulation publishes** in `RenderFrame.lights`:
  - `LightSource { position: SIMD2<Float>, color: SIMD3<Float>, radius: Float, intensity: Float, type: LightType, castsOcclusion: Bool }`
  - `LightType`: `fire`, `lava`, `spell`, `player`, `creature`, `ambient`
  - Emissive materials (fire, lava, burning pitch/oil, magicLiquid) → spawn `LightSource` per cell (batched by chunk)
  - Spells/impacts → transient lights via simulation events
  - Player light: always at character center, radius 110, white, intensity 0.6
- **LightingPass** (render graph):
  - Input: `RenderFrame.lights`, material opacity mask (from material tile atlas alpha channel)
  - Fragment shader: for each light, accumulate `color * intensity * falloff(dist) * occlusion(mask)`
  - Occlusion: ray-march from light position to fragment; sample material opacity at steps; early exit if accumulated opacity > threshold
  - Ambient uniform: `ambient = 0.15` (matches current)
  - Output: light accumulation texture (RGBA16F or RG11B10F)
- **CompositePass**: blends `base * ambient + light` (matches current shader)
- **Headless fallback**: CPU light accumulation matching GPU logic (simplified occlusion: solid blocks completely, liquids 30%, gases 0%)

Out of scope: Volumetric light, bloom, specular highlights, shadow maps.

## Acceptance

- `LightingPass` produces correct light falloff and occlusion:
  - Fire/lava cells emit light; solid walls block it
  - Player light illuminates area around character; walls cast shadows
  - Spell lights visible through liquids, blocked by solids
- Ambient = 0.15 baseline preserved (dark caves away from lights)
- Performance: frame time ≤ current `FixturePixels.lightMap` + `applyLightMap` on M1+ at 1920×1080
- Headless test `LightingTests` validates:
  - Point light falloff matches inverse-square (clamped)
  - Occlusion: solid cell at distance < radius blocks light beyond it
  - Liquid cells attenuate but don't fully block
  - Deterministic: same lights + material mask → same light texture
- `swift test --parallel -c release` passes
- No visual regression (CaptureComparison frames match for static cave)