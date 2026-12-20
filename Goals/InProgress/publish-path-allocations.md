---
id: publish-path-allocations
title: Cut the remaining per-tick allocations on the snapshot publish path
status: inprogress
priority: 20
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine, simulation-worker]
runner: claude
---

## Why

After `snapshot-allocation-churn`, chunk arrays no longer churn. Each tick
still allocates about 137 KB (cave) and 142 KB (streamed) of other memory on
the `advance` + `snapshot` + `incrementalSnapshot` + drain path (app
retention). At 60 Hz that is about 8 MB/s of freed memory, the same kind of
churn behind the footprint growth. Tick time for that merge was also never
measured on an idle CPU.

## Scope

- Measure first: name every allocation source on the publish path above 1%
  of the bytes per tick (position dictionaries and sets in `snapshot`,
  projectile and debris arrays, incremental assembly).
- Remove or pool the largest sources. Keep snapshot contents, ordering,
  digest and save bytes byte-identical.
- Out of scope: the `advance` hot loop (`sim-allocation-free-tick`),
  RenderFrameBuilder, renderer memory.

## Acceptance

- Before changing code: median tick time including publish, current `main`
  vs `bbb49d84`, both scenes, at least 3 alternating runs on an idle CPU,
  load recorded. This closes the unverified tick-time criterion of
  `snapshot-allocation-churn`. A regression over 10% is reported and filed.
- `SimBenchmark --snapshot-churn` total bytes per tick (retention=app) drop
  by at least 50% in both scenes. Before and after numbers are in `## Result`,
  with every remaining source named.
- The guard gains a total-bytes budget of at most 110% of the new measured
  value. It runs in `checks.sh --full` and fails on the code before this goal.
- Golden, digest, determinism and fingerprint tests pass with no expectation
  changes.
- Tick time including publish is no more than 10% above the pre-change
  baseline (idle CPU, 3 alternations, load recorded), or is reported as
  unverified.
