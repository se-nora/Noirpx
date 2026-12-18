# Spec: Material Terrain Tiers (material-terrain-tiers)

## Goal

Add 9 new solid/powder materials with distinct hardness, diggability, blast resistance,
corrosion, and melt/freeze behavior. Each new material gets its own `MaterialStepper` case
and `MaterialBehavior` subclass (Option A). Total material count goes from 21 to 30.

## CONTRACTS

### New Material Enum Cases (IDs 21-29)

| ID | Name | Phase | Hardness | Density | Tags | Notes |
|----|------|-------|----------|---------|------|-------|
| 21 | topsoil | powder | 15 | 40 | B | Soft dirt, falls like sand; displaces water/oil (density 40 < water 60) |
| 22 | sandstone | static | 70 | 85 | B | Sedimentary rock |
| 23 | denseRock | static | 95 | 100 | B | Hard volcanic basement; corrodible |
| 24 | volcanicRock | static | 85 | 95 | B | Lava-adjacent hard rock; corrodible, blastSteamChance 20 |
| 25 | permafrost | static | 30 | 40 | B | Frozen soil; meltPoint=30, blastSteamChance 40; carries heat when falling |
| 26 | coal | powder | 20 | 55 | A,B,C | Flammable fuel; falls + burns out; ignitionThreshold=80, burnoutAge=80 |
| 27 | wood | static | 35 | 60 | A,B,C | Flammable building material; burns in place; ignitionThreshold=120, burnoutAge=100 |
| 28 | metal | static | 255 | 100 | B | Hardest tier; acid-resistant (corrodibility=0), blastFireChance=0 |
| 29 | glass | static | 200 | 80 | B | Brittle, acid-proof; semi-transparent (MaterialOptics transmission) |

**Tags legend:** A=contactActor, B=blocksCharacter, C=canBurn

### New MaterialStepper Cases

Each new material gets its own stepper case (Option A — no sharing):

```swift
case topsoil, sandstone, denseRock, volcanicRock, permafrost, coal, wood, metal, glass
```

### New MaterialBehavior Subclasses

9 new behavior classes, one per material:

| Material | Behavior Class | Inherits From | Key Behavior |
|----------|---------------|---------------|-------------|
| topsoil | TopsoilBehavior | MovingBehavior | Falls like sand; canDisplace water/oil |
| sandstone | SandstoneBehavior | SolidBehavior | Inert static |
| denseRock | DenseRockBehavior | SolidBehavior | Inert static |
| volcanicRock | VolcanicRockBehavior | SolidBehavior | Inert static |
| permafrost | PermafrostBehavior | MovingBehavior | Falls; melts at 8-connected neighbor heat > 30; carries heat like IceBehavior |
| coal | CoalBehavior | FlammableMovingBehavior | Flammable powder; falls + burns out |
| wood | WoodBehavior | FlammableStaticBehavior | Flammable static; burns out |
| metal | MetalBehavior | SolidBehavior | Inert static; corrodibility=0 |
| glass | GlassBehavior | SolidBehavior | Inert static; corrodibility=0 |

### Shared Base Classes for Flammable Moving/Static

```swift
// FlammableMovingBehavior: inherits from MovingBehavior, INLINES flammable logic (receiveHeat, heats, ignition/burnout)
// Since Swift doesn't support multiple inheritance, we inline the FlammableBehavior logic here
// rather than inheriting from both MovingBehavior and FlammableBehavior.
class FlammableMovingBehavior: MovingBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] { [(0, -1), (direction, -1), (-direction, -1)] }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
    // Flammable logic (receiveHeat, ignition check) is implemented in CoalBehavior.resolve;
    // this base only provides movement + acts/usesDirection/offsets/canDisplace for powder
}

// FlammableStaticBehavior: inherits from MaterialBehavior (SolidBehavior is final), INLINES flammable logic
class FlammableStaticBehavior: MaterialBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { false }
    // Flammable logic (receiveHeat, ignition check) is implemented in WoodBehavior.resolve;
    // this base only provides acts/usesDirection for static materials
}
```

**Note:** The existing `FlammableBehavior` class (for pitch, oil, blood, corpse) remains unchanged and continues to inherit from `FlameBehavior → ReactiveBehavior → MaterialBehavior`. The new base classes `FlammableMovingBehavior` and `FlammableStaticBehavior` inline the flammable logic (receiveHeat, ignition check via `MaterialBehavior.ignitionThreshold`, burnoutAge from combustion) because Swift doesn't support multiple inheritance. `FlammableStaticBehavior` inherits from `MaterialBehavior` (not `SolidBehavior`, which is `final`). Both check `thermal.burnElapsed` (not `heatAge`) for burnout, matching `FlammableBehavior`. **Burnout handling + burnElapsed increment + fire spread are implemented in `CoalBehavior.resolve` and `WoodBehavior.resolve` (not in the shared bases).**

### MaterialProperties for New Rows (match MaterialCatalog.swift:110-156)

```swift
// topsoil (21)
MaterialProperties(stepper: .topsoil, phase: .powder, hardness: 15, density: 40,
    tags: [.blocksCharacter], assetName: "topsoil",
    corrodibility: 1, blastFireChance: 20)

// sandstone (22)
MaterialProperties(stepper: .sandstone, phase: .static, hardness: 70, density: 85,
    tags: [.blocksCharacter], assetName: "sandstone",
    corrodibility: 1, blastFireChance: 10)

// denseRock (23)
MaterialProperties(stepper: .denseRock, phase: .static, hardness: 95, density: 100,
    tags: [.blocksCharacter], assetName: "denseRock",
    corrodibility: 1, blastFireChance: 5)

// volcanicRock (24)
MaterialProperties(stepper: .volcanicRock, phase: .static, hardness: 85, density: 95,
    tags: [.blocksCharacter], assetName: "volcanicRock",
    corrodibility: 1, blastFireChance: 10, blastSteamChance: 20)

// permafrost (25)
MaterialProperties(stepper: .permafrost, phase: .static, hardness: 30, density: 40,
    tags: [.blocksCharacter], assetName: "permafrost",
    corrodibility: 1, blastFireChance: 10, blastSteamChance: 40, meltPoint: 30)

// coal (26)
MaterialProperties(stepper: .coal, phase: .powder, hardness: 20, density: 55,
    tags: [.blocksCharacter, .contactActor, .canBurn], assetName: "coal",
    combustion: .init(ignitionThreshold: 80, burnoutAge: 80),
    corrodibility: 1, blastFireChance: 20)

// wood (27)
MaterialProperties(stepper: .wood, phase: .static, hardness: 35, density: 60,
    tags: [.blocksCharacter, .contactActor, .canBurn], assetName: "wood",
    combustion: .init(ignitionThreshold: 120, burnoutAge: 100),
    corrodibility: 1, blastFireChance: 30)

// metal (28)
MaterialProperties(stepper: .metal, phase: .static, hardness: 255, density: 100,
    tags: [.blocksCharacter], assetName: "metal",
    corrodibility: 0, blastFireChance: 0)

// glass (29)
MaterialProperties(stepper: .glass, phase: .static, hardness: 200, density: 80,
    tags: [.blocksCharacter], assetName: "glass",
    corrodibility: 0, blastFireChance: 0)
```

### Exhaustive Switch Sites Requiring Updates

1. **MaterialCatalog.properties(of:)** — 9 cases already added
2. **MaterialCatalog.withBehavior(stepper:)** — 9 cases already added
3. **MaterialStepper enum** — 9 cases already added
4. **MaterialBehavior static lets** — 9 instances already added
5. **MaterialOptics.of(_:)** — 9 cases already in switch (compile-blocking: no default)
6. **FixturePixels.palettePointers** — 9 entries already added
7. **FixturePixels.isShimmerMaterial** — glass explicitly set to true (line 156); others default false
8. **FixturePixels.materialColor** — 9 cases already added
9. **FixturePixels.cellColor** — 9 cases already added (coal/wood do NOT switch on isBurning)
10. **WandCasting.wandName** — 9 cases already added
11. **HUDAccessibility.materialName** — 9 cases already added
12. **FixturePixels.emissiveLight** — coal/wood burning cases already added (same color as fire)
13. **FixturePixels.rasterize / rasterizeChunk / rasterizeFromRenderFrame** — isPitchOrOil inline checks NOT extended to coal/wood
14. **LightingTests** — solids array already includes all 9 materials (topsoil in liquids per test categorization)
15. **SaveCodec** — no change needed; raw values 0-29 decode fine (digestVersion=20, rulesVersion=25)

### PermafrostBehavior Melt Logic (match PermafrostBehavior.swift)

```swift
final class PermafrostBehavior: MovingBehavior, @unchecked Sendable {
    static var meltThreshold: UInt16 {
        guard let point = Material.permafrost.properties.meltPoint else {
            preconditionFailure("permafrost row declares no meltPoint")
        }
        return point
    }

    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] {
        [(0, -1), (direction, -1), (-direction, -1)]
    }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        // Check 8-connected neighbors for heat > meltThreshold
        let neighbors8 = [(-1,-1),(0,-1),(1,-1),(-1,0),(1,0),(-1,1),(0,1),(1,1)]
        let hasHeatSource = neighbors8.contains { dx, dy in
            let t = CellPosition(x: source.x + dx, y: source.y + dy)
            guard canVisit(t) else { return false }
            let m = material(t)
            if m == .fire || m == .lava { return true }
            return thermal(t).heat > Self.meltThreshold
        }
        if hasHeatSource {
            // Melts to water
            var action = MaterialAction()
            action.writes.append((source, .water))
            action.moved.append(source)
            action.thermalWrites.append((source, .zero))
            return action
        }
        // Otherwise falls like a powder — carry thermal state like IceBehavior
        var action = super.resolve(source: source, current: current, destinations: destinations,
                                   direction: direction, maximumY: maximumY, canVisit: canVisit,
                                   material: material, moved: moved,
                                   secondary: secondary, thermal: thermal, rng: rng)
        // Preserve heat when moving (like IceBehavior: write to ALL moved cells)
        let sourceHeat = thermal(source).heat
        for pos in action.moved {
            action.thermalWrites.append((pos, ThermalCellState(heat: sourceHeat, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
        }
        return action
    }
}
```

### TopsoilBehavior — canDisplace Override (match TopsoilBehavior.swift)

```swift
final class TopsoilBehavior: MovingBehavior, @unchecked Sendable {
    override var acts: Bool { true }
    override var usesDirection: Bool { true }
    override func offsets(direction: Int) -> [(Int, Int)] {
        [(0, -1), (direction, -1), (-direction, -1)]
    }
    override func canDisplace(_ material: Material, dy: Int) -> Bool {
        material == .water || material == .oil
    }
}
```

### CoalBehavior — Flammable Moving with Burnout (match CoalBehavior.swift)

```swift
final class CoalBehavior: FlammableMovingBehavior, @unchecked Sendable {
    /// Burning turns before burnout: the row's combustion burnoutAge.
    final var burnoutAge: UInt16 {
        material.properties.combustion?.burnoutAge ?? 0
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = MaterialAction()
        let tState = thermal(source)
        
        // If burning, increment burnElapsed and spread fire to neighbors
        if tState.isBurning {
            // Increment burnElapsed (like FlammableBehavior.resolve)
            var newThermal = tState
            newThermal.burnElapsed += 1
            action.thermalWrites.append((source, newThermal))
            
            // Spread fire to 4-connected neighbors (cardinal) that can burn
            let neighbors4 = [(-1,0),(1,0),(0,-1),(0,1)]
            for (dx, dy) in neighbors4 {
                let n = CellPosition(x: source.x + dx, y: source.y + dy)
                guard canVisit(n) else { continue }
                let nMat = material(n)
                if let nCombustion = nMat.properties.combustion,
                   !thermal(n).isBurning,
                   nCombustion.ignitionThreshold <= tState.heat {
                    action.thermalWrites.append((n, ThermalCellState(heat: tState.heat, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
                }
            }
        }
        
        // Burnout check: if incremented burnElapsed >= burnoutAge, turn to empty
        if let combustion = current.properties.combustion,
           tState.isBurning {
            // We need to check the incremented burnElapsed
            let incrementedBurnElapsed = tState.burnElapsed + 1
            if incrementedBurnElapsed >= combustion.burnoutAge {
                action.writes.append((source, .empty))
                action.moved.append(source)
                action.thermalWrites.append((source, .zero))
                return action
            }
        }
        
        // If not burning but heat >= ignitionThreshold, ignite
        if !tState.isBurning, let combustion = current.properties.combustion, tState.heat >= combustion.ignitionThreshold {
            action.thermalWrites.append((source, ThermalCellState(heat: tState.heat, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
        }
        
        // Then fall/move using FlammableMovingBehavior.resolve -> MovingBehavior.resolve
        let moveAction = super.resolve(source: source, current: current, destinations: destinations,
                                       direction: direction, maximumY: maximumY, canVisit: canVisit,
                                       material: material, moved: moved,
                                       secondary: secondary, thermal: thermal, rng: rng)
        action.writes.append(contentsOf: moveAction.writes)
        action.moved.append(contentsOf: moveAction.moved)
        action.thermalWrites.append(contentsOf: moveAction.thermalWrites)
        return action
    }
}
```

### WoodBehavior — Flammable Static with Burnout (match WoodBehavior.swift)

```swift
final class WoodBehavior: FlammableStaticBehavior, @unchecked Sendable {
    /// Burning turns before burnout: the row's combustion burnoutAge.
    final var burnoutAge: UInt16 {
        material.properties.combustion?.burnoutAge ?? 0
    }

    override func resolve(source: CellPosition, current: Material, destinations: [CellPosition],
                          direction: Int, maximumY: Int, canVisit: (CellPosition) -> Bool,
                          material: (CellPosition) -> Material,
                          moved: MovedTracker,
                          secondary: [CellPosition],
                          thermal: (CellPosition) -> ThermalCellState,
                          rng: () -> Bool = { false }) -> MaterialAction {
        var action = MaterialAction()
        let tState = thermal(source)

        // If burning, increment burnElapsed and spread fire to neighbors
        if tState.isBurning {
            // Increment burnElapsed (like FlammableBehavior.resolve)
            var newThermal = tState
            newThermal.burnElapsed += 1
            action.thermalWrites.append((source, newThermal))

            // Spread fire to 4-connected neighbors (cardinal) that can burn
            let neighbors4 = [(-1,0),(1,0),(0,-1),(0,1)]
            for (dx, dy) in neighbors4 {
                let n = CellPosition(x: source.x + dx, y: source.y + dy)
                guard canVisit(n) else { continue }
                let nMat = material(n)
                if let nCombustion = nMat.properties.combustion,
                   !thermal(n).isBurning,
                   nCombustion.ignitionThreshold <= tState.heat {
                    action.thermalWrites.append((n, ThermalCellState(heat: tState.heat, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
                }
            }
        }

        // Burnout check: if incremented burnElapsed >= burnoutAge, turn to empty
        if let combustion = current.properties.combustion,
           tState.isBurning {
            // We need to check the incremented burnElapsed
            let incrementedBurnElapsed = tState.burnElapsed + 1
            if incrementedBurnElapsed >= combustion.burnoutAge {
                action.writes.append((source, .empty))
                action.moved.append(source)
                action.thermalWrites.append((source, .zero))
                return action
            }
        }

        // If not burning but heat >= ignitionThreshold, ignite
        if !tState.isBurning, let combustion = current.properties.combustion, tState.heat >= combustion.ignitionThreshold {
            action.thermalWrites.append((source, ThermalCellState(heat: tState.heat, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)))
        }

        // No movement (static) - FlammableStaticBehavior inherits from MaterialBehavior (acts=true, usesDirection=false)
        return action
    }
}
```

### MaterialOptics Entries for New Materials (match MaterialOptics.swift:67-75)

```swift
// MaterialOptics.init(_ penetrationDepth: Float?, _ transmission: SIMD3<Float>, refractiveIndex: Float = 1, reflectionTint: SIMD3<Float> = .zero)
// Transmission's largest channel MUST be exactly 1.0 (hue only; all dimming via depth)
// Opaque solids/powders use .one (SIMD3<Float>(1,1,1)) per existing pattern
// Penetration depth values match existing solids (mostly 1); permafrost/glass have transmission for ice-like/glass behavior
// These entries ALREADY EXIST in MaterialOptics.swift — verify they compile and test max(solidDepths) < min(liquidDepths) == 4

case .topsoil:      return MaterialOptics(1.5, .one)        // loose soil, like sand
case .sandstone:    return MaterialOptics(1, .one)          // sedimentary rock, like solid
case .denseRock:    return MaterialOptics(1, .one)          // hard rock, like solid
case .volcanicRock: return MaterialOptics(1, .one)          // lava-adjacent rock, like solid
case .permafrost:   return MaterialOptics(3, SIMD3(0.990, 0.996, 1.000))  // frozen ground, like ice (largest=1.0)
case .coal:         return MaterialOptics(1.5, .one)        // loose carbon, like ash/sand
case .wood:         return MaterialOptics(1.5, .one)        // fibrous solid, like corpse/bone
case .metal:        return MaterialOptics(1, .one)          // dense metal, like gold
case .glass:        return MaterialOptics(4, SIMD3(0.980, 0.990, 1.000))  // semi-transparent, refracts like water (largest=1.0)
```

## DATA FLOW

### Hardness Through Explosion

```
ExplosionConstants.blastAbsorptionPercent = 50
absorption = hardness * 50 / 100

// Tier comparison at blast power 100:
// topsoil(15): absorbed 7   → destroyed easily
// sandstone(70): absorbed 35 → moderate resistance
// denseRock(95): absorbed 47 → strong resistance
// volcanicRock(85): absorbed 42 → strong resistance
// metal(255): absorbed 127  → blocks most blasts
```

### Hardness Through Digging

```
Material.isDiggable(material, digPower:) checks hardness <= digPower

// Tier comparison at digPower 50:
// topsoil(15): diggable
// sandstone(70): NOT diggable
// denseRock(95): NOT diggable
// volcanicRock(85): NOT diggable
// metal(255): NOT diggable
```

### Corrodibility Through Acid

```
AcidBehavior.resolve checks corrodibility > 0 on cardinal neighbors
Dissolution rate: every 4th tick (source.x & 3 == 0), ONE corrodible neighbor per tick

// Acid affects (corrodibility=1): topsoil, sandstone, denseRock, volcanicRock, permafrost, coal, wood
// Acid ignores (corrodibility=0): metal, glass
```

**IMPORTANT:** Acid uses `corrodibility`, NOT `hardness`. The goal's mention of
"hardness-scaled dissolution rates" is implemented via binary corrodibility values, not
hardness-scaled timing. Hardness controls dig/blast; corrodibility controls acid.
This is a documented deviation from the brief's wording; the implementation follows
existing AcidBehavior patterns.

### MeltPoint Through Heat

```
IceBehavior.meltThreshold = 50 (ice melts when neighbor heat > 50)
PermafrostBehavior.meltThreshold = 30 (permafrost melts when 8-connected neighbor heat > 30)

// Permafrost melts EASIER than ice (30 < 50 = lower threshold = less stable).
// The brief's "harder than ice's 50" meant the numeric threshold is lower,
// not that it's more resistant. The spec follows the numeric assignment: 30.
// Note: Permafrost checks ALL 8 neighbors (diagonals included), ice checks 4-cardinal.
```

### Combustion Flow for Coal/Wood

```
FlammableBehavior.receiveHeat → heats() → checks ignitionThreshold
  coal: 80 (moderate ignition)
  wood: 120 (harder ignition)

FlammableBehavior.resolve (pitch, oil, blood, corpse — unchanged) → increments burnElapsed, checks burnout (burnElapsed >= combustion.burnoutAge), spreads fire via destinations-based spread (age >= 2 gate, single target)
  coal: burnoutAge 80 (long burn)
  wood: burnoutAge 100 (very long burn)

CoalBehavior.resolve / WoodBehavior.resolve:
  1. If burning: increment burnElapsed, spread to 4 cardinal neighbors if neighbor.combustion?.ignitionThreshold <= source.heat
  2. Burnout check: incremented burnElapsed >= combustion.burnoutAge (80/100) → turn to empty
  3. Self-ignition: if !burning && heat >= combustion.ignitionThreshold → set isBurning=true
  4. Movement: coal falls via MovingBehavior; wood stays static
```

## FILE IMPACT

### Existing Files to Review/Update (11 behavior files + 1 scenario — all ALREADY IMPLEMENTED)

| File | Status | Notes |
|------|--------|-------|
| Sources/SimulationCore/Materials/TopsoilBehavior.swift | ✅ Exists | Powder behavior, displaces water/oil (density 40 < water 60) |
| Sources/SimulationCore/Materials/SandstoneBehavior.swift | ✅ Exists | Static inert |
| Sources/SimulationCore/Materials/DenseRockBehavior.swift | ✅ Exists | Static inert |
| Sources/SimulationCore/Materials/VolcanicRockBehavior.swift | ✅ Exists | Static inert |
| Sources/SimulationCore/Materials/PermafrostBehavior.swift | ✅ Exists | Falls; meltPoint=30, 8-connected neighbors, thermal carry mirrors IceBehavior |
| Sources/SimulationCore/Materials/CoalBehavior.swift | ✅ Exists | FlammableMovingBehavior, combustion ignition=80 burnout=80 |
| Sources/SimulationCore/Materials/WoodBehavior.swift | ✅ Exists | FlammableStaticBehavior, combustion ignition=120 burnout=100 |
| Sources/SimulationCore/Materials/MetalBehavior.swift | ✅ Exists | Static inert |
| Sources/SimulationCore/Materials/GlassBehavior.swift | ✅ Exists | Static inert |
| Sources/SimulationCore/Materials/FlammableMovingBehavior.swift | ✅ Exists | MovingBehavior base for powder flammables |
| Sources/SimulationCore/Materials/FlammableStaticBehavior.swift | ✅ Exists | MaterialBehavior base for static flammables |
| Sources/SandboxScenarios/Scenarios/MaterialTerrainTiersScenario.swift | ✅ Exists | Showcase scenario (id: "material-terrain-tiers") |

### Modified Files (16 files — exhaustive switch sites + catalogs)

| File | Changes |
|------|---------|
| Sources/SimulationCore/Materials/Material.swift | ✅ 9 cases already added (topsoil=21...glass=29) |
| Sources/SimulationCore/Materials/MaterialStepper.swift | ✅ 9 cases already added |
| Sources/SimulationCore/Materials/MaterialCatalog.swift | ✅ 9 rows already added with properties |
| Sources/SimulationCore/Materials/MaterialBehavior.swift | ✅ 9 static `let` behavior instances already added |
| Sources/SimulationCore/Materials/MaterialOptics.swift | ✅ 9 cases already in `of()` with implemented values |
| Sources/SimulationCore/World/CaveBiomeConfig.swift | ✅ 9 densities already in bands |
| Sources/SimulationCore/World/CaveWorldGenerator.swift | ✅ Placement functions already implemented |
| Sources/GamePresentation/FixturePixels.swift | ✅ 9 palettes, materialColor, cellColor, palettePointers, coal/wood emissiveLight, isShimmerMaterial[.glass]=true |
| Sources/GamePresentation/WandCasting.swift | ✅ 9 wandName cases |
| Sources/GamePresentation/HUDAccessibility.swift | ✅ 9 materialName cases |
| Sources/SandboxScenarios/SandboxCatalog.swift | ✅ materialTerrainTiers scenario in `all` |
| Sources/SimulationCore/SaveCodec.swift | ✅ BeaconRun codec handles 21-29 (digestVersion=20, rulesVersion=25) |
| Tests/SimulationCoreTests/MaterialCatalogTests.swift | ✅ Already updated: count 30, rows.count 30 |
| Tests/SimulationCoreTests/MaterialExpansionTests.swift | ⚠️ Line 27: `XCTAssertEqual(Material.allCases.count, 30)` already correct (testMaterialIdentifiers at line 7 also has 30 at line 27) |
| Tests/SimulationCoreTests/CaveWorldGenTests.swift | ⚠️ testNonFittingRegression checksums (lines 756-757) must be updated after any worldgen change |
| Tests/GamePresentationTests/LightingTests.swift | ✅ Solids array already includes all 9 materials (topsoil in liquids per test categorization) |

## PALETTE COLORS (match FixturePixels.swift:69-95)

9 new 4-color palettes (ABGR format, 4 variants per material for hash-based variety):

```swift
// topsoil: rich brown
static let topsoilPalette: [UInt32] = [0xff4a3d2e, 0xff554433, 0xff3f3327, 0xff483a2a]

// sandstone: warm tan
static let sandstonePalette: [UInt32] = [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8]

// denseRock: dark basalt
static let denseRockPalette: [UInt32] = [0xff334455, 0xff3d4e5f, 0xff2a3a4a, 0xff314152]

// volcanicRock: dark red-brown
static let volcanicRockPalette: [UInt32] = [0xff4a3355, 0xff553d66, 0xff3d2e4a, 0xff483858]

// permafrost: pale blue-white
static let permafrostPalette: [UInt32] = [0xffcceeff, 0xffd5f2ff, 0xffc2e6f0, 0xffcceeff]

// coal: dark charcoal
static let coalPalette: [UInt32] = [0xff1a1a1a, 0xff222222, 0xff141414, 0xff1c1c1c]

// wood: warm brown
static let woodPalette: [UInt32] = [0xff4a3322, 0xff554433, 0xff3d2a1e, 0xff443328]

// metal: silver
static let metalPalette: [UInt32] = [0xff88aacc, 0xff99bbdd, 0xff7a9bb8, 0xff82a4c8]

// glass: translucent cyan
static let glassPalette: [UInt32] = [0xffeeffff, 0xfff5ffff, 0xffe6ffff, 0xffeeffff]
```

**Note:** NO coalBurningPalette or woodBurningPalette exist. `cellColor` does NOT switch palettes for burning coal/wood — they always use their base palettes. Only pitch and oil have burning palettes (pitchBurningPalette, oilBurningPalette). Burning coal/wood emit light via `emissiveLight` but render with their normal palettes.

## WAND NAMES

```swift
case .topsoil: return "Topsoil"
case .sandstone: return "Sandstone"
case .denseRock: return "Dense rock"
case .volcanicRock: return "Volcanic rock"
case .permafrost: return "Permafrost"
case .coal: return "Coal"
case .wood: return "Wood"
case .metal: return "Metal"
case .glass: return "Glass"
```

## ACCESSIBILITY NAMES

```swift
case .topsoil: return "Topsoil"
case .sandstone: return "Sandstone"
case .denseRock: return "Dense Rock"
case .volcanicRock: return "Volcanic Rock"
case .permafrost: return "Permafrost"
case .coal: return "Coal"
case .wood: return "Wood"
case .metal: return "Metal"
case .glass: return "Glass"
```

## EMISSIVE LIGHT (match FixturePixels.swift:190-193)

Coal and wood emit light when burning (same color as fire):

```swift
case .coal where isBurning:
    return (1.00, 0.45, 0.10, 0.08, 8)
case .wood where isBurning:
    return (1.00, 0.45, 0.10, 0.08, 8)
```

## SHIMMER (match FixturePixels.swift:156, 321)

Glass shimmers: `isShimmerMaterial[.glass] = true` (line 156).
All other 8 new materials: `isShimmerMaterial = false` (solids/powders don't shimmer).
**Coal and wood do NOT shimmer when burning** — the shimmer condition at line 321 only includes `.pitch || material == .oil`. Burning pitch/oil shimmer; burning coal/wood do not.

## CELL COLOR SWITCH ADDITIONS

```swift
case .topsoil: return topsoilPalette[paletteIdx]
case .sandstone: return sandstonePalette[paletteIdx]
case .denseRock: return denseRockPalette[paletteIdx]
case .volcanicRock: return volcanicRockPalette[paletteIdx]
case .permafrost: return permafrostPalette[paletteIdx]
case .coal: return coalPalette[paletteIdx]           // NO isBurning switch
case .wood: return woodPalette[paletteIdx]           // NO isBurning switch
case .metal: return metalPalette[paletteIdx]
case .glass: return glassPalette[paletteIdx]
```

## MATERIAL COLOR SWITCH ADDITIONS (match FixturePixels.swift:226-234)

```swift
case .topsoil:       return 0xff2e3d4a  // RGB (74, 61, 46)
case .sandstone:     return 0xffcca888  // RGB (136, 168, 204)
case .denseRock:     return 0xff554433  // RGB (51, 68, 85)
case .volcanicRock:  return 0xff55334a  // RGB (74, 51, 85)
case .permafrost:    return 0xfffeeecc  // RGB (204, 238, 255)
case .coal:          return 0xff1a1a1a  // RGB (26, 26, 26)
case .wood:          return 0xff22334a  // RGB (74, 51, 34)
case .metal:         return 0xffcca888  // RGB (136, 168, 204)
case .glass:         return 0xffffffee  // RGB (238, 255, 255)
```

## WORLDGEN PLACEMENT (match CaveBiomeConfig.swift:45-112)

Each new tier material is placed through the existing `CaveBiomeBand` density schema.
No new biome configs are added. Specific band assignments:

### CaveBiomeConfig.defaultForHeight — densities for new tiers (match actual implementation)

```swift
// CaveBiomeDensity.init(multiplier: Double, maxPlacements: Int? = nil, edgeMargin: Int = 0)
// Existing bands get new tier entries; each tier appears in at least one band

// Deep band (near bottom):
.denseRock:    CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
.volcanicRock: CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
.metal:        CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
.glass:        CaveBiomeDensity(multiplier: 0.3, maxPlacements: nil, edgeMargin: 1),

// Underground band (mid-depth):
.sandstone:    CaveBiomeDensity(multiplier: 2.0, maxPlacements: nil, edgeMargin: 1),
.coal:         CaveBiomeDensity(multiplier: 0.6, maxPlacements: nil, edgeMargin: 1),

// Surface band (near surface):
.topsoil:      CaveBiomeDensity(multiplier: 2.5, maxPlacements: nil, edgeMargin: 1),
.permafrost:   CaveBiomeDensity(multiplier: 0.8, maxPlacements: nil, edgeMargin: 1),
.wood:         CaveBiomeDensity(multiplier: 0.5, maxPlacements: nil, edgeMargin: 1),
```

All have `maxPlacements: nil` (unlimited within band quota) and `edgeMargin: 1`.
The `effectiveMultiplier` function in `CaveWorldGenerator.swift` scales these by band context.
Worldgen placement functions (`placeTopsoil`, `placeSandstone`, etc.) already exist in `CaveWorldGenerator.swift:1489-2035` and use `effectiveMultiplier(for:material:context:)` + `budget.hasQuota/consumeQuota/record`.

## UPDATED MATERIALCATALOGTESTS

### Count Updates (already correct in MaterialCatalogTests.swift:136-137)

```swift
XCTAssertEqual(Material.allCases.count, 30)
XCTAssertEqual(Self.rows.count, 30)
```

### New Rows (append to rows array) — match MaterialCatalogTests.swift rows

```swift
Row(material: .topsoil, rawValue: 21, stepper: .topsoil, phase: .powder, hardness: 15, combustion: nil,
    corrodibility: 1, blastFire: 20, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "B", assetName: "topsoil", acts: true, usesDirection: true),
Row(material: .sandstone, rawValue: 22, stepper: .sandstone, phase: .static, hardness: 70, combustion: nil,
    corrodibility: 1, blastFire: 10, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "B", assetName: "sandstone", acts: false, usesDirection: false),
Row(material: .denseRock, rawValue: 23, stepper: .denseRock, phase: .static, hardness: 95, combustion: nil,
    corrodibility: 1, blastFire: 5, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "B", assetName: "denseRock", acts: false, usesDirection: false),
Row(material: .volcanicRock, rawValue: 24, stepper: .volcanicRock, phase: .static, hardness: 85, combustion: nil,
    corrodibility: 1, blastFire: 10, blastSteam: 20, meltPoint: nil, condensationPoint: nil,
    tags: "B", assetName: "volcanicRock", acts: false, usesDirection: false),
Row(material: .permafrost, rawValue: 25, stepper: .permafrost, phase: .static, hardness: 30, combustion: nil,
    corrodibility: 1, blastFire: 10, blastSteam: 40, meltPoint: 30, condensationPoint: nil,
    tags: "B", assetName: "permafrost", acts: true, usesDirection: true),
Row(material: .coal, rawValue: 26, stepper: .coal, phase: .powder, hardness: 20,
    combustion: (ignition: 80, burnout: 80),
    corrodibility: 1, blastFire: 20, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "ABC", assetName: "coal", acts: true, usesDirection: true),
Row(material: .wood, rawValue: 27, stepper: .wood, phase: .static, hardness: 35,
    combustion: (ignition: 120, burnout: 100),
    corrodibility: 1, blastFire: 30, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "ABC", assetName: "wood", acts: true, usesDirection: false),
Row(material: .metal, rawValue: 28, stepper: .metal, phase: .static, hardness: 255, combustion: nil,
    corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "B", assetName: "metal", acts: false, usesDirection: false),
Row(material: .glass, rawValue: 29, stepper: .glass, phase: .static, hardness: 200, combustion: nil,
    corrodibility: 0, blastFire: 0, blastSteam: 0, meltPoint: nil, condensationPoint: nil,
    tags: "B", assetName: "glass", acts: false, usesDirection: false),
```

### Updated rawValueNames Dict (match MaterialCatalogTests.swift:131-132)

```swift
21: "topsoil", 22: "sandstone", 23: "denseRock", 24: "volcanicRock", 25: "permafrost",
26: "coal", 27: "wood", 28: "metal", 29: "glass",
```

### Updated flammable Set (match MaterialCatalogTests.swift:156)

```swift
let flammable = Material.allCases.filter { $0.properties.combustion != nil }
XCTAssertEqual(flammable, [.pitch, .oil, .blood, .corpse, .coal, .wood])
```

### Updated corrodible Set (match actual corrodibility values)

```swift
let corrodible = Material.allCases.filter { $0.properties.corrodibility > 0 }
XCTAssertEqual(corrodible, [.solid, .sand, .corpse, .topsoil, .sandstone, .denseRock, .volcanicRock, .permafrost, .coal, .wood])
```

### Updated Shared-Stepper Test

```swift
// Each new material has its OWN stepper (no sharing)
// The testSharedSteppersMatchTheirHomeRow test verifies each stepper's home row matches
// New assertion: all new materials have unique steppers
let newMaterials: [Material] = [.topsoil, .sandstone, .denseRock, .volcanicRock,
                                 .permafrost, .coal, .wood, .metal, .glass]
let newSteppers = newMaterials.map { $0.properties.stepper }
XCTAssertEqual(Set(newSteppers).count, 9, "All 9 new materials must have unique steppers")
```

### Permafrost Melt Threshold Test

```swift
XCTAssertEqual(PermafrostBehavior.meltThreshold, 30)
XCTAssertLessThan(PermafrostBehavior.meltThreshold, IceBehavior.meltThreshold)
```

## UPDATED MATERIALEXPANSIONTESTS

### Line 27 Count Update (ALREADY CORRECT)

```swift
// Line 27: already has 30
XCTAssertEqual(Material.allCases.count, 30)
```

### Extend existing testSaveRoundTripNewMaterial to cover a new material (coal)

```swift
// SaveCodec API: SaveCodec().encode(_ run: BeaconRun) throws -> [UInt8]
// SaveCodec().decode(_ bytes: [UInt8]) throws -> BeaconRun
// BeaconRun.init(seed: UInt64 = 42) throws  (public)
// BeaconRun has internal 15-parameter restoring init accessible within SimulationCoreTests module:
// init(seed: UInt64, course: BeaconCourse, simulation: Simulation,
//      character: FixtureCharacter, collected: [Bool], outcome: BeaconRun.Outcome,
//      facing: Int, pulseCooldown: Int, pulseFlash: [CellPosition],
//      pulseFlashRemaining: Int, health: Int, damageCooldown: Int,
//      lastDamageSource: BeaconRun.DamageSource?, ventCooling: Int, warden: ChimeWarden)
// Simulation.set(_ material: Material, at: CellPosition, thermal: ThermalCellState = .zero)
// Simulation.material(at:) -> Material

func testSaveRoundTripNewMaterial() throws {
    let codec = SaveCodec()
    var sim = Simulation(seed: 1)  // default worldRect = 16x16 chunks
    // Place coal at (0,0) with burning thermal state
    sim.set(.coal, at: CellPosition(x: 0, y: 0), thermal: ThermalCellState(heat: 100, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0))
    // Use internal BeaconRun initializer (accessible in SimulationCoreTests module)
    let run = BeaconRun(
        seed: 1,
        course: BeaconCourse(seed: 1),
        simulation: sim,
        character: FixtureCharacter(),
        collected: [false, false],
        outcome: .playing,
        facing: 1,
        pulseCooldown: 0,
        pulseFlash: [],
        pulseFlashRemaining: 0,
        health: 3,
        damageCooldown: 0,
        lastDamageSource: nil,
        ventCooling: 0,
        warden: ChimeWarden(position: BeaconCourse(seed: 1).patrolSpawn)
    )
    let encoded = try codec.encode(run)
    let decoded = try codec.decode(encoded)
    XCTAssertEqual(decoded.simulation.material(at: CellPosition(x: 0, y: 0)), .coal)
}
```

## TESTNONFITTINGREGRESSION CHECKSUM UPDATE

The two SHA-256 checksums in `CaveWorldGenTests.testNonFittingRegression` MUST be updated
after implementation with worldgen placement. The new materials change world generation
output because:

1. CaveBiomeConfig now places new tier materials in biome bands
2. CaveWorldGenerator places them via individual placement passes
3. Material raw values 21-29 now exist and appear in generated worlds

**Action:** Run the test, capture the new checksums for seeds 1 and 2, replace the constants:

```swift
// OLD values (pre-material-terrain-tiers):
XCTAssertEqual(checksum1, "427253705dccd08e346951b3ccc8fce5445ef25a20fdf325fb36d6c1e6def25e")
XCTAssertEqual(checksum2, "200552976f787a50acf8e3b870300646cbc5babd5778e4d2ae9229dc65220c10")

// NEW values: replace with measured output after implementation
// XCTAssertEqual(checksum1, "<new-sha256-for-seed-1>")
// XCTAssertEqual(checksum2, "<new-sha256-for-seed-2>")
```

**Recording command:**
```bash
python3 scripts/run-unit-tests.py --filter SimulationCoreTests.CaveWorldGenTests.testNonFittingRegression 2>&1 | grep -E "checksum1|checksum2"
```

## SOLID FALLBACK

`Material.solid` (ID 1) remains as the legacy rock material. Existing worldgen call sites
that reference `.solid` continue to work unchanged. New worldgen code should use the
appropriate tier material. The migration path:

- **Legacy:** `.solid` at hardness 90 — still valid, still diggable at digPower 90+
- **New worldgen:** Use tier materials placed via `CaveBiomeBand` density schema
- **No breaking change:** Old saves with `.solid` decode and simulate correctly

## SAVE/REPLAY COMPATIBILITY

- **Old saves (IDs 0-20):** Decode and simulate correctly. No migration needed.
- **New saves (IDs 0-29):** Include new materials. Cannot be loaded by pre-change builds.
- **Replay compatibility:** Old replays without new materials replay identically. Replays
  containing new materials require this change.
- **SaveCodec:** No format change needed; material raw values are UInt8, range 0-255.
- **isValidMotion:** Default covers all materials; no change needed.

## RISKS

1. **Performance:** 9 new materials increase `Material.allCases` iteration cost in
   `PhasedChunkTable` (bit arrays sized by allCases.count). Impact: +9 entries in
   O(30) loops, negligible.

2. **Palette memory:** 9 new palette arrays × 4 colors × 4 bytes = 144 bytes. Negligible.

3. **Switch exhaustiveness:** Swift compiler enforces exhaustive switches. Missing a case
   is a compile error, not a runtime bug.

4. **Worldgen checksums:** testNonFittingRegression will fail until checksums are updated.
   This is expected and documented above.

5. **Density sinking:** New powder materials (topsoil, coal) must have correct density
   ordering for liquid displacement. Verified by testDensityOrdersSinkingPairs.

6. **Flammable behavior:** Coal/wood burning introduces new fire spread paths. The
   FlammableBehavior base class handles this correctly (same as pitch/oil/blood/corpse).

7. **Permafrost melt:** PermafrostBehavior.meltThreshold (30) is lower than ice (50),
   meaning permafrost melts more easily. This is intentional per blocker resolution.
   Permafrost checks 8-connected neighbors (including diagonals), ice checks 4-cardinal.

## VERIFICATION

### Build

```bash
swift build --target SimulationCore
```

### Focused Tests

```bash
# Material catalog validation
python3 scripts/run-unit-tests.py --filter SimulationCoreTests.MaterialCatalogTests

# Material expansion tests (count + save round-trip)
python3 scripts/run-unit-tests.py --filter SimulationCoreTests.MaterialExpansionTests

# World generation determinism (will fail until checksums updated)
python3 scripts/run-unit-tests.py --filter SimulationCoreTests.CaveWorldGenTests.testNonFittingRegression

# Lighting tests (passes — solids array already correct)
python3 scripts/run-unit-tests.py --filter GamePresentationTests.LightingTests

# Full default tier
python3 scripts/run-unit-tests.py
```

### Expected Outputs

- MaterialCatalogTests: All assertions pass with 30 materials
- MaterialExpansionTests: All assertions pass with 30 materials + save round-trip
- CaveWorldGenTests.testNonFittingRegression: PASSES after checksum update
- LightingTests.testLiquidsAttenuateLessThanSolidsGasesDoNotDim: PASSES (solids array already correct)
- All existing tests: PASS (no regressions)
- Build: Zero warnings (warnings are errors)

### New Test Coverage (compilable implementations using real APIs)

**Test file placement:** Material behavior tests go in `Tests/SimulationCoreTests/MaterialExpansionTests.swift`. Visual tests go in `Tests/GamePresentationTests/FixturePixelsTests.swift` (has `@testable import GamePresentation`). Run with:
```bash
python3 scripts/run-unit-tests.py --filter SimulationCoreTests.MaterialExpansionTests
python3 scripts/run-unit-tests.py --filter GamePresentationTests.FixturePixelsTests
```

```swift
func testNewMaterialCount() {
    XCTAssertEqual(Material.allCases.count, 30)
}

func testNewSteppersAreUnique() {
    let newMaterials: [Material] = [.topsoil, .sandstone, .denseRock, .volcanicRock,
                                     .permafrost, .coal, .wood, .metal, .glass]
    let steppers = newMaterials.map { $0.properties.stepper }
    XCTAssertEqual(Set(steppers).count, 9)
}

func testCoalAndWoodAreFlammable() {
    XCTAssertTrue(Material.coal.properties.isFlammable)
    XCTAssertTrue(Material.wood.properties.isFlammable)
    XCTAssertTrue(MaterialContact.canBurn(.coal))
    XCTAssertTrue(MaterialContact.canBurn(.wood))
}

func testPermafrostMeltsBelowIceThreshold() {
    XCTAssertEqual(PermafrostBehavior.meltThreshold, 30)
    XCTAssertLessThan(PermafrostBehavior.meltThreshold, IceBehavior.meltThreshold)
}

func testHardnessTiersOrder() {
    XCTAssertLessThan(Material.glass.hardness, Material.topsoil.hardness)
    XCTAssertLessThan(Material.topsoil.hardness, Material.sandstone.hardness)
    XCTAssertLessThan(Material.sandstone.hardness, Material.volcanicRock.hardness)
    XCTAssertLessThan(Material.volcanicRock.hardness, Material.denseRock.hardness)
    XCTAssertLessThan(Material.denseRock.hardness, Material.metal.hardness)
}

func testAcidCorrodesNewTiers() {
    let corrodible = Material.allCases.filter { $0.properties.corrodibility > 0 }
    XCTAssertTrue(corrodible.contains(.topsoil))
    XCTAssertTrue(corrodible.contains(.sandstone))
    XCTAssertTrue(corrodible.contains(.denseRock))
    XCTAssertTrue(corrodible.contains(.volcanicRock))
    XCTAssertTrue(corrodible.contains(.permafrost))
    XCTAssertTrue(corrodible.contains(.coal))
    XCTAssertTrue(corrodible.contains(.wood))
    XCTAssertFalse(corrodible.contains(.metal))
    XCTAssertFalse(corrodible.contains(.glass))
}

// Permafrost carry-heat test using real Simulation API
func testPermafrostCarriesHeatWhenFalling() throws {
    var sim = Simulation(seed: 1)  // default 16x16 chunk worldRect
    let pos = CellPosition(x: 16, y: 16)
    sim.set(.permafrost, at: pos, thermal: ThermalCellState(heat: 100, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0))
    // Advance one tick (permafrost falls)
    try sim.advance()
    // Find where permafrost moved
    let dest = (0..<32).compactMap { y -> CellPosition? in
        sim.material(at: CellPosition(x: 16, y: y)) == .permafrost ? CellPosition(x: 16, y: y) : nil
    }.first!
    XCTAssertEqual(try sim.thermalState(at: dest).heat, 100)
}

// Permafrost melt test using real Simulation API (8-connected neighbors)
func testPermafrostMeltsToWaterWhenNeighborHot() throws {
    var sim = Simulation(seed: 1)
    let pos = CellPosition(x: 16, y: 16)
    sim.set(.permafrost, at: pos)
    sim.set(.fire, at: CellPosition(x: 17, y: 16))  // 8-connected neighbor heat > 30
    try sim.advance()
    XCTAssertEqual(sim.material(at: pos), .water)
}

// Coal ignition and burnout test - uses sim.enqueue + setThermalState (match existing tests)
func testCoalIgnitesAndBurnsOut() throws {
    var sim = Simulation(seed: 1)
    try sim.enqueue(.init(tick: 1, position: CellPosition(x: 16, y: 16), material: .coal))
    try sim.setThermalState(ThermalCellState(heat: 80, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 16, y: 16))
    try sim.advance()  // First tick: should ignite
    XCTAssertTrue(try sim.thermalState(at: CellPosition(x: 16, y: 16)).isBurning)
    // Advance to burnout (80 ticks)
    for _ in 0..<80 { try sim.advance() }
    XCTAssertEqual(sim.material(at: CellPosition(x: 16, y: 16)), .empty)
}

// Wood ignition and burnout test
func testWoodIgnitesAndBurnsOut() throws {
    var sim = Simulation(seed: 1)
    try sim.enqueue(.init(tick: 1, position: CellPosition(x: 16, y: 16), material: .wood))
    try sim.setThermalState(ThermalCellState(heat: 120, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 16, y: 16))
    try sim.advance()  // First tick: should ignite
    XCTAssertTrue(try sim.thermalState(at: CellPosition(x: 16, y: 16)).isBurning)
    // Advance to burnout (100 ticks)
    for _ in 0..<100 { try sim.advance() }
    XCTAssertEqual(sim.material(at: CellPosition(x: 16, y: 16)), .empty)
}

// Topsoil displacement test
func testTopsoilDisplacesWaterAndOil() throws {
    var sim = Simulation(seed: 1)
    try sim.enqueue(.init(tick: 1, position: CellPosition(x: 16, y: 1), material: .topsoil))
    try sim.enqueue(.init(tick: 1, position: CellPosition(x: 16, y: 0), material: .water))
    try sim.advance()
    XCTAssertEqual(sim.material(at: CellPosition(x: 16, y: 0)), .topsoil)
    XCTAssertEqual(sim.material(at: CellPosition(x: 16, y: 1)), .water)
}

// Coal/wood burning visuals test using FixturePixels cellColor directly (deterministic, hash-derived palette index)
// Note: coal/wood do NOT have burning palettes — they use base palettes always.
// emissiveLight provides the burning light, but cellColor does not switch palettes.
func testCoalAndWoodBurningVisuals() throws {
    // Test coal color via cellColor (tick 4: no shimmer offset since 4 % 8 = 4 >= 4)
    let coalColor = FixturePixels.cellColor(
        material: .coal,
        isBurning: true,  // isBurning ignored for coal palette selection
        worldX: 0,
        worldY: 0,
        tick: 4
    )
    let paletteIdx = FixturePixels.paletteHash(0, 0, .coal) & 3
    // Coal uses base palette even when burning (no coalBurningPalette exists)
    XCTAssertEqual(coalColor, FixturePixels.coalPalette[paletteIdx])

    // Test wood color via cellColor (tick 4)
    let woodColor = FixturePixels.cellColor(
        material: .wood,
        isBurning: true,  // isBurning ignored for wood palette selection
        worldX: 0,
        worldY: 0,
        tick: 4
    )
    let woodPaletteIdx = FixturePixels.paletteHash(0, 0, .wood) & 3
    // Wood uses base palette even when burning (no woodBurningPalette exists)
    XCTAssertEqual(woodColor, FixturePixels.woodPalette[woodPaletteIdx])

    // Test non-burning colors (tick 4)
    let coalColorCold = FixturePixels.cellColor(
        material: .coal,
        isBurning: false,
        worldX: 0,
        worldY: 0,
        tick: 4
    )
    XCTAssertEqual(coalColorCold, FixturePixels.coalPalette[paletteIdx])

    let woodColorCold = FixturePixels.cellColor(
        material: .wood,
        isBurning: false,
        worldX: 0,
        worldY: 0,
        tick: 4
    )
    XCTAssertEqual(woodColorCold, FixturePixels.woodPalette[woodPaletteIdx])
}

// Also test via rasterizeChunk for integration
func testCoalBurningViaRasterizeChunk() throws {
    let chunk = ChunkSnapshot(
        position: ChunkPosition(x: 0, y: 0),
        cells: [.coal],  // single cell coal at local (0,0)
        thermalStates: [ThermalCellState(heat: 100, isBurning: true, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0)]
    )
    let pixels = FixturePixels.rasterizeChunk(chunk: chunk, frame: 4)
    // Chunk is 64x64, cell at index 0 (localX=0, localY=0) maps to pixel row 63 (top-to-bottom)
    // pixel index = (63 * 64 + 0) * 4 = 16128 (RGBA)
    let pixelStart = 16128
    let r = pixels[pixelStart]
    let g = pixels[pixelStart + 1]
    let b = pixels[pixelStart + 2]
    let a = pixels[pixelStart + 3]
    XCTAssertEqual(a, 255)  // fully opaque
    let paletteIdx = FixturePixels.paletteHash(0, 0, .coal) & 3
    let expectedColor = FixturePixels.coalPalette[paletteIdx]  // base palette, not burning
    let expectedR = UInt8(expectedColor & 0xFF)
    let expectedG = UInt8((expectedColor >> 8) & 0xFF)
    let expectedB = UInt8((expectedColor >> 16) & 0xFF)
    XCTAssertEqual(r, expectedR)
    XCTAssertEqual(g, expectedG)
    XCTAssertEqual(b, expectedB)
}

// MaterialOptics coverage compile-time test
func testMaterialOpticsAllCasesCovered() {
    for m in Material.allCases { _ = MaterialOptics.of(m) }
}

// Self-ignition test: cold coal/wood with heat >= ignitionThreshold ignites on next resolve
func testCoalSelfIgnitesFromHeat() throws {
    var sim = Simulation(seed: 1)
    try sim.enqueue(.init(tick: 1, position: CellPosition(x: 16, y: 16), material: .coal))
    try sim.setThermalState(ThermalCellState(heat: 100, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 16, y: 16))
    try sim.advance()  // First tick: should ignite
    XCTAssertTrue(try sim.thermalState(at: CellPosition(x: 16, y: 16)).isBurning)
    // Advance to burnout
    for _ in 0..<90 { try sim.advance() }
    XCTAssertEqual(sim.material(at: CellPosition(x: 16, y: 16)), .empty)
}

func testWoodSelfIgnitesFromHeat() throws {
    var sim = Simulation(seed: 1)
    try sim.enqueue(.init(tick: 1, position: CellPosition(x: 16, y: 16), material: .wood))
    try sim.setThermalState(ThermalCellState(heat: 150, isBurning: false, burnElapsed: 0, fireElapsed: 0, steamDragPhase: 0), at: CellPosition(x: 16, y: 16))
    try sim.advance()  // First tick: should ignite
    XCTAssertTrue(try sim.thermalState(at: CellPosition(x: 16, y: 16)).isBurning)
    // Advance to burnout
    for _ in 0..<110 { try sim.advance() }
    XCTAssertEqual(sim.material(at: CellPosition(x: 16, y: 16)), .empty)
}

// Acid dissolution test for new tiers (integration) — matches real AcidBehavior: dissolves ONE cardinal corrodible neighbor per tick (candidates order: left, right, up, down), removes acid cell itself
func testAcidDissolvesNewCorrodibleTiers() throws {
    var sim = Simulation(seed: 1)
    let acidPos = CellPosition(x: 8, y: 8)
    sim.set(.acid, at: acidPos)
    // Place corrodible materials in cardinal directions (AcidBehavior order: up, left, right, down)
    // candidates[0] = up (permafrost at 8,7) — this is dissolved first
    sim.set(.permafrost, at: CellPosition(x: 8, y: 7)) // up — FIRST candidate
    sim.set(.topsoil,   at: CellPosition(x: 7, y: 8))  // left
    sim.set(.sandstone, at: CellPosition(x: 9, y: 8))  // right
    sim.set(.coal,      at: CellPosition(x: 8, y: 9))  // down
    // Non-corrodible (not affected)
    sim.set(.denseRock,  at: CellPosition(x: 7, y: 9))
    sim.set(.volcanicRock, at: CellPosition(x: 9, y: 7))
    sim.set(.metal,     at: CellPosition(x: 9, y: 9))
    
    // Advance until acid ticks (every 4th tick where source.x & 3 == 0)
    for tick in 1...20 { try sim.advance() }
    
    // Acid dissolves first corrodible cardinal neighbor (UP = permafrost at y=7) AND acid cell itself
    XCTAssertEqual(sim.material(at: CellPosition(x: 8, y: 7)), .empty)  // permafrost dissolved (up)
    XCTAssertEqual(sim.material(at: CellPosition(x: 8, y: 8)), .empty)  // acid removed
    // Other corrodible neighbors NOT dissolved this tick (only one per tick)
    XCTAssertEqual(sim.material(at: CellPosition(x: 7, y: 8)), .topsoil)      // left
    XCTAssertEqual(sim.material(at: CellPosition(x: 9, y: 8)), .sandstone)    // right
    XCTAssertEqual(sim.material(at: CellPosition(x: 8, y: 9)), .coal)         // down
    // Non-corrodible remain
    XCTAssertEqual(sim.material(at: CellPosition(x: 7, y: 9)), .denseRock)
    XCTAssertEqual(sim.material(at: CellPosition(x: 9, y: 7)), .volcanicRock)
    XCTAssertEqual(sim.material(at: CellPosition(x: 9, y: 9)), .metal)
}
```

## SHOWCASE SCENARIO (real API)

**File:** `Sources/SandboxScenarios/Scenarios/MaterialTerrainTiersScenario.swift`

```swift
import Foundation
import SimulationCore

extension SandboxScenario {
    static let materialTerrainTiers = SandboxScenario(
        id: "material-terrain-tiers",
        title: "Material Terrain Tiers",
        summary: "Shows all 9 new terrain materials with melt/burn interactions",
        durationTicks: 3000,
        durationRationale: "Permafrost melt (8-connected neighbor heat check), coal/wood ignition and burnout (80/100 ticks), and tier stability visible within ~2000 ticks; 3000 provides margin.",
        worldWidth: 160,
        worldHeight: 200,
        seed: 0xCAFEBABE,
        layout: SandboxLayout(
            player: SandboxPlayerState(position: CellPosition(x: 80, y: 10), inventory: []),
            shapes: [
                // Vertical column showing all 9 tiers from top to bottom
                // Each tier 10 cells tall, spaced by 2 cells of air
                // Build using SandboxShape(material, SandboxRect(x:y:width:height:))
                SandboxShape(.topsoil,    SandboxRect(x: 75, y: 20,  width: 10, height: 10)),
                SandboxShape(.sandstone,  SandboxRect(x: 75, y: 32,  width: 10, height: 10)),
                SandboxShape(.denseRock,  SandboxRect(x: 75, y: 44,  width: 10, height: 10)),
                SandboxShape(.volcanicRock, SandboxRect(x: 75, y: 56, width: 10, height: 10)),
                SandboxShape(.permafrost, SandboxRect(x: 75, y: 68,  width: 10, height: 10)),
                SandboxShape(.coal,       SandboxRect(x: 75, y: 80,  width: 10, height: 10)),
                SandboxShape(.wood,       SandboxRect(x: 75, y: 92,  width: 10, height: 10)),
                SandboxShape(.metal,      SandboxRect(x: 75, y: 104, width: 10, height: 10)),
                SandboxShape(.glass,      SandboxRect(x: 75, y: 116, width: 10, height: 10)),
                // Heat sources to demonstrate permafrost melt + coal/wood ignition
                SandboxShape(.fire,       SandboxRect(x: 55, y: 68,  width: 5,  height: 10)),  // left of permafrost
                SandboxShape(.lava,       SandboxRect(x: 55, y: 80,  width: 5,  height: 10)),  // left of coal
                SandboxShape(.fire,       SandboxRect(x: 55, y: 92,  width: 5,  height: 10)),  // left of wood
            ]
        )
    )
}
```

**Render command:**
```bash
.build/release/CaptureComparison --scenario material-terrain-tiers --out .goal/showcase/material-terrain-tiers.mp4
```

## DISSOLUTION CLARIFICATION

The goal text mentions "acid corrodes tiers at hardness-scaled rates." The implementation
uses `corrodibility` (not `hardness`) for acid dissolution, consistent with the existing
AcidBehavior. Hardness-scaled dissolution is **out of scope** for this change. The
corrodibility values (0 or 1) provide binary acid resistance, matching the existing
pattern where `.solid`, `.sand`, and `.corpse` have corrodibility=1.

**ACCEPTANCE CRITERION DEVIATION:** The goal's "acid corrodes tiers at hardness-scaled rates"
is NOT implemented; binary corrodibility is used instead. This requires PO sign-off to accept
the deviation, or the goal acceptance criterion must be clarified. The implementation follows
existing AcidBehavior patterns.

If hardness-scaled dissolution rates are needed later, that would require modifying
AcidBehavior.resolve to compute dissolution probability from the target material's hardness,
which is a separate feature.

## PO BLOCKER RESOLUTION RECORD

| Blocker | Resolution |
|---------|------------|
| MeltPoint 30 vs 50 | Permafrost uses 30 (melts easier than ice). Brief's "harder" meant lower numeric threshold. |
| Acid hardness-scaled vs corrodibility | Implemented binary corrodibility (0/1). Hardness-scaled out of scope; PO sign-off required. |
| Option A (own stepper) vs sharing | Each material gets own stepper (9 new steppers). No sharing. |
| Coal/wood ignition thresholds | Coal: 80, Wood: 120 (match MaterialCatalog). |
| Burnout uses burnElapsed not heatAge | Confirmed: CoalBehavior/WoodBehavior use `thermal.burnElapsed` (like FlammableBehavior). |
| Permafrost neighbor check | 8-connected (includes diagonals), not 4-cardinal. Matches implementation. |
| Coal/wood burning palettes | Do not exist. cellColor uses base palettes always. emissiveLight provides burning glow. |
| Coal/wood burning shimmer | Not implemented. Only pitch/oil shimmer when burning. |
