---
id: gas-ignition-sweep-viewport-proximity
title: Gas ignition sweep viewport proximity targeting
status: todo
priority: 60
complexity: 4
track: noita
depends: [world-dynamic-events-scheduler, world-dynamic-events-viewport-targeting, gas-ignition-sweep-kind]
blocked-by: []
areas: [sim-rules, worldgen]
runner: claude
group: world-dynamic-events-gas
---

## Why

Viewport-proximity region selection for `gasIgnitionSweep` so events happen "when the player is there" (per 2026-11-25 feedback). Instead of purely random world positions, the event region is centered near the player's loaded chunks, making the world feel alive and reactive. Uses the viewport-proximity infrastructure from `world-dynamic-events-viewport-targeting` which works with the current fully-materialized world — no tall world required.

## Scope

### Files to modify
- `Sources/SimulationCore/Session/WorldEventAdvance.swift` — `handleGasIgnitionSweep` uses `TargetingMode.nearActiveChunks` from `world-dynamic-events-viewport-targeting`
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — plan entries for `gasIgnitionSweep` get `targeting: .nearActiveChunks(radiusChunks: 1)` assigned from biome config

### Implementation details
- Region selection at event fire time (not plan generation time) to use current viewport
- `CaveRun.advance` passes `activeChunks: ChunkRegion?` to `advanceWorldEvents`
- For `gasIgnitionSweep`:
  - If `activeChunks` is non-nil: pick random chunk within `activeChunks.expanded(by: 1)` (loaded radius ±1 chunk)
  - Region = 16×16 square centered on random cell within that chunk
  - Region must intersect at least one chunk in `activeChunks` (guaranteed by chunk selection)
  - If `activeChunks` is nil (headless/test): fall back to the plan entry's stored base center (bit-identical to pre-slice behavior)
- Scheduler's plan stores only `kind`, `intensity`, `triggerTick` — region computed at fire time
- Uses scheduler's salted RNG for deterministic chunk/cell selection

### Non-Goals
- Core handler logic (handled by `gas-ignition-sweep-kind`)
- Biome affinity weights (handled by `gas-ignition-sweep-biome-affinity`)

## Acceptance

- Event fires near player's viewport in seeded run (verified via fixture with known player position)
- Region center always within ±1 chunk of an active chunk
- Region intersects at least one active chunk
- Headless/test mode (no `activeChunks`) falls back to biome-band random position deterministically
- Digest stable across runs with same seed and player movement pattern
- No event fires when player is in sanctuary (no active chunks in gameplay world)

## Result