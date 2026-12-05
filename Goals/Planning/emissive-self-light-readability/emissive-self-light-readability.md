---
id: emissive-self-light-readability
title: Keep glowing materials and the dark cave readable
status: planning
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

### Waiting for the project owner

This goal cannot be specified until Nora answers. Answers arrive in the loop's
feedback log as, for example, `G1 a, G2 b, G3 yes`, or `defaults` for the
recommended ones. Without an answer the refinement pass blocks again; it does
not apply the defaults on its own.

- **G1, glow.** The brightness that fire, lava, burning pitch and oil, and magic
  liquid always show, even in the dark: a) full colour (recommended; a lone fire
  cell shows (255,105,50)), b) 70% (217,89,43), c) 50% (166,68,33), d) as now.
- **G2, cave darkness** where no light reaches: a) as now, ambient 0.15,
  b) ambient 0.20, rock (22,24,28) (recommended), c) ambient 0.25, rock
  (28,30,35).
- **G3, creature colours.** `creatureColorsByPaletteKey` appears to be written
  with red and blue swapped (emberwing draws blue, its light is orange). Fix all
  creature colours (recommended), no, or emberwing only.

### Design once answered

- G1: a self-light floor in the light map shared by the CPU path and the Metal
  kernel: an emitting cell's texel is `max(clamp(light, 0, 1), floor)`. The
  classifier is `FixturePixels.emissiveLight`, so a cell has a floor exactly
  when it emits (cold pitch and oil have none). Empty air gets no floor, so
  `world-background-rendering` is unaffected. The composite formula and PLAN.md's
  rule that nothing exceeds its base colour stay. Touches
  `LightingPass.lightAttenuationMask` and `lightMap(packedLights:...)`,
  `LightingShaderSource`, and the texture upload in `AppleHost/MetalRenderer.swift`.
  Debris, projectile, and flash pixels are not grid cells and get no floor.
- G2: a change of the single ambient value from `ambient-single-source`, plus
  PLAN.md's lighting rule and the tests that pin 0.15.
- G3: a separate goal (areas `rendering`, `creature-rendering`). Newer creature
  species without a palette entry draw grey; decide there whether to cover them.

### Decided

- No bloom or additive glow pass: it would reverse PLAN.md's lighting rule.
- No larger emitter radii before `lighting-tile-light-culling`: light work grows
  steeply with radius and the dense lava scene is already over the frame budget.
- Emitter strength stays. A floor makes glowing materials look brighter but
  does not light their surroundings more; judge in play after the floor lands
  whether lava needs more (for example intensity 0.05 to 0.08).

## Acceptance

- To be specified at refinement after G1 and G2 are answered. Expected shape: a
  lone fire cell displays at `min(1, ambient + floor)` or higher; cold pitch is
  unchanged; a scene without emitters has a byte-identical light map; CPU and
  Metal light maps differ by at most 2/255; GPU lighting p50 for the cave and
  lava scenes of PLAN.md "Lighting pass baseline" is measured before and after
  in one session.

## Result
