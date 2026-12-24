---
id: streamed-pocket-tick-cost
title: Find and reduce the tick cost of resting pockets
status: todo
priority: 28
complexity: 6
track: perf
depends: [streamed-band-pocket-density]
blocked-by: []
areas: [sim-engine, streaming]
runner: claude
---

## Why

With the denser pockets of terrain version 4, median tick instructions in
`SimBenchmark --streaming` rose from 2,566,381 to 6,908,881, although bands 0 and
2 to 5 show no reaction growth. Pockets that rest should cost little.

## Scope

Attribute the rise to material passes, chunk waking, publishing or generation,
then remove work spent on pockets that do not change. Compare terrain versions 3
and 4 in alternating runs of `--streaming` and `--streaming-priority`, which also
shows whether denser chunks lower the priority cache hit rate (38.6% to 99.6%
across runs, cause unknown). `streamed-tick-time-regression` covers an older
commit range and not this.

## Acceptance

- At least three alternating runs per terrain version, with load recorded.
- A table attributes at least 80% of the added median instructions.
- The median falls by at least 25% from 6,908,881, or the Result shows why the
  work is needed.
- Goldens are unchanged.
- The cause of the cache hit rate variation is stated with paired figures.

## Result

Written at delivery.
