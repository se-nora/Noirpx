---
id: world-dynamic-events-scheduler
title: Event scheduler core + caveIn + floodPulse
status: todo
priority: 46
complexity: 7
track: noita
depends: [boss-arena-daily-seeds]
blocked-by: []
areas: [sim-rules, sim-engine]
runner: claude
group: world-dynamic-events
---

## Why

Core infrastructure for seeded, tick-scheduled world events. The scheduler owns its salted RNG stream, generates a deterministic event plan at `CaveRun.init`, fires events at a fixed point in the tick pipeline (before the material tick), and enqueues batches of existing commands (`SimulationCommand`, `ExplosionInput`). First two event types: `caveIn` (ceiling collapse + rock/sand writes + explosion batch) and `floodPulse` (water injection wave). No HUD, no new physics. Same-build replay determinism is a hard acceptance criterion.

## Scope

### Files to create
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — `WorldEvent`, `WorldEventPlan`, `WorldEventScheduler`, `advanceWorldEvents`
- `Sources/SimulationCore/Session/WorldEventAdvance.swift` — kind handlers (`handleCaveIn`, `handleFloodPulse`)

### Files to edit
- `Sources/SimulationCore/Session/CaveRun.swift` — add `worldEventScheduler: WorldEventScheduler`, `worldEventPlan: WorldEventPlan`; call `WorldEventScheduler.generatePlan()` in `init`; call `advanceWorldEvents` in `advance` (after biome hazards, before material tick); expose `lastFiredEvent` and `nextScheduledTick` as public read-only state.
- `docs/interfaces/cave-world-and-cave-run.md` — add section documenting scheduled events, digest divergence from pre-event builds after first event tick, salted RNG stream contract.

### Event scheduler design
- **Salted RNG**: `WorldEventScheduler` takes `seed` and constructs a SplitMix64 with `seed &+ 0x9e3779b97f4a7c15` (different from material RNG). All schedule decisions (first event tick, interval, event type, target region) draw from this stream.
- **Plan generation at init**: `generatePlan(runLength: 600, worldSize: CaveWorldSize, spawnPad: CellPosition, goal: CellPosition)` returns a fixed `WorldEventPlan` array. Each entry: `triggerTick`, `kind`, `region` (center + radius), `intensity`.
- **Spawn clearance**: Target regions never within Chebyshev distance 6 of spawn pad or shaft goal (reuse `CaveSpawnTemplate.layout` for coordinates).
- **Firing point in tick**: `CaveRun.advance` calls `advanceWorldEvents` **at the top, before `simulation.advance`** — events see post-material world from previous tick and enqueue commands for `simulation.currentTick + 1`, so they apply in the `simulation.advance` that immediately follows.
- **Command budgets**: Events respect existing `Simulation.maxSpellCommandsPerTick` (material commands) and explosion chain depth (`maxChainDepth`). Large events truncate; partial fire is acceptable.
- **Session-only state**: `WorldEventPlan` and `lastFiredEvent` are not in `SimulationSnapshot`, not in digest. Save/load re-inits `CaveRun` → regenerates identically.

### Event types (slice 1)
| Kind | Behavior | Commands enqueued |
|---|---|---|
| `caveIn` | Rectangular ceiling region (width 8–16, height 4–8) at target center. Clear to `.empty` (commands), write `.rock`/`.sand` at ceiling edge (commands), enqueue `ExplosionInput` at center (radius 3, power 2). | ~200 `SimulationCommand` + 1 `ExplosionInput` |
| `floodPulse` | Horizontal wave from target center (radius 6). Write `.water` in expanding diamond pattern over 3 ticks (3 command batches). | ~150 `SimulationCommand` per tick × 3 ticks |

### Public observable state (for HUD slice later)
```swift
public struct WorldEventPlanEntry: Equatable, Sendable {
    public let triggerTick: UInt64
    public let kind: WorldEventKind
    public let center: CellPosition
    public let radius: Int
    /// 1...3; drives event magnitude (e.g. debris body count and size range).
    public let intensity: UInt8
}
public struct FiredEvent: Equatable, Sendable {
    public let tick: UInt64
    public let kind: WorldEventKind
    public let center: CellPosition
    public let radius: Int
}
```
On `CaveRun`:
```swift
public let worldEventPlan: [WorldEventPlanEntry]  // full plan, fixed at init
public private(set) var lastFiredEvent: FiredEvent? = nil
public var nextScheduledTick: UInt64? { worldEventPlan.first { $0.triggerTick > currentTick }?.triggerTick }
```

## Acceptance

All criteria run in the default fast tier (Release, `swift test --parallel`, ≤60 s wall, no test >3 s):

1. **Replay determinism**: Same seed (e.g., 42), 256×128, 600 ticks, no input → run twice in-process → identical `worldEventPlan`, identical `lastFiredEvent` sequence, identical `SimulationSnapshot.digest` at ticks 1, 300, 600.
2. **Seed variance**: ≥2 distinct seeds (42, 64) produce different `worldEventPlan` (at least one differing `triggerTick` or `kind` or `center`).
3. **Both event types fire**: Scripted 600-tick fixture at 256×128 with seed 42 → at least one `caveIn` and one `floodPulse` fire within the 600 ticks.
4. **CaveIn effects**: When `caveIn` fires, solid-cell count in the target region decreases >0, debris particle count increases >0 (existing explosion/debris path exercised), snapshot diff vs. events-disabled run is non-empty.
5. **FloodPulse effects**: When `floodPulse` fires, water-cell count in the wave region increases >0 over the 3-tick wave, snapshot diff vs. events-disabled run is non-empty.
6. **Bounds + clearance**: On the five daily seeds (`DailyWorld.seeds`) at 256×128 and 512×256, every event target is in-bounds and outside Chebyshev distance 6 of spawn pad and goal.
7. **Bounded work**: Cells touched per event ≤ published constant (`maxCellsPerCaveIn = 500`, `maxCellsPerFloodPulse = 300`); 600-tick event fixture completes < 3 s in Release (Release p95 tick ≤ 5 ms with events).
8. **No clock/devices**: Firing ticks are a pure function of seed + tick (asserted by test 1 with two independent `CaveRun` instances).
9. **Default tier green**: `swift test --parallel -c release` ≤ 60 s warm, 0 tests > 3 s.

## Non-Goals

- HUD event banner/flash and its `GamePresentation` test (slice `world-dynamic-events-hud`).
- `gasIgnitionSweep`, `fallingDebrisShower` event types (need gas material / rigid bodies).
- Player-proximity and viewport-targeted events (needs viewport as scheduling input, later slice with `world-continuous-descent`).
- Biome-specific event tuning beyond one default registry entry; boss-triggered events.
- Cross-version replay, cross-device determinism, save/replay of event state.
- Resident-mode parity (resident mode is intentionally non-deterministic; scheduler is deterministic-mode only).
- Any change to material behavior, explosion balance, or the material RNG stream.

## Result