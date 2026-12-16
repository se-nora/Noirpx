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

Glowing cells (fire, lava, burning pitch and oil, magic liquid) now have a
self-light floor of 0.5 in the light map, on both the CPU path and the Metal
kernel. With ambient 0.15 they show at least their palette colour x 0.65, with
or without any light in the list. Cold pitch and oil, empty air, rock and scenes
without emitters are unchanged. A second floor left from the light-merging spike
is removed. New showcase scenario: `emissive-self-light` ("Glowing cells in the
dark", 30 ticks).

The "(166,68,33) or brighter" figure holds for fire's brightest shade, which the
headless capture shows exactly. Fire shimmers through four shades, so a darker
one shows lower (shade (230,90,42) is about (150,59,27) by calculation). What
holds for every shade is palette colour x 0.65.

Re-recorded golden light-map digests, because emitter texels are raised to the
floor: cave `ce910c53` to `8977212b` (one magic-liquid texel), lava `a190ad2a`
to `056c8dc4` (2,880 lava texels). The fixture and seeded digests are unchanged.

Test changes: `testTintedSceneKernelMatchesCPU` measures a region moved off the
lava block (redder-through-lava count 351 on the old region before, 208 on the
new region after, `water_blue` 415 unchanged, threshold 20 unchanged). Two
tests of the removed spike floor are deleted and one is renamed
`testRimDarkKeepsOnlyBorderEmitterLights`.

Lighting GPU p50 on a loaded Mac, base to floor: cave 5.34 to 5.27 ms, lava
15.51 to 16.15 ms (+4 %, limit 10 %). Details in PLAN.md "Lighting pass baseline
(self-light floor)".

Not verified:

- How existing lava scenes look next to before. The floor raises green and blue
  as well as red in lava, so large pools may look paler. There is no before
  picture: the headless run on the base checkout was denied by the runner's
  permissions.
- Physical iPhone, both appearance and performance.
- Readability in motion and at phone size.
- Whether lava needs a stronger emitter: left to judgement in play, as decided.
