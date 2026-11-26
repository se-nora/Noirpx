# Technical Spec: creature-spawn-ecology

## 1. New Data Structures

### 1.1 SpawnTableEntry
Internal struct representing one row in a biome's spawn table. Links a `Creature.Kind` to spawn parameters.

```swift
internal struct SpawnTableEntry: Equatable, Sendable {
    let kind: Creature.Kind
    let weight: Double          // Selection weight within band
    let minPackSize: Int        // Minimum creatures per pack (default 1)
    let maxPackSize: Int        // Maximum creatures per pack (default 1)
    let rarity: Rarity          // common | uncommon | rare | legendary
    let sizeTier: SizeTier      // small | medium | large (affects budget cost)
    let spawnTags: [String]     // Copied from species.spawnTags for fast filtering
    let spawnRules: [String]    // Copied from roster entry
    let depthScaling: Double    // Copied from roster entry
}
```

### 1.2 Rarity
```swift
internal enum Rarity: Int, Equatable, Sendable, CaseIterable {
    case common = 100      // 100% weight multiplier
    case uncommon = 50     // 50% weight multiplier
    case rare = 15         // 15% weight multiplier
    case legendary = 3     // 3% weight multiplier
    var multiplier: Double { Double(rawValue) / 100.0 }
}
```

### 1.3 SizeTier
```swift
internal enum SizeTier: Int, Equatable, Sendable, CaseIterable {
    case small = 1    // Budget cost = 1
    case medium = 2   // Budget cost = 2
    case large = 3    // Budget cost = 3
    var budgetCost: Int { rawValue }
}
```

### 1.4 PackDefinition
Defines how a species spawns in groups.

```swift
internal struct PackDefinition: Equatable, Sendable {
    let minSize: Int
    let maxSize: Int
    let spacing: Int        // Chebyshev distance between pack members
    let cohesion: Double    // 0.0-1.0: how tightly packed
}
```

### 1.5 BiomeSpawnTable
Per-biome spawn configuration built from `CaveBiomeConfig.creatureRoster` + species catalog.

```swift
internal struct BiomeSpawnTable: Sendable {
    let biomeName: String
    let entriesByBand: [Int: [SpawnTableEntry]]  // bandIndex → entries
    let packDefs: [Creature.Kind: PackDefinition]
    let baseBudget: Int            // From biome config or level
    let budgetDepthScaling: Double // Multiplier per depth band
}
```

### 1.6 ExclusionZone
Hard exclusion zones where no spawns may occur.

```swift
internal struct ExclusionZone: Equatable, Sendable {
    let center: CellPosition
    let radius: Int           // Chebyshev radius
    let kind: ExclusionKind
}

internal enum ExclusionKind: Equatable, Sendable {
    case spawnPad
    case sanctuary
    case descentCorridor
}
```

## 2. Algorithm: Weighted Selection Per Biome and Depth Band

### 2.1 Build BiomeSpawnTable (once per biome config)
1. For each `CreatureRosterEntry` in `biomeConfig.creatureRoster`:
   - Look up `CreatureSpecies` for `kind`
   - Determine `Rarity` from `spawnTags` (e.g., "rare" tag → `Rarity.rare`, default `common`)
   - Determine `SizeTier` from `species.width * species.height` (≤6: small, ≤12: medium, >12: large)
   - Determine `PackDefinition` from `movementMode` + `spawnTags`:
     - ground/hopper + "pack" tag → min=2, max=4, spacing=2
     - flyer/swimmer → min=1, max=2, spacing=3
     - default → min=1, max=1
   - Create `SpawnTableEntry` with `weight = Double(countBudget) * depthScaling * rarity.multiplier`
   - Assign to each biome band that overlaps the species' preferred depth (via `spawnTags` like "deep", "surface") or all bands if unspecified
2. Store `packDefs[kind] = packDef`
3. `baseBudget = sum of countBudget across roster`
4. `budgetDepthScaling = 1.0 + 0.5 * (bandIndex / Double(N-1))` where band 0 = deep

### 2.2 Candidate Generation (per spawn call)
1. Build `ExclusionZone`s:
   - Spawn pad: center = `layout.worldX(layout.spawnCell.0), layout.worldY(layout.spawnCell.1)`, radius = 10
   - Sanctuary: if `level > 1`, sanctuary bounds from `SanctuaryWorldGenerator` (Chebyshev radius 12 from sanctuary center)
   - Descent corridor: shaft band ± species width + 2, from `padFloorRow` down to `carveBottomRow`
2. For each band (bottom-to-top: deep=0, mid=1, surface=2...):
   - Get entries for this band from `entriesByBand[bandIndex]`
   - For each entry, scan valid positions in band's `rowRange`:
     - Skip if in any exclusion zone (Chebyshev distance ≤ radius)
     - Validate floor, body clearance, spawn rules (existing logic)
     - Add candidate with `(pos, kind, bandIndex, entry)`
3. Collect all candidates across bands

### 2.3 Budget Calculation
```swift
// Per-band budget weight: deep=1.0, mid=0.8, surface=0.6 (for 3 bands)
// Generalized: weight[i] = max(0.2, 1.0 - 0.2 * (N - 1 - i))
func bandWeight(bandIndex: Int, bandCount: Int) -> Double {
    max(0.2, 1.0 - 0.2 * Double(bandCount - 1 - bandIndex))
}

// Effective budget per kind = baseBudget * depthScaling * avgBandWeight * sizeTierCostAdjustment
// Total budget capped at globalCap (20)
```

### 2.4 Selection with Packs
1. Shuffle candidates per kind using SplitMix64 (seeded: `seed ^ 0xC0FFEE_C0FFEE ^ UInt64(level)`)
2. Round-robin across kinds in roster order:
   - For each kind, while `selectedCount[kind] < effectiveBudget[kind]`:
     - Take next candidate
     - Check pack spacing against already selected (Chebyshev ≥ packDef.spacing)
     - If valid, determine pack size: `packSize = min(maxPackSize, max(minPackSize, Int(rng.next() % UInt64(maxPackSize - minPackSize + 1)) + minPackSize))`
     - Place pack leader at candidate position
     - Place pack members around leader in spiral order within `packDef.spacing`, validating each position
     - Count each member against kind's budget and global cap
     - Stop if global cap (20) reached
3. Return selected spawns

## 3. Per-Level Population Budget Scaling

- Level 1 (surface): budget = baseBudget × 0.5
- Level 2-3 (mid): budget = baseBudget × 0.75
- Level 4-6 (deep): budget = baseBudget × 1.0
- Level 7+ (very deep): budget = baseBudget × 1.25 (capped at globalCap 20)
- Implemented via `budgetDepthScaling` in `BiomeSpawnTable` and `bandWeight`

## 4. Exclusion Zones

| Zone | Center | Radius | Notes |
|------|--------|--------|-------|
| Spawn Pad | `layout.spawnCell` world pos | 10 Chebyshev | Hard: no spawns ever |
| Sanctuary | Sanctuary room center | 12 Chebyshev | Only when `level > 1` and in sanctuary |
| Descent Corridor | Shaft band columns | shaftWidth/2 + species.maxWidth + 2 | Vertical: padFloorRow to carveBottomRow |

Check: `max(abs(cx - wx), abs(cy - wy)) <= radius` → exclude

## 5. Determinism

- Single `SplitMix64` RNG per `generateCreatureSpawns` call
- Seed: `seed ^ 0xC0FFEE_C0FFEE ^ UInt64(level) ^ UInt64(biomeName.hashValue & 0xFFFF)`
- RNG stream consumed in fixed order:
  1. Per-kind candidate shuffle (roster order)
  2. Round-robin selection order
  3. Pack size rolls
  4. Pack member placement order (spiral)
- No external RNG consumption
- Same seed + level + biome → identical spawn list

## 6. File Impact List

### Modified
- `Sources/SimulationCore/Session/CreatureSpawn.swift` — Replace `generateCreatureSpawns` implementation
- `Sources/SimulationCore/Session/CaveRun.swift` — Update `spawnCreatures` to pass level/biome info

### New Internal Types (in CreatureSpawn.swift or new file)
- `SpawnTableEntry`, `Rarity`, `SizeTier`, `PackDefinition`, `BiomeSpawnTable`, `ExclusionZone`, `ExclusionKind`

### Tests
- `Tests/SimulationCoreTests/CreatureSpawnTests.swift` — Add tests for:
  - Distinct distribution per biome (10 seeds × 8 biomes)
  - Budget scaling with depth
  - Exclusion zone compliance
  - Pack spawning
  - Determinism (same seed = identical)
  - Performance benchmark

## 7. Test Strategy

### Unit Tests (fast tier)
- `testBiomeDistributionDistinct`: 10 seeds per biome, compare species histograms, require KL-divergence > threshold
- `testDepthBudgetScaling`: Verify level 1 < level 4 < level 7 spawn counts
- `testExclusionZones`: Zero spawns in pad/sanctuary/corridor across 10 seeds × 3 biomes
- `testPackSpawning`: Verify multi-creature packs for species with pack tags
- `testDeterminism`: Same seed + level → identical spawn arrays
- `testGlobalCap`: Never exceeds 20

### Performance Test (slow tier)
- `testSpawnGenerationPerformance`: 100 iterations, median ≤ 2 ms (debug), ≤ 0.5 ms (release)

### Manual Verification
- Run app, descend 5 levels per biome, screenshot spawn variety, verify no spawns in safe zones

## 8. Risks and Tradeoffs

| Risk | Mitigation |
|------|------------|
| Determinism drift if RNG order changes | Document RNG consumption order in code comments; test determinism explicitly |
| Budget overshoot on deep levels | Cap at globalCap 20; scale proportionally with largest-remainder |
| Exclusion zone math errors near chunk boundaries | Use world coordinates consistently; test with sanctuary at chunk boundaries |
| Performance regression from larger candidate sets | Early-exit candidate scan when budget filled; limit max candidates per kind |
| Pack placement invalid positions | Validate each pack member; fall back to solo if no valid positions |
| SpeciesRegistry API changes | Don't depend on SpeciesRegistry; use existing `species(for:)` and `speciesCatalog` |
| Contract damage if CreatureRosterEntry changes | Only read existing fields; new fields are optional with defaults |