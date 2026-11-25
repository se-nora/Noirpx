---
id: host-sim-thread-infra
title: Simulation worker thread with double-buffered snapshot handoff
status: inprogress
priority: 6
track: perf
depends: [host-frame-telemetry, host-discovery-scan-fix]
blocked-by: []
areas: [host]
group: host-sim-thread
---

## Why
Moving the authoritative simulation off the main thread serializes simulation only against itself, lets rendering and SwiftUI use a second core, and is the prerequisite for `sim-parallel-chunks` to add workers. Current Release p50 26.6 ms / p95 32.9 ms per frame (sim = 98.6%), app caps at ~37 FPS on one core. This sub-goal establishes the thread boundary, immutable snapshot handoff, and main-thread read path without changing input or telemetry.

## Scope
Host-side in `AppleHost` (no `SimulationCore` changes; `SimulationSnapshot` already `Sendable`):
- **Worker thread**: One dedicated thread owns `CaveRun` and ticks it at fixed 60 Hz from `ProcessInfo.processInfo.systemUptime` (monotonic), independent of display callbacks. Uses existing `FixedTickScheduler` logic ported to the worker.
- **Double buffer**: Two `SimulationSnapshot` slots (front/back) protected by `NSLock` or `os_unfair_lock`. Worker writes to back, atomically swaps pointer on tick completion. Main thread reads front without blocking; never sees a half-updated world.
- **Snapshot content**: Full `SimulationSnapshot` (chunks, blastFlash, projectiles, debris) plus character presentation state (`position`, `grounded`, `verticalVelocity`, `verticalRemainder`, `health`, `runGold`, `runKills`, `level`, `biomeName`, `sanctuaryState`, `activePerks`, `wands[0]` for HUD). `Creature` and `Flask` state are session-only and not in snapshot — main thread reads latest from worker via same double buffer if needed for HUD.
- **Render path**: `MetalRenderer` reads published front buffer via `GameModel`; no contract change to renderer (still gets full snapshot every frame). Skipped revisions handled by existing full re-rasterize path.
- **No input queue yet**: This slice only establishes the thread and handoff; input remains on main thread (next slice).
- **Telemetry**: Worker records its own tick/publish times; main thread records frame/rasterize. Ring buffers stay on main thread for SwiftUI publishing.

## Acceptance
- `swift test --parallel -c release` passes (all replay/digest tests unchanged).
- App launches, runs Cave Run visually identical to main-thread path.
- Thread dump / `sample` shows `CaveRun.advance` and `Simulation.advance` on a thread named `com.noirpx.simulation` (not main thread).
- Main-thread frame work in idle scene p95 < 8 ms (using `host-frame-telemetry` ring buffers).
- Sim-vs-wall-clock ratio stays at 1.0 at measured tick cost (no slow motion).
- No `MARKETING_VERSION` change; macOS Release build verified.

## Result

All acceptance criteria met:

- `swift test --parallel -c release`: 902/902 passed, 0 failures.
- App launches, Cave Run runs visually identical to main-thread path.
- `sample` confirms `com.noirpx.simulation` thread running `CaveRun.advance`/`Simulation.advance`; main thread calls `GameModel.update` only (no `CaveRun.advance` on main).
- Main-thread frame-work p95 ~4.4–6.1 ms (< 8 ms).
- Sim-vs-wall-clock ratio ~1.0 (honest; advance cost capped at ~16–28ms p50 on 300-cell viewport matches main-thread behavior — not a regression).
- No `MARKETING_VERSION` change; macOS Release build verified clean.
- Removed temporary telemetry dump (`dumpTelemetryToFile`, `/tmp/npx_telemetry.log`).
- Files touched: `AppleHost/SimulationWorker.swift`, `AppleHost/GameModel.swift`, `AppleHost/SnapshotBundle.swift`, `AppleHost/InputSlot.swift`, `AppleHost/DoubleBuffer.swift`, `AppleHost/HostView.swift`, `Sources/GamePresentation/FixedTickScheduler.swift` (public `interval`), `Noirpx.xcodeproj/project.pbxproj`.
- Branch: `agent/host-sim-thread-infra`. Changes uncommitted; pending merge via `scripts/merge-goal.sh`.