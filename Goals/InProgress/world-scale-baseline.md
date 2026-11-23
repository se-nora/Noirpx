---
id: world-scale-baseline
title: Raise the resident cave world to 1,024 x 512 cells
status: inprogress
priority: 20
track: noita
depends: [sim-dirty-rects, sim-benchmark-harness]
blocked-by: []
areas: [sim-engine, worldgen, host]
---

## Why
Noita's base map is 35,840 x 24,576 cells (about 880 million), so one screen exposes roughly 1/119 of its width. Cave Run is 256 x 128 cells (32,768), smaller than a single 300-cell viewport, so the whole level is visible at once and exploration has no spatial meaning. Generation is clamped at 1,024 x 1,024 and nothing above 256 x 128 has ever been measured in the live app, so the real scale ceiling is unknown.

## Scope
Raise the fully resident gameplay world to 1,024 x 512 cells (16x the area) and scale the spawn pad, descent shaft, chamber and shaft placement, camera bounds, HUD layout, and active-chunk bookkeeping to match. Keep the world fully stamped and deterministic; chunk streaming stays with `world-streaming`. Measure Release p95 tick, peak resident memory, snapshot size, and generation time at 256 x 128, 512 x 256, and 1,024 x 512 and record the table in `docs/interfaces/cave-world-and-cave-run.md`. If 1,024 x 512 misses the 8 ms p95 tick budget, land the largest size that holds it and record the measured ceiling instead of hiding the miss.

## Acceptance
- A default new run generates 1,024 x 512 cells with a reachable spawn pad and descent shaft, and the camera/HUD work at that size. - Same seed and size produce an identical world and digest; existing CaveRun and CaveWorldGen tests pass or are updated with stated reasons. - A Release benchmark table records p95 tick, peak memory, snapshot bytes, and generation time for the three sizes on the development Mac. - Screenshots show the player exploring a world several screens across. - MARKETING_VERSION minor bump.
