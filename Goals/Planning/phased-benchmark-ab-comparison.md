---
id: phased-benchmark-ab-comparison
title: Compare two SimBenchmark binaries with a main-against-main control
status: planning
priority: 40
complexity: 3
track: infra
depends: [simulation-copy-shared-state]
blocked-by: []
areas: [perf, tests-infra]
runner: claude
---

## Why

A P50 tick limit of 5% cannot tell two builds apart on the development machine.
In the nine-round measurement of `simulation-copy-shared-state`, main against
itself is over 1.05 on 10 of 15 `SimBenchmark --phased` rows. Median
instructions retired differ by at most 0.111% between those two arms. Whether
that goal changes tick time is still open.

## Scope

A script that takes two `SimBenchmark` binaries (base and candidate) and runs
`SimBenchmark --phased` on three arms: base, candidate and a control that is the
base binary again. The arm order rotates each round, and no run is discarded.

- It reports per row (scene and worker count) the median `INSTRUCTIONS` and
  `P50_TICK_US` of each arm, and the candidate and control ratios against base.
- The verdict gates on instructions: a row fails when the candidate median is
  above 1.01 x the base median.
- P50 has its own limit. A row whose control exceeds that limit is reported as
  "undecidable", never as a pass or a fail.
- Missing or malformed run output is an error.

Non-goals: simulation changes and changes to what `SimBenchmark` counts.

## Acceptance

- One command compares two binaries in rotating order with the control and
  prints the per-row table and verdict.
- A test on recorded run output covers an instruction failure, an undecidable
  P50 row and malformed input.
- `## Result` holds one P50 comparison of the commits before and after
  `simulation-copy-shared-state`, taken when the control stays within 5%. Until
  such a run exists, the tick-time question stays open.

## Result

Written at delivery.
