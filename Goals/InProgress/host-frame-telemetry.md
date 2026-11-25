---
id: host-frame-telemetry
title: Live host frame and tick telemetry in the diagnostics sheet
status: inprogress
priority: 4
track: perf
depends: []
blocked-by: []
areas: [host]
group: frame-budget
---

## Why
The live HUD reports only FPS and a chunk count, so frame-budget regressions cannot be attributed between simulation, snapshot publish, rasterization, and SwiftUI. A Release 0.76.4 sample showed the whole process on one core (96% CPU) with 78% of main-thread time inside `GameModel.update(at:)` and the rest in SwiftUI/body work, but nothing in the game reports which phase is over budget. `Sources/SimBenchmark` measures the core offline only; it cannot see the host path.

## Scope
Host-side measurement in `AppleHost` only: time each simulation tick, each snapshot publish, each `FixturePixels.rasterize`/`lightMap` call, and the wall-clock gap between display frames; keep fixed-size ring buffers (no per-frame growth); expose p50/p95/max over the last 600 samples plus a slow-motion ratio (simulated seconds ÷ wall seconds, derived from `FixedTickScheduler`) in `DiagnosticsView`. Presentation-only: read published state, never mutate the world, never change the digest. Do not add timers or threads beyond the existing 60 Hz host loop.

## Acceptance
- `DiagnosticsView` shows FPS, tick p50/p95/max, frame p50/p95/max, and the sim-vs-wall-clock ratio, updating live on macOS Release.
- Sampling allocates nothing per frame beyond fixed-size ring buffers.
- `SimulationCore` is unchanged; replay/digest tests unaffected.
- Host tick and frame p50 values agree within 10% with `SimBenchmark` for the same scene and viewport.
- Verified with a macOS Release build and launch; screenshot of the diagnostics sheet included in `## Result`.
