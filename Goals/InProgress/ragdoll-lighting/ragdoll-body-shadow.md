---
id: ragdoll-body-shadow
title: The witch casts a shadow
status: inprogress
priority: 9
complexity: 6
track: noita
depends: [ragdoll-render-layer, ragdoll-wand-light]
blocked-by: []
areas: [rendering, renderer]
runner: claude
group: ragdoll-lighting
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation): lava, fire, spells and glowing creatures throw the witch's
shadow, which ties the body to the scene.

## Scope

- Occluder cells come from the same blended joints and interpolation alpha as the drawn sprite, aligned to the
  light mask with `LightingPass.projectionCamera` (the mask's y is flipped). Only air cells are added; terrain
  cells keep their own attenuation. The pass chooses the body's attenuation depth.
- Which lights the body blocks: every light except `.player` lights and lights whose own cell is a body cell (a
  spell flash at the witch's centre, a creature on top of them). Terrain still shadows all of them.
- One mask cannot do this alone: the CPU ray walk and the Metal kernel need a per-light rule, kept identical.
  The kernel reads no second texture per ray step (one way: a signed depth in the existing mask and a per-light
  flag in `GPULight` padding, stride unchanged).
- The glint mask and the self-light floor are not affected. The Metal path, the CPU light map and the capture
  tool (`Sources/CaptureComparison`) all get the occluder.
- The showcase renders at the game's ambient (the per-scenario setting from `ragdoll-wand-light`).
- The far side of the sprite darkens under an outside light; keep the witch readable.
- Non-goals: shadows of creatures, debris or a detached hat or wand; changing the player light.

## Acceptance

- At the game's ambient with the player light on, and an emberwing-strength light (intensity 0.35, radius 14)
  8 cells to one side, at least 8 cells behind the witch have a red light factor (`clamp(ambient + light, 0, 1)`)
  at least 0.15 lower than without the body occluder. Cells whose rays all miss the body are identical.
- With only `.player` lights (player light and wand light) the light map is byte-identical with and without the
  body. With no witch it is byte-identical to today, and existing goldens do not move.
- A light whose cell is inside the body does not darken the scene around it.
- A lying body casts from its joints, not from the upright collision box.
- The glint mask is byte-identical with and without the body.
- CPU and Metal agree within 2/255 with the body present, at viewport edges and negative coordinates included
  (a steam cell, which has absorption but no depth, too).
- Cost: no added lights, unchanged tile lists, mask writes limited to body cells. On the cave scene, old and new
  kernels measured interleaved in the same rounds with an old-against-old control: the median paired GPU
  difference is at most 0.1 ms plus the control's absolute median difference; all samples and the machine load
  are recorded.
- Showcase scenario: the witch walks past a lava pool or glowing creature and the shadow sweeps the wall behind;
  a test confirms it within the time box, and the rendered MP4 path is part of the QA evidence. The QA report
  describes the shadow from the opened frames; if the numbers pass but it cannot be seen, it says so and
  `## Result` names dimming the player light as a later option (not done here).
