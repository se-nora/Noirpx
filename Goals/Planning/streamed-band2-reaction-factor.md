---
id: streamed-band2-reaction-factor
title: Charge band 2 its measured reaction growth in the content budget
status: planning
priority: 55
complexity: 3
track: noita
depends: [persistent-lava-budget-and-balance]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why
`SimBenchmark --streaming` measured band 2 at ratio 1.027 (38 generated, 39
live, FACTOR=2), while `StreamedWorldContentBudgetTests` charges it 1.

## Scope
Find which cell makes the extra acting cell, then either charge the measured
factor (checking that the content budget still holds) or record why a single
cell is not growth the budget must carry.

## Acceptance
- The band 2 factor in the content test, the streaming doc and PLAN.md agrees
  with a named measurement, or the doc states why it differs.
- `StreamedWorldContentBudgetTests` passes in release.
