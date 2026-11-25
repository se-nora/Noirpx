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

    // Per-kind roster entries with raw budget (effective budget computed after band analysis).
    typealias BudgetEntry = (kind: Creature.Kind, budget: Int, rules: [String], depthScaling: Double)
    let budgetEntries: [BudgetEntry] = roster.map { entry in
        (entry.kind, entry.countBudget, entry.spawnRules, entry.depthScaling)
    }

    // Build candidates per kind (filtered by rules), tracking band index for depth scaling.
    typealias Candidate = (pos: CellPosition, kind: Creature.Kind, bandIndex: Int)
    var candidatesByKind: [Creature.Kind: [Candidate]] = [:]
    for (kind, _, rules, depthScaling) in budgetEntries {
        let species = species(for: kind)
        let corridorLeft = shaftLeft - species.width - 2
        let corridorRight = shaftRight + species.width + 2

        var kindCandidates: [Candidate] = []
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

                // Determine which biome band this candidate falls into.
                // biomeBands are bottom-to-top: [deep, mid, surface]. gy increases top-to-bottom.
                // Find the band whose rowRange contains gy.
                var bandIndex = biomeBands.count - 1 // default to surface
                for (idx, band) in biomeBands.enumerated() {
                    if band.rowRange.contains(gy) {
                        bandIndex = idx
                        break
                    }
                }

                kindCandidates.append((CellPosition(x: wx, y: wy), kind, bandIndex))
            }
        }
        candidatesByKind[kind] = kindCandidates
    }

    // Compute per-kind effective budget using average band weight of its candidates.
    // Base band weights: deep=1.0, mid=0.8, surface=0.6 (for 3 bands).
    // For N bands: weight[i] = max(0.2, 1.0 - 0.2 * (N - 1 - i)) where i=0 is deep.
    let N = biomeBands.count
    func baseWeight(forBandIndex i: Int) -> Double {
        guard N > 0 else { return 1.0 }
        let w = 1.0 - 0.2 * Double(N - 1 - i)
        return max(0.2, w)
    }

    // For each kind, find which bands have candidates, average their weights.
    var kindEffectiveBudget: [Creature.Kind: Int] = [:]
    for (kind, budget, _, depthScaling) in budgetEntries {
        let cands = candidatesByKind[kind] ?? []
        if cands.isEmpty {
            kindEffectiveBudget[kind] = 0
            continue
        }
        let bandIndices = Set(cands.map { $0.bandIndex })
        let avgWeight = bandIndices.map { baseWeight(forBandIndex: $0) }.reduce(0, +) / Double(bandIndices.count)
        let eff = Int((Double(budget) * depthScaling * avgWeight).rounded())
        kindEffectiveBudget[kind] = max(0, eff)
    }

    // Global cap adjustment: if sum(effectiveBudgets) > 20, scale proportionally.
    let totalEffBudget = kindEffectiveBudget.values.reduce(0, +)
    if totalEffBudget > 20 {
        let scale = 20.0 / Double(totalEffBudget)
        var scaled: [Creature.Kind: Int] = [:]
        var fractional: [Creature.Kind: Double] = [:]
        for (kind, b) in kindEffectiveBudget {
            let exact = Double(b) * scale
            scaled[kind] = Int(exact.rounded(.down))
            fractional[kind] = exact - Double(scaled[kind]!)
        }
        var remaining = 20 - scaled.values.reduce(0, +)
        // Largest remainder first
        for kind in fractional.keys.sorted(by: { fractional[$0]! > fractional[$1]! }) {
            if remaining > 0 {
                scaled[kind]! += 1
                remaining -= 1
            }
        }
        kindEffectiveBudget = scaled
    }

    // Per-kind deterministic shuffle (Fisher-Yates, roster order for RNG stream).
    for (kind, budget, _, _) in budgetEntries {
        var cands = candidatesByKind[kind] ?? []
        if cands.count > 1 {
            for i in (1..<cands.count).reversed() {
                let j = Int(rng.next() % UInt64(i + 1))
                cands.swapAt(i, j)
            }
        }
        candidatesByKind[kind] = cands
    }

    // Round-robin selection across kinds in roster order.
    let entityCap = 20
    var kindSelectedCounts: [Creature.Kind: Int] = [:]
    var selected: [CreatureSpawn] = []
    selected.reserveCapacity(entityCap)

    var roundRobinIndex = 0
    while selected.count < entityCap {
        var anySelectedThisRound = false
        for (kind, _, _, _) in budgetEntries {
            let budget = kindEffectiveBudget[kind] ?? 0
            let count = kindSelectedCounts[kind] ?? 0
            if count >= budget { continue }

            var cands = candidatesByKind[kind] ?? []
            while !cands.isEmpty {
                let cand = cands.removeFirst()
                var tooClose = false
                for s in selected {
                    if max(abs(cand.pos.x - s.position.x), abs(cand.pos.y - s.position.y)) < 8 {
                        tooClose = true
                        break
                    }
                }
                if !tooClose {
                    selected.append(CreatureSpawn(position: cand.pos, kind: kind))
                    kindSelectedCounts[kind] = count + 1
                    candidatesByKind[kind] = cands
                    anySelectedThisRound = true
                    break
                }
            }
            if selected.count == entityCap { break }
        }
        if !anySelectedThisRound { break } // no kind can select more
        roundRobinIndex += 1
    }

    return selected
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
