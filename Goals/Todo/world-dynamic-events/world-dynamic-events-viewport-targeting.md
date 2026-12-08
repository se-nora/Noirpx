---
id: world-dynamic-events-viewport-targeting
title: Viewport-proximity region resolution at fire time
status: todo
priority: 53
complexity: 5
track: noita
depends: [world-dynamic-events-scheduler, world-dynamic-events-biome-registry]
blocked-by: []
areas: [sim-rules, sim-engine]
runner: claude
group: world-dynamic-events-biome
---

## Why

"Things happen when the player is there" (2026-11-25 feedback). Instead of events always firing at a fixed world position from init-time plan, proximity-targeted events resolve their center at fire time against the current `activeChunks` (viewport). Fires near the player, so the world feels alive and reactive. Works against the current fully-materialized world — `CaveRun.advance` already accepts `activeChunks: ChunkRegion?` and the host already computes it. Does NOT require tall world / streaming.

## Scope

### Files to modify
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — `WorldEventPlanEntry` gains `targeting: TargetingMode`; plan generation assigns mode from biome config; add `resolveCenter(entry:activeChunks:rng:)`
- `Sources/SimulationCore/Session/WorldEventAdvance.swift` — `advanceWorldEvents` takes `activeChunks` and resolves proximity entries at fire time
- `Sources/SimulationCore/Session/CaveRun.swift` — `advance` passes `activeChunks` into `advanceWorldEvents`
- `Sources/SimulationCore/World/ChunkRegion.swift` — add `expanded(by: Int) -> ChunkRegion` helper (for ±1 chunk radius)

### Types

```swift
// In WorldEventScheduler.swift
public enum TargetingMode: Equatable, Sendable {
    /// Fire at the plan's stored center (default; preserves pre-slice behavior).
    case fixedCenter(CellPosition)
    /// Fire at a position within ±radiusChunks chunks of an active chunk, resolved at fire time.
    case nearActiveChunks(radiusChunks: Int)
}
```

`WorldEventPlanEntry` replaces its `center: CellPosition` with `targeting: TargetingMode`, or keeps `center` as the fallback base and adds `targeting`.

### `advanceWorldEvents` signature change
```swift
public mutating func advanceWorldEvents(
    activeChunks: ChunkRegion?,
    ... existing params
) -> WorldEventTickResult
```

Resolution rule:
- `.fixedCenter(c)` → center = `c` (exact; unchanged from pre-slice).
- `.nearActiveChunks(r)` → require `activeChunks != nil`; pick a chunk deterministically from the salted viewport RNG stream (`seed &+ 0xbf58476d1ce4e5b9`): `cx = rng.bounded(min: activeChunks.x.lowerBound, max: activeChunks.x.upperBound)`, similarly `cy`. Clamp cell center within ±`r` chunks of that chunk. Center is in-bounds.
- `activeChunks == nil` → fall back to the stored base center exactly (headless/tests without viewport).

### Determinism: separate stream
Proximity center selection draws from a **separate** salted SplitMix64 stream advanced **per fired proximity event**. The plan-generation stream is untouched → `triggerTick`, `kind`, and `intensity` never depend on `activeChunks`. Replay contract (docs/interfaces/cave-world-and-cave-run.md:390) already states "same seed + same per-tick `activeChunks` sequence → identical outcome."

### Sanctuary gating
`advanceWorldEvents` must not fire while `sanctuaryState != .notInSanctuary`. Add a guard so events cannot fire in the safe zone.

## Acceptance

All criteria run in default fast tier (Release, `swift test --parallel`, ≤60 s wall, no test >3 s):

1. **Nil fallback bit-identical**: Run `advanceWorldEvents` with `activeChunks == nil`; `FiredEvent.center` equals the pre-slice `fixedCenter` base center for every event. Same seed, same ticks → identical sequence.
2. **Proximity targeting**: Run 600 ticks with a non-nil `activeChunks` covering a known sub-region; every `nearActiveChunks` event's fired center is within `radiusChunks` chunks of an active chunk and intersects ≥1 active chunk.
3. **Determinism with activeChunks**: Same seed + same per-tick `activeChunks` sequence, two independent `CaveRun` instances → identical `FiredEvent` sequence (kind, tick, center, radius).
4. **Cycle independence**: Same seed but a *different* `activeChunks` sequence → same `triggerTick`/`kind` set (plan unchanged), only centers differ.
5. **Bounds**: Across ≥4 seeds, every resolved center is in `Simulation.coordinateBounds`.
6. **Sanctuary**: With `sanctuaryState` active, no events fire within the sanctuary window.
7. **Default tier green**: `swift test --parallel -c release` ≤ 60 s warm, 0 tests > 3 s.

## Non-Goals

- Tall-world cross-band persistence (separate goal `world-dynamic-events-biome-tall-persistence`).
- Viewport-based *scheduling* (changing `triggerTick`/`kind` based on player position) — breaks replay determinism; only *targeting* is proximity-based.
- Chunk streaming / demand-driven loading (`world-streaming`).
- Rendering, HUD.

## Result