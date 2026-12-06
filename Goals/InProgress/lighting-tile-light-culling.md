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

Lights are culled per 16 x 16 texel tile. `LightTileLists` builds exact
per-tile light lists each frame, in buffer order, from each light's clamped
outer-radius box. The CPU light map and the Metal `lightingCompute` kernel walk
only their tile's list and keep the per-texel distance test, so no texel
changes. The CPU light map is byte-identical to the all-lights reference
(fixture, cave, lava, seeded), GPU tile lists are byte-equal to GPU all-lights
lists, and CPU vs Metal max_diff is 1/255. The kernel dispatches in 16 x h
threadgroups that nest in one tile. `scripts/checks.sh --quick` passes (xctest
1653 passed, 32 skipped; swift-testing 31 passed; iOS Simulator build and
replay gate OK).

Measured on the local Mac (1-minute load 5-9; PLAN.md "Lighting pass
baseline"):
- Lava GPU kernel p50: 13.8-15.1 ms. That is 0.675-0.690 of the all-lights
  kernel in the same run and 35.4% below the pre-change kernel (23.42 ms). It
  is under the 16.67 ms frame budget on this Mac; the 8.3 ms target is not
  met. Shadow rays are ~14.0 ms of the remaining time; follow-up
  `lighting-lava-ray-cost`.
- Cave GPU: tile lists <= all-lights + 0.1 ms in all three runs. Against the
  pre-change kernel (5.06 ms) it is not established: the interleaved check
  (<= 5.16 ms) is not met (6.00 / 10.95 / 5.97 ms), samples appear bimodal
  (~6 / ~11 ms) in every variant and the cause is unknown; follow-up
  `lighting-cave-gpu-timing-bimodality`.
- Tile-list build: cave 0.01 ms, lava 0.2-0.5 ms (19,338 entries, 79,916
  bytes). Builder-only stress case: 2,048 diagonal lights, 1,310,720 entries
  (5.2 MB), 16-19 ms.

Disclosed deviations: the seeded GPU parity test uses intensity 0.005-0.05
(0.05-0.5 saturated every texel); the benchmark adds a consecutive-dispatch
variant next to the interleaved ones.

Unverified: the in-app visual check (screen capture failed with
SCStreamErrorDomain -3811, so there is no before/after screenshot; an
attended pass should take the seed-42 pair); MetalRenderer wiring beyond
compilation, a Release launch, and the test harness; the CPU fallback paths;
GPU dispatch over very long lists (untested by design); whether the cave
kernel is slower than the pre-change kernel. All timings are Mac-only and say
nothing about iPhone performance.

QA: ACCEPT WITH LIMITS.

Showcase: exempt (performance pass; the rendered image does not change).

Follow-ups: `lighting-lava-ray-cost`, `lighting-cave-gpu-timing-bimodality`,
`renderer-frame-resource-ring` (Goals/Todo).
