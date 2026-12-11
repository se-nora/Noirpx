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

## Result

No showcase: performance-only.

### What changed

`applyPaintStrokes` (Sources/SimulationCore/Session/Simulation.swift) groups consecutive strokes of the same tick that write alike (same material, radius, clip, characterBody) into one run. A run of 1 uses the old path. A longer run is merged by `PaintStroke.unionRows(of:)` (PaintStroke.swift) into sorted non-overlapping rows and filled once through the shared `fillBrushRows`. Cell results are identical; only dirtyRect contents and the published dirtyChunks (scheduling hints, not in the digest) can differ. Docs: docs/interfaces/core-grid-commands.md. Tests: Tests/SimulationCoreTests/PaintStrokeCoalescingTests.swift (9 tests; a mutation check made 5 fail). The probe in BrushTimingProbe.swift gained load lines and "one by one" rows.

### Release probe (criterion 5)

Milliseconds, median/max of the probe's 5 timed ticks per row, Release, `xcrun xctest -XCTest BrushTimingProbe/testBrushTickTimes` with NOIRPX_BRUSH_TIMING=1. Before is base commit 05e152af (.goal/base-probe.log); the old probe printed no load line, and the load at its end was about 10.8 by the manager's reading, not recorded by the probe. After run 1 is .goal/after-probe.log (load average 5.27 at start, 5.25 at end); after run 2 is .goal/after-probe2.log (10.79 at start, 9.96 at end).

| Queued 32-cell segments | Before | After run 1 | After run 2 |
|---|---|---|---|
| r32 x1 | 1.66 / 1.77 | 1.29 / 1.35 | 1.50 / 1.52 |
| r32 x4 | 5.68 / 5.80 | 2.62 / 2.71 | 2.91 / 2.99 |
| r32 x16 | 27.44 / 28.63 | 9.37 / 9.53 | 10.78 / 11.03 |
| r64 x1 | 4.59 / 4.86 | 3.68 / 3.75 | 4.46 / 4.49 |
| r64 x4 | 19.10 / 19.33 | 6.37 / 6.46 | 7.61 / 8.21 |
| r64 x16 | 97.05 / 105.92 | 21.29 / 21.37 | 25.48 / 26.00 |
| r128 x1 | 25.20 / 61.93 | 14.32 / 14.39 | 15.84 / 16.63 |
| r128 x4 | 83.91 / 88.06 | 19.99 / 20.10 | 21.64 / 22.32 |
| r128 x16 | 423.49 / 470.02 | 53.47 / 58.22 | 61.79 / 65.80 |

Reference rows (median/max), before / after run 1 / after run 2: r32 idle 1.91/2.42, 1.43/1.60, 1.80/1.92; r32 dab 0.97/1.07, 0.83/0.85, 1.01/1.01; r32 blast 6.74/7.58, 5.35/5.61, 6.42/7.20; r64 blast 29.85/32.38, 22.96/23.18, 27.10/28.68; r128 blast 132.19/159.75, 101.81/108.64, 119.26/126.74. The painted-blast rule is out of scope and unchanged.

Note: the probe's "one by one" rows (after logs only) alternate clip on every other stroke, so they do not coalesce and overstate the old cost; the "before" column is the base-commit log, not those rows.

### Remaining misses against the 16.7 ms tick

Criterion 4 is met: r32 x16 median is 9.37 ms and 10.78 ms. Still over budget after the change: r64 x16 (21.3 to 25.5 ms), r128 x4 (20.0 to 21.6 ms) and r128 x16 (53.5 to 61.8 ms). r128 x1 is 14.3 to 15.8 ms, under budget but borderline; that single-stroke path is unchanged and was already 25.2 ms at median before, with a 61.9 ms max. The remaining cost is the per-cell fill of the merged area, which coalescing cannot reduce. A faster brush fill is not part of this goal.

### FPS readings (criterion 6)

Panel FPS, read from the Release app headless captures (.goal/fps/fps-table.md, .goal/fps/*/host.log). final-run1 to 3 are a radius-24 Rock drag; heavy-run1 to 3 are r64. All six runs used the post-change build under 1-minute load 5.9 to 8.1 (uptime, before and after each run, in fps-table.md).

| Run | Before | During | +2 s | +5 s |
|---|---|---|---|---|
| final-run1 | 59.9 | 59.6 | 59.7 | 57.0 |
| final-run2 | 60.0 | 59.9 | 60.0 | 59.9 |
| final-run3 | 59.9 | 59.9 | 59.9 | 59.8 |
| heavy-run1 | 60.2 | 60.0 | 60.0 | 60.0 |
| heavy-run2 | 60.2 | 60.4 | 60.0 | 60.1 |
| heavy-run3 | 60.0 | 60.0 | 60.0 | 60.4 |

The 31 FPS drop did not reproduce as a brush cost on the post-change build. Qualifiers:

- (a) The base-commit comparison was not run (extraction of the git archive was denied), so this Result cannot say whether the drop existed before the change.
- (b) Headless input cannot deliver more than one pointer stroke per frame. Ticks with several strokes in these runs come only from worker lag (PERFS k): strokes per tick max 2 (r24) and 3 (r64). The probe rows with 4 and 16 queued segments are the evidence for coalescing cost.
- (c) One transient in final-run1, +2 s to +5 s: frame median 30.4 ms, about 34 frames per second, no strokes in progress, stage medians small (work 4.1, tick 6.9, raster 4.3, light 5.8 ms), unattributed, load about 8. The panel's 600-sample median smooths it to 57.0.
- (d) Isolated 100 to 180 ms frames at capture offsets appear in every run (screenshot cost).
- (e) Stroke ticks over 16.7 ms with strokes: 3, 0 and 5 in final-run1 to 3 (maxima 30.6, 11.4, 49.3 ms) and 0, 1 and 0 in heavy-run1 to 3 (the one at 34.9 ms), isolated and not attributed.
- (f) These numbers are not iPhone evidence.

Cause: not attributed to brush code. The likely candidate is the headless 60 Hz Timer skipping firings when a frame total nears 16.7 ms on a loaded machine, inferred from missing stage time and not measured. No Planning follow-up file was created because no cause outside brush code was established.

### Checks and review

- `NOIRPX_WARNING_GATE=1 scripts/checks.sh --quick`: XCTest 2601 passed, 40 skipped; Swift Testing 31 passed; warning gate PASS in every build (no new warnings).
- Focused run: 36 passed. Hosted AppleHostTests/PaintStrokeWorkerTests: 7 tests, 0 failures.
- Tests/ScenarioFingerprints unchanged; PaintStrokeTests and PaintStrokeWorkerTests unedited.
- Final headless launch (cave-run) showed the playing cave scene with HUD.
- Review: APPROVE twice. QA: ran.

### Unverified

- The base-commit FPS comparison.
- Real pointer drag rates above one stroke per frame.
- A physical device or iPhone.
- Baseline machine load for the "before" probe (not recorded by the old probe).
- The cause of the run-1 transient and of the 30 and 49 ms stroke ticks.
- The hosted app run used DerivedData/mac-hosted after DerivedData/mac-release held non-testable modules.
