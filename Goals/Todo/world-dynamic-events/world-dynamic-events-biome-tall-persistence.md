---
id: world-dynamic-events-biome-tall-persistence
title: Single event plan across biome bands in tall world
status: todo
priority: 26
complexity: 7
track: noita
depends: [world-continuous-descent, world-dynamic-events-biome-registry, world-dynamic-events-viewport-targeting]
blocked-by: []
areas: [sim-engine, sim-rules]
runner: claude
group: world-dynamic-events-biome
---

## Why

Noita is one contiguous map; going deeper never reloads the world. When `world-continuous-descent` delivers a single tall streamed world, the event plan must also be single and persistent: generated once at run init for the full tall world, events fire in any active biome band, and the plan survives biome/band transitions. Matches the "world feels alive" feedback — events continue happening as the player descends, without resetting.

## Scope

### Files to modify
- `Sources/SimulationCore/Session/CaveRun.swift` — remove per-`nextLevel()` plan regeneration; generate `worldEventPlan` once in `init` for full tall world height; store `runLevel` / current biome as metadata, not a re-init trigger
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — `generatePlan(runLength:, worldSize:, spawnPad:, goal:, biomeBands:)` accepts band configs array; produces one plan covering all bands; `advanceWorldEvents` uses current `activeChunks` (which spans bands) for proximity resolution
- `docs/interfaces/cave-world-and-cave-run.md` — document single-plan persistence, tall-world coordinate space, event firing in any active band

### Key behavior changes

1. **One `WorldEventPlan` per run**: Created at `CaveRun.init(seed:, width:, height:, level: 1, ...)` using the full world height (e.g., 4096 cells for 8 bands × 512). `nextLevel()` does **not** regenerate the plan.

2. **Biome-aware scheduling**: Plan entries carry the target biome level (1…8) derived from their `center.y` mapped to bands. `BiomeEventRegistry.config(forLevel:)` is consulted at generation time per entry — so a `caveIn` scheduled in band 4 uses Frozen Vault weights, even if the player hasn't reached it yet.

3. **Proximity across bands**: `activeChunks` from the host covers all loaded chunks across bands. `nearActiveChunks` resolution works identically — it picks near whatever chunks are currently active, whether in band 1 or band 7.

4. **Coordinate space**: Centers stored in tall-world coordinates (row 0 = bottom of world). `CaveRun.advance` passes `activeChunks` in the same space. No coordinate translation needed.

5. **Plan immutability preserved**: `worldEventPlan` is still fixed at init; `nextScheduledTick` remains accurate across the full run.

### Sanctuary gating
Sanctuaries are now in-world at band boundaries (per `world-continuous-descent`). `advanceWorldEvents` guard on `sanctuaryState != .notInSanctuary` applies naturally.

## Acceptance

All criteria run in default fast tier (Release, `swift test --parallel`, ≤60 s wall, no test >3 s):

1. **Single plan**: Run init at tall height (e.g., 4096 cells) → `worldEventPlan` generated once. Call `nextLevel()` 3 times → `worldEventPlan` reference unchanged (same object identity or `Equatable`-equal).
2. **Cross-band events**: Seed 42, 8-band world. Run to level 3 (band 3). `FiredEvent` list contains events whose centers map to band 1, band 2, and band 3.
3. **Biome weights applied**: In a run spanning bands 1 and 4, `caveIn` count in band 4 (Frozen Vault weights) differs from band 1 (Mossy Surface weights) proportionally to registry configs.
4. **Proximity works across bands**: `activeChunks` covering band 3 → events fire in band 3 region; later `activeChunks` covering band 6 → events fire in band 6.
5. **Deterministic replay**: Same seed, same `activeChunks` sequence → identical full run `FiredEvent` sequence and final `SimulationSnapshot.digest`.
6. **Default tier green**: `swift test --parallel -c release` ≤ 60 s warm, 0 tests > 3 s.

## Non-Goals

- World streaming / demand-driven chunk loading (`world-streaming`).
- In-world sanctuary rendering / layout (handled by `world-continuous-descent`).
- Save/persist event plan (CaveRun unsaved by design).
- Re-planning / dynamic plan mutation.

## Result