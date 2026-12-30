---
id: brush-large-radius-tick-cost
title: Measure and bound the tick cost of the largest held brush
status: planning
priority: 40
complexity: 5
track: perf
depends: [brush-held-tick-cost]
blocked-by: []
areas: [sim-engine, perf]
runner: claude
---

## Why

The paint tool offers radius 128 (`BrushShape.maxRadius`), but
`SimBenchmark --held-brush` measures radii up to 16. At radius 16 the `prelude`
pass, which holds the brush write, takes about 3.4 million instructions per tick
against about 0.02 million with no brush, roughly 4,200 per cell of the disk.
Scaled by area, radius 128 would be about 215 million, over the tick-work bound
of 79,200,000 that PLAN.md's fixed 60 Hz tick leaves. That figure is an
extrapolation, not a measurement.

## Scope

Add sand and water arms at radius 128 to `SimBenchmark --held-brush` and record
them. If an arm is over the bound, reduce the cost of the pass responsible,
starting with the per-cell brush write (`fillBrushRows`, `writeBrushCell` in
`Simulation.swift`) if it is the `prelude`. Brush shape and painted result stay
the same. If the material passes alone exceed the bound, record that and file it
separately.

## Acceptance

- `--held-brush` prints both radius-128 arms, and they keep playing for all 600
  ticks.
- `## Result` gives P95 instructions before and after from three runs, with the
  load averages saved in the run files.
- Every radius-128 arm is within the bound, or the pass still over it is named
  with a follow-up goal.
- If the brush write changes, the digests of the four existing arms and the
  replay goldens are unchanged.
- A test compares the benchmark's painted-cell count with the cells a stroke
  actually changes.
