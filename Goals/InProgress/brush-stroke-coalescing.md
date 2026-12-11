---
id: brush-stroke-coalescing
title: Merge queued brush segments into one fill per tick, and explain the drag FPS drop
status: inprogress
priority: 12
complexity: 5
track: perf
depends: []
blocked-by: []
areas: [sim-engine]
runner: claude
---

## Why

`explosion-paint-brush` queues each drag segment on its own and fills its rows
one by one. The Release probe (`NOIRPX_BRUSH_TIMING=1 swift test -c release
--filter BrushTimingProbe`) measured 16 queued 32-cell segments in one tick at
24.1 ms (r32), 100.6 ms (r64) and 314.8 ms (r128), and 4 segments at r64 at
18.2 ms, all over the 16.7 ms tick budget. Overlapping capsules write the same
cells many times. Separately, two headless captures right after large drags
read about 31 FPS against 58 to 60 before; the cause was not investigated. Both
are against the `PLAN.md` 60 Hz budget.

## Scope

- In `Simulation`'s brush stroke queue
  (`Sources/SimulationCore/Session/PaintStroke.swift`, `Simulation.swift`),
  consecutive queued segments with the same material and radius are merged into
  one set of rows per y (merged intervals) before filling, so each cell is
  written once per tick. Segments with a different material or radius keep
  their queue order.
- Extend `BrushTimingProbe` with the merged timings next to the existing rows.
- Measure the FPS drop: in the Release app (headless,
  `scripts/noirpx-headless`), read the FPS overlay before, during and 2 s and
  5 s after a radius-24 Rock drag, three runs each. Attribute the cost with
  numbers: simulation tick (probe or telemetry), snapshot or bundle copy, and
  renderer upload. If the cause is outside brush code, Result names it and adds
  one `Goals/Planning/` file for it.
- Non-goals: the painted-blast rule, the trail rule, renderer changes, the
  radius bound.

## Acceptance

- Core test: for random-but-seeded sets of 1, 4 and 16 segments at r1, r32 and
  r128, the merged fill gives cells identical to filling the segments one by one
  in order, for one material, for erase, and for a queue that alternates two
  materials.
- Existing `PaintStrokeTests`, `PaintStrokeWorkerTests` and the no-gap drag
  test pass unmodified. All `Tests/ScenarioFingerprints` files are unchanged.
- Release probe: 16 queued 32-cell segments at r32 have a median tick under
  16.7 ms. Result has the full table (before and after, r32/64/128, 1/4/16
  segments, median/max of 5, machine load), and states every remaining miss.
- Result has the FPS readings (before, during, +2 s, +5 s, three runs) and the
  attributed cause with numbers, or states plainly that the drop did not
  reproduce.
- `scripts/checks.sh --quick` passes with no new warnings.
- No showcase: performance-only change. Result says so.
