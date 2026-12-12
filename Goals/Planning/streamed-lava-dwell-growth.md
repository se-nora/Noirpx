---
id: streamed-lava-dwell-growth
title: Measure lava acting-cell growth with a stationary camera
status: planning
priority: 45
complexity: 4
track: noita
depends: [persistent-lava-budget-and-balance]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why
The lava factor of 9 comes from the `SimBenchmark --streaming` path, where the
camera keeps moving. Lava stays molten for a whole run, so a player who stays
in the deepest band may see more acting cells than the path does.

## Scope
Measure peak acting cells around a stationary focus on a lava pocket in band 3
over a long dwell. If it exceeds 3/4 of the streamed budget, propose the fix
(density, rules or budget) before changing anything.

## Acceptance
- A benchmark line reports the dwell peak, the dwell length in ticks and the
  generated count of the same region.
- The streaming doc states the result beside the path measurement.
