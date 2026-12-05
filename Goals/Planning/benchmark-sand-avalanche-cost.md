---
id: benchmark-sand-avalanche-cost
title: Reduce sand_avalanche scene setup and tick cost so its gates return to the default tier
status: planning
priority: 55
track: perf
depends: [snapshot-incremental-6-perf-tests]
blocked-by: []
areas: [tests-infra]
---

## Why

`SandAvalancheScene.prepare()` enqueues 32,768 commands one at a time and
takes several seconds. A full 1000-tick run takes about 53 s serial in Release.
The default test tier therefore gates only a reduced column (128 rows, 100
ticks), which shows no spurious dirty chunks. The over-reporting the full
scene shows (14–16%) is caught only in the slow tier, which the merge checks
do not run.

## Scope

- Profile `prepare()` (command enqueue cost) and the per-tick cost of the
  collapsing column.
- Add a bulk setup path for benchmark scenes if one is justified. It must not
  change simulation results.
- Out of scope: changing the scene's cell layout or seed.

## Acceptance

- Full-scene setup plus N ticks fits the default-tier budget (< 3 s) for an N
  that still exposes spurious dirty chunks, or the profile shows why it can't.
- `--digest` output for sand_avalanche stays byte-identical.

## Result

Written at delivery.
