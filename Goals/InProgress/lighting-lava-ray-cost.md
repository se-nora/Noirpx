---
id: lighting-lava-ray-cost
title: Cut shadow-ray cost in dense emissive scenes without changing the image
status: inprogress
priority: 24
complexity: 6
track: perf
depends: [lighting-tile-light-culling]
blocked-by: []
areas: [rendering]
group: ""
---

## Why

After per-tile light culling the lava scene's GPU lighting takes 13.8-15.1 ms
on the local Mac against the 8.3 ms target, and shadow rays are ~14.0 ms of it
(PLAN.md "Lighting pass baseline", no-ray split). Exact ray savings must be
measured before lossy light merging (`emissive-light-merging`, which should
then depend on this goal) is considered.

## Scope

Lower the per-ray cost in `LightingPass` and `lightingCompute` using only
changes that keep the result exact. Candidates: an early exit once
transmission reaches exactly zero, threadgroup-shared staging of the
attenuation-mask tile, cheaper grid traversal. No change to sample count, disc
offsets, falloff, the penetration model, or the light set. Measure against the
shipping tile-list kernel on the same machine in the same session.

## Acceptance

- The CPU light map is byte-identical to the shipping tile-list output for the
  fixture, cave, lava, and seeded scenes; CPU vs Metal stays <= 2/255.
- The lava GPU kernel p50 is at least 15% below the shipping tile-list kernel
  in the same benchmark run; the 8.3 ms target is recorded as met or not met,
  with load.
- The cave GPU p50 is no higher than the shipping kernel + 0.1 ms in the same
  interleaved run.
- PLAN.md "Lighting pass baseline" shows the final measurements. If no exact
  lever reaches 15%, the measured levers are recorded and
  `emissive-light-merging` is the stated next step.

## Result
