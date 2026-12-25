---
id: streamed-pocket-tick-cost
title: Stop resting slime and ice from allocating every tick
status: inprogress
priority: 25
complexity: 6
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`streamed-band-pocket-density` raises streamed pocket density so each band's
pockets show at its gallery start. Its delivery fails the snapshot churn guard:
streamed `retention=app` allocates 366,017 bytes per tick against a budget of
86,684 (`main`: 79,597). The pass that hit it reports that resting slime and ice
cells build temporary arrays every tick; the allocation sites are not yet
confirmed.

## Scope

- Confirm where the per-tick allocations come from, using the terrain of branch
  `agent/streamed-band-pocket-density` as the reproduction. If slime and ice are
  not the cause, record the real one and fix that.
- Remove the per-tick allocation for cells that do not change, without changing
  simulation results.
- Out of scope: the pocket density itself, and the instruction-count rise
  (`streaming-window-instruction-attribution`).

## Acceptance

- A test on this goal's branch shows that resting slime and resting ice add no
  per-tick allocations.
- With this change applied to the pocket-density terrain, `SimBenchmark
  --snapshot-churn` streamed `retention=app` is at or below 86,684 bytes per
  tick, budget unchanged; record the before and after figures.
- `SimBenchmark --digest` is unchanged and no replay golden is re-recorded.

## Result

Written at delivery.
