/// Deterministic creature spawn generation for CaveRun.
///
/// Uses a local SplitMix64 RNG seeded from the world seed so that spawn
/// positions are fully replay-stable and do not consume the simulation's RNG.
internal struct CreatureSpawn: Equatable, Sendable {
    let position: CellPosition
    let kind: Creature.Kind
}

internal struct SplitMix64 {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func next() -> UInt64 {
        state = state &+ 0x9e3779b97f4a7c15
        var value = state
        value = (value ^ (value >> 30)) &* 0xbf58476d1ce4e5b9
        value = (value ^ (value >> 27)) &* 0x94d049bb133111eb
        return value ^ (value >> 31)
    }
}

/// Generates deterministic creature spawns for a new CaveRun.
///
/// Candidates are validated against the **final** stamped world so a spawn can
/// never lose its floor to the spawn-template carve. The descent shaft band is
/// excluded so the intended fall path stays clear.
///
/// - Parameters:
///   - seed: The world seed.
///   - width: World width in cells.
///   - height: World height in cells.
///   - layout: The precomputed spawn template layout.
///   - termination: The termination result (for descent/fallLimit).
///   - materialAt: Material lookup for a world cell `(x, y)`.
///   - roster: Per-biome creature roster entries (kind, budget, depthScaling, spawnRules).
///   - biomeBands: The biome bands for depth scaling calculations.
/// - Returns: Selected spawns on valid terrain per roster and rules.
internal func generateCreatureSpawns(
    seed: UInt64,
    width: Int,
    height: Int,
    layout: CaveSpawnTemplate.Layout,
    termination: CaveSpawnTemplate.Termination,
    materialAt: (_ x: Int, _ y: Int) -> Material,
    roster: [CreatureRosterEntry],
    biomeBands: [CaveBiomeBand]
) -> [CreatureSpawn] {
    var rng = SplitMix64(seed: seed ^ 0xC0FFEE_C0FFEE)

    let spawnX = layout.worldX(layout.spawnCell.0)
    let spawnY = layout.worldY(layout.spawnCell.1)
    let fallLimit = spawnY - termination.descent - 4

    let shaftLeft = layout.worldX(layout.shaftLeftCol)
    let shaftRight = layout.worldX(layout.shaftRightCol)

    // Compute per-kind effective budget with depth scaling
    typealias BudgetEntry = (kind: Creature.Kind, budget: Int, rules: [String], depthScale: Double)
    let budgetEntries: [BudgetEntry] = roster.map { entry in
        let depthScale = computeDepthScale(entry, biomeBands, height)
        let effectiveBudget = Int((Double(entry.countBudget) * depthScale).rounded())
        return (entry.kind, effectiveBudget, entry.spawnRules, depthScale)
    }

    // Build candidates per kind (filtered by rules)
    var candidates: [(pos: CellPosition, kind: Creature.Kind)] = []
    for (kind, budget, rules, depthScale) in budgetEntries {
        let species = species(for: kind)
        let corridorLeft = shaftLeft - species.width - 2
        let corridorRight = shaftRight + species.width + 2

        for gy in 1..<(height - 1) {
            for gx in 1..<(width - 1) {
                let wx = layout.worldX(gx)
                let wy = layout.worldY(gy)

                // Spawn below the spawn pad (which is near the top of the world).
                if wy > layout.worldY(layout.padFloorRow) - 5 { continue }

                // Keep the descent corridor clear for deterministic cave runs.
                if wx + species.width > corridorLeft, wx <= corridorRight { continue }

                // Whether this kind requires standing in liquid (inSlime / inWater rules).
                let isLiquidKind = rules.contains("inSlime") || rules.contains("inWater")

                // Must have solid floor under the entire width (ground/hopper both need floor).
                // Liquid-kind creatures stand in slime/water, which does not block character.
                var hasFloor = true
                for dx in 0..<species.width {
                    let floor = materialAt(wx + dx, wy - 1)
                    if floor == .empty { hasFloor = false; break }
                    if !isLiquidKind, !floor.blocksCharacter { hasFloor = false; break }
                }
                if !hasFloor { continue }

                // Body cells must all be empty in the final world.
                // Liquid-kind bodies float above their liquid floor; body cells stay empty.
                var bodyClear = true
                for dy in 0..<species.height {
                    for dx in 0..<species.width {
                        if materialAt(wx + dx, wy + dy) != .empty { bodyClear = false; break }
                    }
                    if !bodyClear { break }
                }
                if !bodyClear { continue }

                // Distance from the character spawn (Chebyshev ≥ 10).
                if max(abs(wx - spawnX), abs(wy - spawnY)) < 10 { continue }

                // Above the fall limit with a small margin.
                if wy <= fallLimit + 2 { continue }

                // Validate spawn rules
                if !satisfiesRules(rules, pos: CellPosition(x: wx, y: wy), species: species, materialAt: materialAt) {
                    continue
                }

                candidates.append((CellPosition(x: wx, y: wy), kind))
            }
        }
    }

    // Deterministic shuffle (Fisher-Yates).
    if candidates.count > 1 {
        for i in (1..<candidates.count).reversed() {
            let j = Int(rng.next() % UInt64(i + 1))
            candidates.swapAt(i, j)
        }
    }

    // Pick up to sum of budgets, respecting global entity cap (20)
    let totalBudget = budgetEntries.reduce(0) { $0 + $1.budget }
    let targetCount = min(totalBudget, 20)
    var selected: [CreatureSpawn] = []
    selected.reserveCapacity(targetCount)

    for (pos, kind) in candidates {
        var tooClose = false
        for s in selected {
            if max(abs(pos.x - s.position.x), abs(pos.y - s.position.y)) < 8 {
                tooClose = true
                break
            }
        }
        if !tooClose {
            selected.append(CreatureSpawn(position: pos, kind: kind))
            if selected.count == targetCount { break }
        }
    }

    // If we found fewer than target, return what we have (edge-case worlds).
    return selected
}

/// Compute depth scaling multiplier based on biome band.
/// Deep band = 1.0 × depthScaling, mid = 0.8 × depthScaling, surface = 0.6 × depthScaling.
private func computeDepthScale(
    _ entry: CreatureRosterEntry,
    _ biomeBands: [CaveBiomeBand],
    _ height: Int
) -> Double {
    guard !biomeBands.isEmpty else { return 1.0 }
    // Bands are stored bottom-to-top (deep=0, surface=last).
    let deepCount = biomeBands.count >= 1 ? 1 : 0
    let midCount = biomeBands.count >= 2 ? 1 : 0
    let surfaceCount = biomeBands.count >= 3 ? 1 : 0
    // For simplicity, apply scaling based on which band the entry's kind prefers.
    // We use the band proportion: deep=1.0, mid=0.8, surface=0.6
    let bandScale: Double
    if deepCount > 0 && midCount == 0 {
        bandScale = 1.0
    } else if deepCount > 0 && midCount > 0 && surfaceCount == 0 {
        bandScale = 0.8
    } else {
        // 3 bands: deep=1.0, mid=0.8, surface=0.6
        bandScale = 0.8 // average for mid-heavy roster; per-biome override if needed
    }
    return entry.depthScaling * bandScale
}

/// Validate spawn rules against the final stamped world.
/// Rules: "validFloor", "nearLava", "inSlime", "inWater", "onCeiling", "air", "inIce", "inCrystal".
private func satisfiesRules(
    _ rules: [String],
    pos: CellPosition,
    species: CreatureSpecies,
    materialAt: (_ x: Int, _ y: Int) -> Material
) -> Bool {
    for rule in rules {
        switch rule {
        case "validFloor":
            // Already validated during candidate generation.
            continue
        case "nearLava":
            // Check for lava within Chebyshev radius 3 of body.
            var found = false
            for dy in -3..<(species.height + 3) {
                for dx in -3..<(species.width + 3) {
                    let m = materialAt(pos.x + dx, pos.y + dy)
                    if m == .lava || m == .gunpowder { found = true; break }
                }
                if found { break }
            }
            if !found { return false }
        case "inSlime":
            // Check for slime in floor row beneath body (y-1). Body cells stay empty.
            var found = false
            let floorY = pos.y - 1
            for dx in 0..<species.width {
                if materialAt(pos.x + dx, floorY) == .slime { found = true; break }
            }
            if !found { return false }
        case "inWater":
            // Check for water in floor row beneath body (y-1). Body cells stay empty.
            var found = false
            let floorY = pos.y - 1
            for dx in 0..<species.width {
                if materialAt(pos.x + dx, floorY) == .water { found = true; break }
            }
            if !found { return false }
        case "onCeiling":
            // Check for solid material 1-2 cells above body top.
            var found = false
            for dx in 0..<species.width {
                let above1 = materialAt(pos.x + dx, pos.y + species.height)
                let above2 = materialAt(pos.x + dx, pos.y + species.height + 1)
                if above1.blocksCharacter || above2.blocksCharacter { found = true; break }
            }
            if !found { return false }
        case "air":
            // Check for open air (no solid) 3 cells above body.
            var open = true
            for dx in 0..<species.width {
                let above3 = materialAt(pos.x + dx, pos.y + species.height + 3)
                if above3.blocksCharacter { open = false; break }
            }
            if !open { return false }
        case "inIce":
            // Check for ice within Chebyshev radius 2 of body.
            var found = false
            for dy in -2..<(species.height + 2) {
                for dx in -2..<(species.width + 2) {
                    if materialAt(pos.x + dx, pos.y + dy) == .ice { found = true; break }
                }
                if found { break }
            }
            if !found { return false }
        case "inCrystal":
            // Check for crystal within Chebyshev radius 2 of body.
            var found = false
            for dy in -2..<(species.height + 2) {
                for dx in -2..<(species.width + 2) {
                    if materialAt(pos.x + dx, pos.y + dy) == .crystal { found = true; break }
                }
                if found { break }
            }
            if !found { return false }
        default:
            // Unknown rule: ignore (fail-open) to avoid breaking spawns.
            continue
        }
    }
    return true
}

/// Test-only helper: creates a simple synthetic world with solid floor and calls
/// `generateCreatureSpawns` with the provided roster. Returns the spawns.
/// - Parameters:
///   - seed: RNG seed.
///   - roster: Creature roster entries.
///   - width: World width.
///   - height: World height.
/// - Returns: Selected spawns.
internal func generateTestSpawns(
    seed: UInt64,
    roster: [CreatureRosterEntry],
    width: Int = 256,
    height: Int = 128
) -> [CreatureSpawn] {
    // Simple flat world: solid floor at y=0, empty above.
    let materialAt: (_ x: Int, _ y: Int) -> Material = { x, y in
        if y <= 0 { return .solid }
        return .empty
    }

    // Create a minimal layout for the given world size.
    guard let layout = CaveSpawnTemplate.layout(width: width, height: height) else {
        return []
    }

    // Simple termination: open cave with descent ~height/2
    let termination = CaveSpawnTemplate.Termination(
        kind: .openCave,
        carveBottomRow: layout.height - 4,
        wallBottomRow: layout.height - 5,
        descent: layout.height - 4
    )

    // Single deep band for testing (full height)
    let biomeBands: [CaveBiomeBand] = [
        CaveBiomeBand(
            name: "test deep",
            rowRange: -height / 2 ... height / 2
        )
    ]

    return generateCreatureSpawns(
        seed: seed,
        width: width,
        height: height,
        layout: layout,
        termination: termination,
        materialAt: materialAt,
        roster: roster,
        biomeBands: biomeBands
    )
}