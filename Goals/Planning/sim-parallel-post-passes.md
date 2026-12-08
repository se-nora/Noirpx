---
id: sim-parallel-post-passes
title: Measure the serial share of a phased tick and parallelize the dominant post pass
status: planning
priority: 40
complexity: 7
track: perf
depends: [host-phased-schedule]
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why
Only the material pass runs on the phased schedule. Explosions, projectiles, debris, rigid bodies and the sleep loop stay serial, so Amdahl's law caps the gain, and which pass dominates has not been measured.

## Scope
First slice is measurement only: time each pass of a phased-4 tick on the dense and cave scenes. Parallelize only a pass that takes at least 15% of the P50 phased-4 tick, with a deterministic schedule independent of worker count. Refine into a Todo goal once the numbers exist.

## Acceptance
- A per-pass time table for phased-4 on 5 scenes (local), recorded in the goal.
- Either a parallelized pass with per-tick digest equality across workers 1/2/4 and a measured P50 gain, or a recorded "no pass >= 15%" result that drops the goal.
