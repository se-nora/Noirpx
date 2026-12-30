---
id: light-ray-tracing-spike
title: Spike forward-traced 2D light that bends and reflects, against the shipping lighting
status: planning
priority: 28
complexity: 8
track: noita
depends: []
blocked-by: []
areas: [capture-tools]
runner: claude
---

## Why

PLAN.md pillar 6 (readable, atmospheric presentation). The project owner answered
the open question in `light-translucent-filtering` on 2026-12-21: none of its
options A, B or C; explore 2D ray tracing on the GPU for refraction and
reflection, as a spike first. No goal did that yet.

The shipping kernel (`lightingCompute` in
`Sources/GamePresentation/LightingShaderSource.swift`) gathers light per texel
along straight lines from point lights, so light cannot bend in water or glass.
Rays have to be traced forward from the light instead.

## Scope

A prototype in Metal compute, run headless from a tool, that reads a scene
snapshot (materials and lights) and writes images and timings.

- Trace forward from the existing point lights (a fan of rays over all angles)
  and from directional and cone lights. The point lights do not wait for the
  others. Directional and cone lights exist only in the prototype's scenes.
- Refraction and reflection at material boundaries, from one per-material table:
  air 1.0, water 1.33, glass 1.5; state the value for every other translucent
  material.
- A CPU reference of the same tracing, to compare the GPU result with.
- At least two ray budgets or noise-reduction variants, against the shipping
  lighting.
- `light-material-tint` and `light-water-glint` stay as shipped.

Out of scope: any change to the shipping renderer, kernel or CPU light map;
simulation changes; a player flashlight, which is not a prerequisite; new
materials; the implementation goals, which follow the owner's answer.

`light-translucent-filtering` depends on this goal. Its A/B/C question is
answered and its rule that refraction needs a directional light is superseded:
its refinement starts from the answer to this spike.

## Acceptance

- One documented command renders every comparison scene headless: a cave, the
  lava scene, point lights beside a water surface, and a glass lens or prism with
  a point light and with a directional light.
- In a fixed test scene the measured angle of a ray entering and leaving water
  and glass matches Snell's law within a stated tolerance, for a point light and
  for a directional light.
- A sealed dark pocket stays dark, and a one-cell wall blocks the light.
- The same snapshot, camera and lights give byte-identical images in two runs on
  the same Mac. The largest and mean difference between GPU and CPU reference is
  reported against a stated tolerance.
- Noise and caustic quality are shown per variant, with the measured
  frame-to-frame flicker of a static scene and of a slowly moving light.
- GPU time p50 and p95 per variant stands next to the shipping kernel measured in
  the same session at the same light map size, for the cave and the lava scene.
- The app's picture, the scenario fingerprints and the simulation digests are
  unchanged.
- `docs/comparisons/light-ray-tracing-spike/index.html` with `overview*.png`
  follows the spike page rules in `AGENTS.md`, gives a recommendation and says
  that the iPhone cost is unmeasured.
- `## Result` ends with the owner question and its numbered choices, one of them
  keeping the current lighting.
