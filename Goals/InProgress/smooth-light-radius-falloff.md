---
id: smooth-light-radius-falloff
title: Smoothing light falloff beyond radius
status: inprogress
priority: 10
track: noita
depends: []
blocked-by: []
areas: [rendering]
group: ""
---

## Why

The current inverse-square point-light falloff makes light weak immediately
outside its source. Use the configured radius as the full-intensity region,
then fade smoothly to zero over a radius-sized tail.

## Scope

- Keep each point light at its configured intensity from its source through
  `radius`.
- Smoothly fade from full intensity at `radius` to zero at `2 * radius`.
- Keep the Metal runtime shader and CPU fallback behavior in sync.
- Update focused lighting tests for plateau, fade, cutoff, and determinism.

## Acceptance

- Samples at distances at or below `radius` receive full configured intensity.
- Samples between `radius` and `2 * radius` fade smoothly and monotonically.
- Samples at or beyond `2 * radius` receive no contribution.
- CPU and Metal implementations use the same curve.
- Targeted GamePresentation tests pass.
