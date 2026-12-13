---
id: render-frame-rate-harness
title: Measure end-to-end frame work at 1920x1080 on a heavy world
status: planning
priority: 34
complexity: 6
track: noita
depends: [rendering-pipeline-foundation]
blocked-by: []
areas: [rendering]
runner: claude
---

## Why

The rendering pipeline target of 60 FPS on M1 or later at 1920x1080 with a full world has never
been measured end to end. The debug panel's frame-work p95 and the `NOIRPX_BENCHMARK=1` lighting
benchmark cover parts only.

## Scope

- A repeatable run with the real renderer at 1920x1080 on a heavy world (dense materials, many
  lights, creatures and particles), reporting CPU frame work and GPU time percentiles, including
  the CPU particle cost.
- Decide where the number is recorded and whether it gates anything.

## Acceptance

- One documented command prints p50, p95 and worst frame time for the named scene.
- The measured result and machine are recorded; a miss of the 16.7 ms budget gets a follow-up goal.

## Result
