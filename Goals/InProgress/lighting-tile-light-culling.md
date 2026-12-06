---
id: lighting-tile-light-culling
title: Cull lights per tile in the CPU light map and Metal kernel
status: inprogress
priority: 22
complexity: 6
track: perf
depends: [surface-light-penetration-soft-shadows]
blocked-by: []
areas: [rendering, renderer]
group: ""
runner: claude
---

## Why

Every lit texel walks every light. A dense lava scene (2,897 lights, 509x318)
takes 23.3 ms in the GPU lighting kernel on the local Mac, over the 16.67 ms
frame budget; the cave scene takes 5.06 ms (PLAN.md "Lighting pass baseline").

## Scope

Build exact per-tile light lists in Swift from each light's clamped bounding
box, keep buffer order, and share them between `LightingPass.lightMap` and the
`lightingCompute` kernel. No lossy merging of lights and no change to the shadow
or falloff math.

## Acceptance

- The CPU light map is byte-identical with culling on and off for the fixture,
  cave and lava scenes.
- CPU and Metal differ by at most 2/255 per channel.
- GPU kernel p50 is at most 8.3 ms in the lava scene and no higher than without
  culling in the cave scene, both measured on the same machine in the same
  session and recorded in PLAN.md, together with the CPU light-map time (headless
  tests and captures pay for it).
- `scripts/checks.sh <worktree> --quick` passes apart from known pre-existing
  failures.

## Result
