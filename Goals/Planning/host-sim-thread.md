---
id: host-sim-thread
title: Run the simulation on its own thread with double-buffered snapshot handoff
status: planning
priority: 6
track: perf
depends: [host-frame-telemetry, host-discovery-scan-fix]
blocked-by: []
areas: [host]
group: frame-budget
---

## Why
Every frame in the shipped app runs on the main thread: the 60 Hz SwiftUI `Timer` calls `GameModel.update(at:)`, which advances `CaveRun`, copies the snapshot into `@Published` state, recalculates discovery, and then the MTKView delegate rasterizes that snapshot. A Release 0.76.4 measurement at the shipped 300-cell viewport puts the serial per-frame work at p50 27.0 ms / p95 32.9 ms, of which simulation is 98.6% (26.6 ms p50), so the app can reach at most ~37 FPS and saturates exactly one core (96% CPU measured, eight cores available). The GPU only draws a fullscreen triangle.

Moving the authoritative simulation onto its own thread serializes simulation only against itself, lets rendering and SwiftUI use a second core, and is the prerequisite for `sim-parallel-chunks` to add workers.

## Scope
Host-side ownership change in `AppleHost` (plus any small, deterministic helper in `SimulationCore` if a value type must become `Sendable`):

- One dedicated simulation worker owns `CaveRun` and ticks it at a fixed 60 Hz cadence from a monotonic clock, independent of display refresh.
- Immutable `SimulationSnapshot` (already `Sendable`) plus character/creature presentation state are handed to the main thread through a double buffer or an atomic latest-value slot; the main thread never reads a half-updated world.
- Input (movement, jump, paint, casts, flask actions, restart/new run) is queued to the worker as commands in arrival order; restart/new run/level advance swap the world on the worker and publish a fresh baseline.
- Rendering reads only published state, keeps its existing `MetalRenderer` contract (or a documented replacement), and never mutates the world.
- Simulation semantics stay untouched: same fixed tick, same RNG consumption, same digests, no wall-clock input to the core.

## Acceptance
- Replay and digest tests are unchanged and pass; a seeded run produces the same final digest as the current main-thread path.
- A thread dump or `sample` shows simulation work on a thread other than the main thread while the app is running.
- With `host-frame-telemetry`, idle-scene main-thread frame work p95 is below 8 ms at the shipped viewport, and the sim-vs-wall-clock ratio stays at 1.0 (no slow motion) at the measured tick cost.
- A Thread Sanitizer run over the host path reports no data races, or the report documents precisely why TSan cannot run and what alternative evidence was used.
- Snapshot ownership is documented in the goal `## Result` and in `PLAN.md`; renders never mutate the world.
- No `MARKETING_VERSION` change in the branch; macOS Release build and launch verified with before/after telemetry numbers.
