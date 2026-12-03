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

Written at delivery: merge summary and unverified dimensions.