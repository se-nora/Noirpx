---
id: bench-light-glint-surface
title: The lighting benchmark times a lit water surface
status: planning
priority: 55
track: noita
depends: [light-water-glint]
blocked-by: []
areas: [rendering]
---

## Why

The `LightingBenchmarkTests` cave view holds no glinting cell, so the 10% GPU
budget of `light-water-glint` covered the glint mask read and branch but not the
per-light glint term. A later change to that term could slow pools unnoticed.

## Scope

- Add a benchmark view with a lit, open water surface and report its GPU and CPU
  p50 next to the cave scene.
- Report which GPU timing mode the samples fall in: the machine shows two
  (about 3.2 ms and 5.1 ms for the cave scene), which makes a single-pass
  percentage gate unreliable.
- Out of scope: changes to the lighting math.

## Acceptance

To be written by the refinement pass.

## Result

Written at delivery.
