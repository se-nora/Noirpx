---
id: emissive-self-light-readability
title: Keep glowing materials and the dark cave readable
status: inprogress
priority: 30
complexity: 4
track: noita
depends: [surface-light-penetration-soft-shadows, ambient-single-source]
blocked-by: []
areas: [rendering]
group: emissive-self-light-readability
runner: claude
---

## Why

With the multiplicative composite the cave reads very dark, and lava and fire
light little around them and look dim themselves (PLAN.md pillar 6, readable
atmospheric presentation).

The composite shows `base * min(1, 0.15 + light)`, and an emitter's own light
is small (fire 0.08, lava 0.05). Estimated from the code, not measured:

| Case | Red factor | Shown RGB |
| --- | --- | --- |
| lone fire cell | 0.23 | (59,20,8) |
| single lava cell | 0.20 | (51,11,8) |
| 1-cell lava stream | 0.61 | (156,21,9) |
| large lava pool | 0.9-1.0 | about its own colour |
| rock 4-8 cells from one flame | 0.21 | (24,22,22) |
| rock far from any light | 0.15 | (17,18,21) |

## Scope

### Owner decisions

- Glow: fire, lava, burning pitch and oil, and magic liquid have a self-light
  floor of 0.5 (a lone fire cell shows (166,68,33) even in the dark).
- Cave darkness: ambient stays 0.15.

Creature colours are not part of this goal: `creature-color-fix` owns the
palette, including species that draw grey.

### Design

- A self-light floor in the light map shared by the CPU path and the Metal
  kernel: an emitting cell's texel is `max(clamp(light, 0, 1), floor)`. The
  classifier is `FixturePixels.emissiveLight`, so a cell has a floor exactly
  when it emits (cold pitch and oil have none). Empty air gets no floor, so
  `world-background-rendering` is unaffected. The composite formula and PLAN.md's
  rule that nothing exceeds its base colour stay. Touches
  `LightingPass.lightAttenuationMask` and `lightMap(packedLights:...)`,
  `LightingShaderSource`, and the texture upload in `AppleHost/MetalRenderer.swift`.
  Debris, projectile, and flash pixels are not grid cells and get no floor.

### Decided

- No bloom or additive glow pass: it would reverse PLAN.md's lighting rule.
- No larger emitter radii before `lighting-tile-light-culling`: light work grows
  steeply with radius and the dense lava scene is already over the frame budget.
- Emitter strength stays. A floor makes glowing materials look brighter but
  does not light their surroundings more; judge in play after the floor lands
  whether lava needs more (for example intensity 0.05 to 0.08).

## Acceptance

- A lone fire cell in an otherwise dark scene displays at (166,68,33) or
  brighter; every emitting material has the floor; cold pitch and oil and empty
  air are unchanged.
- A scene without emitters has a byte-identical light map; ambient stays 0.15.
- CPU and Metal light maps differ by at most 2/255.
- GPU lighting p50 for the cave and lava scenes of PLAN.md "Lighting pass
  baseline" is measured before and after in one session.
- A showcase scenario shows lone fire and lava cells in a dark cave.

## Result
