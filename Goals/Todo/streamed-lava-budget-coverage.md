---
id: streamed-lava-budget-coverage
title: Measure the lava bands' factor and sample their dense regions
status: todo
priority: 36
complexity: 5
epic: performance
depends: [streamed-band-pocket-density]
blocked-by: []
areas: [worldgen, streaming]
runner: claude
---

## Why

`StreamedWorldContentBudgetTests` samples six regions per band and reaches 188
generated acting cells in band 6, while `SimBenchmark --streaming` met 352
(352 x 9 = 3,168 against the 3,328 budget). A region above 369 generated acting
cells would exceed the budget on paper (370 x 9 = 3,330). The lava factor of 9
comes from an older generator.

## Scope

Measure reaction growth for lava pockets opened to air, and widen the test's
sample to include dense regions. Do not change the budget.

## Acceptance

- The test samples at least one band 6 region with 352 or more generated acting
  cells.
- The factor for bands 1 and 6 is backed by a printed measurement of an opened
  pocket.
- Every sampled region times its factor is at most 3,328, and any above 2,496 is
  named.

## Result

Written at delivery.
