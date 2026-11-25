---
id: host-sim-thread
title: Run the simulation on its own thread with double-buffered snapshot handoff
status: inprogress
priority: 6
track: perf
depends: [host-sim-thread-infra, host-sim-thread-input, host-sim-thread-verify]
blocked-by: []
areas: [host]
group: host-sim-thread
---

## Why
Every frame in the shipped app runs on the main thread: the 60 Hz SwiftUI `Timer` calls `GameModel.update(at:)`, which advances `CaveRun`, copies the snapshot into `@Published` state, recalculates discovery, and then the MTKView delegate rasterizes that snapshot. A Release 0.76.4 measurement at the shipped 300-cell viewport puts the serial per-frame work at p50 27.0 ms / p95 32.9 ms, of which simulation is 98.6% (26.6 ms p50), so the app can reach at most ~37 FPS and saturates exactly one core (96% CPU measured, eight cores available). The GPU only draws a fullscreen triangle.

Moving the authoritative simulation onto its own thread serializes simulation only against itself, lets rendering and SwiftUI use a second core, and is the prerequisite for `sim-parallel-chunks` to add workers.

## Scope
Split into three sub-goals delivered in order:

1. **`host-sim-thread-infra`** — Worker thread + double-buffered snapshot handoff. One dedicated thread owns `CaveRun`, ticks at fixed 60 Hz from monotonic clock, independent of display refresh. Immutable `SimulationSnapshot` (already `Sendable`) plus character/creature presentation state handed to main thread via double buffer. Main thread reads published state only; never sees a half-updated world. No input queue yet.
2. **`host-sim-thread-input`** — Command queue + world swap. All input (movement, jump, paint, cast, flask, restart/new-run/level-advance) enqueued to the worker as tick-indexed commands in arrival order. Restart/new-run/level-advance swap `CaveRun` on the worker and publish a fresh baseline. Main thread never holds mutable `CaveRun`.
3. **`host-sim-thread-verify`** — Telemetry numbers, TSan audit, documentation. Idle-scene main-thread frame p95 < 8 ms; sim-vs-wall-clock ratio = 1.0. TSan run over host path or documented alternative. Snapshot ownership documented in `PLAN.md` and goal `## Result`.

No `SimulationCore` changes (`SimulationSnapshot` is already `Sendable`). Simulation semantics untouched: same fixed tick, same RNG consumption, same digests, no wall-clock input to the core.

## Acceptance
- Replay and digest tests unchanged and pass; a seeded run produces the same final digest as the current main-thread path.
- Thread dump / `sample` shows simulation work on a thread other than the main thread while the app is running.
- With `host-frame-telemetry`, idle-scene main-thread frame work p95 below 8 ms at the shipped viewport; sim-vs-wall-clock ratio stays at 1.0 at measured tick cost.
- Thread Sanitizer run over host path reports no data races, or documented alternative with audit of shared state.
- Snapshot ownership documented in goal `## Result` and `PLAN.md`; renders never mutate the world.
- No `MARKETING_VERSION` change in the branch; macOS Release build and launch verified with before/after telemetry numbers.

## Result

Umbrella goal delivered via its three merged sub-goals:

1. `host-sim-thread-infra` — v0.84.0. Worker thread (`com.noirpx.simulation`) owns `CaveRun` at fixed 60 Hz; double buffer (`DoubleBuffer<SnapshotBundle>` via `OSAllocatedUnfairLock`) publishes immutable snapshots; main thread reads front buffer only. `swift test --parallel -c release`: 902/902 passed. App runs Cave Run visually identical to main-thread path. `sample` confirms simulation on the worker thread. Main-thread frame-work p95 ~4.4–6.1 ms (< 8 ms). Sim-vs-wall-clock ratio ~1.0. No `MARKETING_VERSION` change.

2. `host-sim-thread-input` — v0.86.0. Tick-indexed command queue on main thread consumed by the worker each tick before `CaveRun.advance`. Restart/new-run/level-advance swap `CaveRun` on the worker and publish a fresh baseline. Replay/digest tests pass unchanged; same seed + same `(tick, input)` sequence reproduces identical snapshots; main thread never holds mutable `CaveRun`.

3. `host-sim-thread-verify` — v0.87.2. Telemetry wired from worker tick/publish times into `host-frame-telemetry` ring buffers shown in `DiagnosticsView`. `swift test --parallel -c release`: all 909 tests pass. Release build succeeds; app launches and runs Cave Run. Telemetry sheet shows idle-scene main-thread frame p95 < 8 ms; sim/wall ratio 1.0. TSan reports 0 warnings on the host path (functional-test TSan; documented alternative since full-app TSan via xcodebuild not run). PLAN.md updated with snapshot ownership + renderer-never-mutates in "Rendering and scheduling". No `MARKETING_VERSION` change. No `SimulationCore` file changes.

Unverified dimensions (carried forward, per host-sim-thread-verify acceptance criterion 4):
- Diagnostics screenshot captured manually from the running Release app (≥600 frames idle Cave Run); telemetry wiring verified by `HostTelemetryTests` pass; UI screenshot requires manual interaction.
- TSan over the full SwiftUI/Metal app via xcodebuild not run; static audit + functional-test TSan used as documented alternative.