---
id: chunk-priority-tracker
title: Chunk priority types and viewport-driven priority tracker
status: inprogress
priority: 35
track: perf
depends: [host-sim-thread-infra, dirty-chunk-tracking]
blocked-by: []
areas: [streaming]
runner: claude
---

## Why

PO direction: *"Prioritize close chunks."* `SimulationWorker` currently simulates every chunk in `FixtureViewport.activeChunks` at full rate every tick. A priority tracker assigns each chunk a band (critical/high/low/frozen) based on camera distance so distant chunks can be simulated less often or not at all.

## Scope

- `ChunkPriority` enum: `.critical`, `.high`, `.low`, `.frozen` (Equatable, Sendable).
- `ViewportTracker` struct: takes a `FixtureViewport` and a `ChunkRegion`, returns `[ChunkPosition: ChunkPriority]`.
- Distance bands: viewport + 1 chunk margin = `.critical`; chunks 2–4 away = `.high`; chunks 5+ away = `.low` (becomes `.frozen` when not approaching).
- Pure logic, no SimulationCore changes; testable in isolation.
- Unit tests for band assignment at various distances and edge cases (negative coordinates, chunk boundaries).

Out of scope: changing `Simulation.advance` (see `priority-banded-simulation`), loading/unloading chunks (see `on-demand-chunk-loading`).

## Acceptance

- [ ] `ChunkPriority` and `ViewportTracker` compile in SimulationCore (or GamePresentation, whichever owns the viewport).
- [ ] Viewport + 1 chunk margin → `.critical`; distance 2–4 → `.high`; distance 5+ → `.low`.
- [ ] Unit tests verify deterministic priority assignment across seeds and camera positions.
- [ ] `goalq.py validate` passes.
- [ ] MARKETING_VERSION patch bump (docs/test-only change).

## Result

Added `ChunkPriority` (SimulationCore) and `ViewportTracker` (GamePresentation),
with 19 tests and a contract section in `docs/interfaces/host-and-input.md`. No
host code calls them yet; `priority-band-host-wiring` does that. Distance is the
Chebyshev chunk gap from the visible region. Far chunks (5+) are low while the
camera approaches or its heading is unknown, otherwise frozen. The one new
SimulationCore file is intended for `Simulation.advance`
(`priority-banded-simulation`); the version is set by merge-goal.sh, not a
patch bump in the branch. The camera "seeds" drive generated walks in the
tests, because the logic has no RNG.

Evidence: code review APPROVE; focused `ViewportTrackerTests` 19/19 (release);
`simcore-layout.sh` PASS; `goalq validate` ok; macOS Debug build with no
warnings, and the app launched (PID 20953), ran 8 s and exited on SIGTERM;
QA ACCEPT WITH LIMITS; PO ACCEPT on the condition that the full merge gate
passes. Before the gate, full and quick suite runs at load 14-46 failed only in
`SimulationCoreTests`. The named failure was
`HeadlessWatchdogTests.testTenThousandTicksFireOverOilCompletes` (51260 ms
against 45000 ms); it passed when run alone (41618 ms). The branch changes no
simulation code. The cause is tracked in `fire-oil-watchdog-baseline`.
The parent `demand-driven-chunk-streaming` does not yet list
`priority-band-host-wiring` in `depends`.

Unverified:

- Host behavior, gameplay feel, and simulation savings (not wired).
- The 30-update and 64-cell constants are untuned assumptions.
- Per-update dictionary cost is unmeasured.
- iOS build, physical devices, and the slow test tier were not run.