---
id: world-dynamic-events-biome-registry
title: Biome event registry + plan consumption
status: todo
priority: 52
complexity: 4
track: noita
depends: [world-dynamic-events-scheduler]
blocked-by: []
areas: [sim-rules]
runner: claude
group: world-dynamic-events-biome
---

## Why

Per-biome event tuning (frequency, intensity, allowed kinds) so different biomes produce visibly different event mixes. The registry is independent of worldgen — it lives in the session layer and keys by clamped biome level (1…8). Does NOT require tall world; lands against current single-level `CaveRun` which regenerates the plan on each `nextLevel()`.

## Scope

### Files to create
- `Sources/SimulationCore/Session/WorldEventBiomeRegistry.swift` — `BiomeEventConfig`, `BiomeEventRegistry` types

### Files to modify
- `Sources/SimulationCore/Session/WorldEventScheduler.swift` — `generatePlan` reads `BiomeEventRegistry.config(forLevel:)` for weighted kind pick, interval roll, intensity roll

### Types

```swift
// WorldEventBiomeRegistry.swift
public struct BiomeEventConfig: Equatable, Sendable {
    public let weights: [WorldEventKind: Int]           // relative integer weights (0 = never)
    public let minIntervalTicks: UInt64
    public let maxIntervalTicks: UInt64
    public let intensityRange: ClosedRange<UInt8>       // 1…3
    public let allowedKinds: [WorldEventKind]           // explicit allow-list in fixed order
}

public struct BiomeEventRegistry: Equatable, Sendable {
    // Keyed by clamped biome level (1…8). Pure function of level.
    public static func config(forLevel level: Int) -> BiomeEventConfig
}
```

### `generatePlan` consumption (at `CaveRun.init`)
```swift
let biomeLevel = min(max(runLevel, 1), 8)  // matches CaveBiomeRoster clamping
let registry = BiomeEventRegistry.config(forLevel: biomeLevel)

// Weighted pick over registry.allowedKinds (ordered by WorldEventKind.allCases)
let kind = weightedPick(registry.allowedKinds, weights: registry.weights, rng: &planRNG)
// Interval roll in [min, max]
let triggerTick = nextTick + rng.bounded(min: registry.minIntervalTicks, max: registry.maxIntervalTicks)
// Intensity roll in range
let intensity = UInt8(rng.bounded(min: Int(registry.intensityRange.lowerBound), max: Int(registry.intensityRange.upperBound)))
```

### Default entry (biome 1 "Mossy Surface")
Mirrors the pre-slice single-default behavior so `world-dynamic-events-scheduler` tests pass unchanged:
- `weights`: `[.caveIn: 60, .floodPulse: 40]`
- `minIntervalTicks`: 300 (5 s)
- `maxIntervalTicks`: 900 (15 s)
- `intensityRange`: 1…2
- `allowedKinds`: `[.caveIn, .floodPulse]`

### Registry entries for biomes 2…8
Progressive tuning matching biome hazard/flammability character (exact values in implementation):
- Biome 2 (Collapsed Mine): higher `caveIn` weight, lower interval
- Biome 3 (Frozen Vault): add `fallingDebrisShower` when debris slice lands
- Biome 4 (Coal Works): `gasIgnitionSweep` weight > 0 when gas slice lands
- …biomes 5–8 progressively more intense

## Acceptance

All criteria run in default fast tier (Release, `swift test --parallel`, ≤60 s wall, no test >3 s):

1. **Biome-specific plans**: Seed 42, 256×128, 600 ticks. Run `CaveRun.init` with `level = 1` (Mossy Surface) → plan A. Run with `level = 4` (Coal Works) → plan B. `planA` and `planB` differ in at least one `kind` distribution (weighted count per kind over 600 ticks).
2. **Same seed → identical plan**: Two independent `CaveRun` instances, same seed, same level → bit-identical `worldEventPlan` array.
3. **Registry config determinism**: `BiomeEventRegistry.config(forLevel:)` is a pure function; calling it twice with same level returns `Equatable`-equal structs.
4. **Integer weights only**: No `Double`/`Float` in registry; weighted pick uses ordered `WorldEventKind.allCases` to avoid dictionary iteration non-determinism.
5. **Default tier green**: `swift test --parallel -c release` ≤ 60 s warm, 0 tests > 3 s.

## Non-Goals

- Tall-world persistence (single plan across biome bands) — separate goal `world-dynamic-events-biome-tall-persistence`.
- Viewport-proximity targeting — separate goal `world-dynamic-events-viewport-targeting`.
- New event kinds (handled by their own slices).
- Coupling to `CaveBiomeConfig` or worldgen types.

## Result