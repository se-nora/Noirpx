/// Deterministic creature spawn generation for CaveRun.
///
/// Uses a local SplitMix64 RNG seeded from the world seed so that spawn
/// positions are fully replay-stable and do not consume the simulation's RNG.
internal struct CreatureSpawn: Equatable, Sendable {
    let position: CellPosition
    let kind: Creature.Kind
}

/// Rarity tier for spawn weighting.
private enum SpawnRarity: Int, Equatable, Sendable, CaseIterable {
    case common = 100
    case uncommon = 50
    case rare = 15
    case legendary = 3
    var multiplier: Double { Double(rawValue) / 100.0 }
}

/// Size tier affecting budget cost.
private enum SizeTier: Int, Equatable, Sendable, CaseIterable {
    case small = 1
    case medium = 2
    case large = 3
    var budgetCost: Int { rawValue }
}

/// Pack/group spawning definition.
private struct PackDefinition: Equatable, Sendable {
    let minSize: Int
    let maxSize: Int
    let spacing: Int
    let cohesion: Double
}

/// One row in a biome's spawn table.
private struct SpawnTableEntry: Equatable, Sendable {
    let kind: Creature.Kind
    let weight: Double
    let minPackSize: Int
    let maxPackSize: Int
    let rarity: SpawnRarity
    let sizeTier: SizeTier
    let spawnTags: [String]
    let spawnRules: [String]
    let depthScaling: Double
}

/// Per-biome spawn configuration built from roster + species catalog.
private struct BiomeSpawnTable: Sendable {
    let biomeName: String
    let entriesByBand: [Int: [SpawnTableEntry]]
    let packDefs: [Creature.Kind: PackDefinition]
    let baseBudget: Int
    let budgetDepthScaling: Double
}

/// Hard exclusion zone where no spawns may occur.
private struct ExclusionZone: Equatable, Sendable {
    let center: CellPosition
    let radius: Int
    let kind: ExclusionKind
}

private enum ExclusionKind: Equatable, Sendable {
    case spawnPad
    case sanctuary
    case descentCorridor
}

/// Candidate position for a specific kind in a specific band.
private struct SpawnCandidate: Equatable, Sendable {
    let pos: CellPosition
    let kind: Creature.Kind
    let bandIndex: Int
    let entry: SpawnTableEntry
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
///   - level: Current level index (1-indexed).
///   - biomeName: Display name of the current biome.
/// - Returns: Selected spawns on valid terrain per roster and rules.
internal func generateCreatureSpawns(
    seed: UInt64,
    width: Int,
    height: Int,
    layout: CaveSpawnTemplate.Layout,
    termination: CaveSpawnTemplate.Termination,
    materialAt: (_ x: Int, _ y: Int) -> Material,
    roster: [CreatureRosterEntry],
    biomeBands: [CaveBiomeBand],
    level: Int = 1,
    biomeName: String = "surface"
) -> [CreatureSpawn] {
    // RNG seeded from world seed + level + biome for per-level determinism.
    // Use a stable FNV-1a string hash so seeds are reproducible across launches
    // (Swift's String.hashValue is randomized per process).
    let rngSeed = seed ^ 0xC0FFEE_C0FFEE ^ UInt64(level) ^ (stableStringHash(biomeName) & 0xFFFF)
    var rng = SplitMix64(seed: rngSeed)

    let spawnX = layout.worldX(layout.spawnCell.0)
    let spawnY = layout.worldY(layout.spawnCell.1)
    let fallLimit = spawnY - termination.descent - 4

    let shaftLeft = layout.worldX(layout.shaftLeftCol)
    let shaftRight = layout.worldX(layout.shaftRightCol)

    // Build biome spawn table from roster + species catalog
    let spawnTable = buildBiomeSpawnTable(roster: roster, biomeBands: biomeBands, biomeName: biomeName, level: level)

    // Build exclusion zones
    let exclusionZones = buildExclusionZones(
        layout: layout,
        termination: termination,
        spawnX: spawnX,
        spawnY: spawnY,
        shaftLeft: shaftLeft,
        shaftRight: shaftRight,
        level: level
    )

    // Generate candidates per band
    var allCandidates: [SpawnCandidate] = []
    for (bandIndex, band) in biomeBands.enumerated() {
        guard let entries = spawnTable.entriesByBand[bandIndex] else { continue }
        for entry in entries {
            let species = species(for: entry.kind)
            let candidates = generateCandidatesForKind(
                entry: entry,
                species: species,
                band: band,
                bandIndex: bandIndex,
                layout: layout,
                materialAt: materialAt,
                exclusionZones: exclusionZones,
                spawnX: spawnX,
                spawnY: spawnY,
                fallLimit: fallLimit,
                shaftLeft: shaftLeft,
                shaftRight: shaftRight
            )
            allCandidates.append(contentsOf: candidates)
        }
    }

    // Compute effective budget per kind
    let kindEffectiveBudget = computeEffectiveBudgets(
        spawnTable: spawnTable,
        biomeBands: biomeBands,
        candidates: allCandidates,
        level: level
    )

    // Shuffle candidates per kind (deterministic, roster order for RNG stream)
    var candidatesByKind: [Creature.Kind: [SpawnCandidate]] = [:]
    for entry in roster {
        let kind = entry.kind
        var cands = allCandidates.filter { $0.kind == kind }
        if cands.count > 1 {
            for i in (1..<cands.count).reversed() {
                let j = Int(rng.next() % UInt64(i + 1))
                cands.swapAt(i, j)
            }
        }
        candidatesByKind[kind] = cands
    }

    // Round-robin selection with pack spawning
    let globalCap = 20
    var kindSelectedCounts: [Creature.Kind: Int] = [:]
    var selected: [CreatureSpawn] = []
    selected.reserveCapacity(globalCap)

    var roundRobinIndex = 0
    while selected.count < globalCap {
        var anySelectedThisRound = false
        for entry in roster {
            let kind = entry.kind
            let budget = kindEffectiveBudget[kind] ?? 0
            let count = kindSelectedCounts[kind] ?? 0
            if count >= budget { continue }

            var cands = candidatesByKind[kind] ?? []
            let packDef = spawnTable.packDefs[kind] ?? PackDefinition(minSize: 1, maxSize: 1, spacing: 8, cohesion: 1.0)

            while !cands.isEmpty && selected.count < globalCap && kindSelectedCounts[kind, default: 0] < budget {
                let cand = cands.removeFirst()

                // Determine pack size
                let packSize: Int
                if packDef.maxSize > packDef.minSize {
                    packSize = packDef.minSize + Int(rng.next() % UInt64(packDef.maxSize - packDef.minSize + 1))
                } else {
                    packSize = packDef.minSize
                }

                // Try to place pack
                if tryPlacePack(
                    leader: cand,
                    packSize: packSize,
                    packDef: packDef,
                    species: species(for: kind),
                    selected: &selected,
                    kindSelectedCounts: &kindSelectedCounts,
                    kind: kind,
                    materialAt: materialAt,
                    exclusionZones: exclusionZones,
                    layout: layout,
                    spawnX: spawnX,
                    spawnY: spawnY,
                    fallLimit: fallLimit,
                    rng: &rng
                ) {
                    anySelectedThisRound = true
                    break // One pack per kind per round
                }
            }
            candidatesByKind[kind] = cands
            if selected.count == globalCap { break }
        }
        if !anySelectedThisRound { break }
        roundRobinIndex += 1
    }

    return selected
}

/// Builds the biome spawn table from roster entries and biome bands.
private func buildBiomeSpawnTable(
    roster: [CreatureRosterEntry],
    biomeBands: [CaveBiomeBand],
    biomeName: String,
    level: Int
) -> BiomeSpawnTable {
    var entriesByBand: [Int: [SpawnTableEntry]] = [:]
    var packDefs: [Creature.Kind: PackDefinition] = [:]
    var totalBaseBudget = 0

    for entry in roster {
        let species = species(for: entry.kind)
        totalBaseBudget += entry.countBudget

        // Determine rarity from spawnTags
        let rarity: SpawnRarity
        if entry.spawnRules.contains("legendary") || entry.spawnRules.contains("rare") {
            rarity = .rare
        } else if entry.spawnRules.contains("uncommon") {
            rarity = .uncommon
        } else {
            rarity = .common
        }

        // Determine size tier from species dimensions
        let bodyCells = species.width * species.height
        let sizeTier: SizeTier = bodyCells <= 6 ? .small : (bodyCells <= 12 ? .medium : .large)

        // Determine pack definition from movement mode and tags
        let packDef: PackDefinition
        let hasPackTag = entry.spawnRules.contains("pack") || entry.spawnRules.contains("group")
        let isGroundLike = species.movementMode == .ground || species.movementMode == .hopper
        if hasPackTag && isGroundLike {
            packDef = PackDefinition(minSize: 2, maxSize: 4, spacing: 3, cohesion: 0.8)
        } else if species.movementMode == .flyer || species.movementMode == .swimmer {
            packDef = PackDefinition(minSize: 1, maxSize: 2, spacing: 4, cohesion: 0.6)
        } else {
            packDef = PackDefinition(minSize: 1, maxSize: 1, spacing: 8, cohesion: 1.0)
        }
        packDefs[entry.kind] = packDef

        // Weight = base budget * depthScaling * rarity
        let weight = Double(entry.countBudget) * entry.depthScaling * rarity.multiplier

        let tableEntry = SpawnTableEntry(
            kind: entry.kind,
            weight: weight,
            minPackSize: packDef.minSize,
            maxPackSize: packDef.maxSize,
            rarity: rarity,
            sizeTier: sizeTier,
            spawnTags: species.spawnTags,
            spawnRules: entry.spawnRules,
            depthScaling: entry.depthScaling
        )

        // Assign to bands based on spawn tags or all bands
        let preferredBands: Set<Int>
        if species.spawnTags.contains("deep") {
            preferredBands = [0] // deep band (index 0)
        } else if species.spawnTags.contains("surface") {
            preferredBands = [biomeBands.count - 1] // surface band (last index)
        } else {
            preferredBands = Set(0..<biomeBands.count) // all bands
        }

        for bandIndex in preferredBands where bandIndex < biomeBands.count {
            entriesByBand[bandIndex, default: []].append(tableEntry)
        }
    }

    // Budget depth scaling: deeper levels get more budget
    // Level 1-2: 1.0x (was 0.5x), Level 3-4: 0.75x, Level 5-6: 1.0x, Level 7+: 1.25x
    // (Levels 1-2 use base budget; deeper levels keep original scaling)
    let budgetDepthScaling: Double
    switch level {
    case 1, 2: budgetDepthScaling = 1.0
    case 3, 4: budgetDepthScaling = 0.75
    case 5, 6: budgetDepthScaling = 1.0
    default: budgetDepthScaling = 1.25
    }

    return BiomeSpawnTable(
        biomeName: biomeName,
        entriesByBand: entriesByBand,
        packDefs: packDefs,
        baseBudget: totalBaseBudget,
        budgetDepthScaling: budgetDepthScaling
    )
}

/// Builds hard exclusion zones.
private func buildExclusionZones(
    layout: CaveSpawnTemplate.Layout,
    termination: CaveSpawnTemplate.Termination,
    spawnX: Int,
    spawnY: Int,
    shaftLeft: Int,
    shaftRight: Int,
    level: Int
) -> [ExclusionZone] {
    var zones: [ExclusionZone] = []

    // Spawn pad exclusion (Chebyshev radius 10)
    zones.append(ExclusionZone(
        center: CellPosition(x: spawnX, y: spawnY),
        radius: 10,
        kind: .spawnPad
    ))

    // Sanctuary exclusion (only for level > 1, approximate center)
    // Sanctuary is typically near the top of the world; we'll use a conservative zone
    if level > 1 {
        let sanctuaryCenterY = layout.worldY(layout.padFloorRow) + 20 // Approximate
        zones.append(ExclusionZone(
            center: CellPosition(x: spawnX, y: sanctuaryCenterY),
            radius: 12,
            kind: .sanctuary
        ))
    }

    // Descent corridor exclusion (shaft band ± max species width + 2)
    let maxSpeciesWidth = 5 // Max from catalog (basher = 5)
    let corridorLeft = shaftLeft - maxSpeciesWidth - 2
    let corridorRight = shaftRight + maxSpeciesWidth + 2
    let corridorCenterX = (corridorLeft + corridorRight) / 2
    let corridorCenterY = (layout.worldY(layout.padFloorRow) + layout.worldY(termination.carveBottomRow)) / 2
    let corridorRadius = max((corridorRight - corridorLeft) / 2, maxSpeciesWidth + 2)

    zones.append(ExclusionZone(
        center: CellPosition(x: corridorCenterX, y: corridorCenterY),
        radius: corridorRadius,
        kind: .descentCorridor
    ))

    return zones
}

/// Generates valid spawn candidates for a kind in a specific biome band.
private func generateCandidatesForKind(
    entry: SpawnTableEntry,
    species: CreatureSpecies,
    band: CaveBiomeBand,
    bandIndex: Int,
    layout: CaveSpawnTemplate.Layout,
    materialAt: (_ x: Int, _ y: Int) -> Material,
    exclusionZones: [ExclusionZone],
    spawnX: Int,
    spawnY: Int,
    fallLimit: Int,
    shaftLeft: Int,
    shaftRight: Int
) -> [SpawnCandidate] {
    var candidates: [SpawnCandidate] = []

    let corridorLeft = shaftLeft - species.width - 2
    let corridorRight = shaftRight + species.width + 2
    let isLiquidKind = entry.spawnRules.contains("inSlime") || entry.spawnRules.contains("inWater")

    // Band row range is in grid coordinates; iterate grid rows
    for gy in band.rowRange {
        // Skip if outside world bounds
        guard gy >= 1 && gy < layout.height - 1 else { continue }

        let wy = layout.worldY(gy)

        // Spawn below the spawn pad
        if wy > layout.worldY(layout.padFloorRow) - 5 { continue }

        // Keep the descent corridor clear
        for gx in 1..<(layout.width - 1) {
            let wx = layout.worldX(gx)

            if wx + species.width > corridorLeft, wx <= corridorRight { continue }

            // Check exclusion zones
            let pos = CellPosition(x: wx, y: wy)
            var excluded = false
            for zone in exclusionZones {
                if max(abs(pos.x - zone.center.x), abs(pos.y - zone.center.y)) <= zone.radius {
                    excluded = true
                    break
                }
            }
            if excluded { continue }

            // Must have solid floor under entire width
            var hasFloor = true
            for dx in 0..<species.width {
                let floor = materialAt(wx + dx, wy - 1)
                if floor == .empty { hasFloor = false; break }
                if !isLiquidKind, !floor.blocksCharacter { hasFloor = false; break }
            }
            if !hasFloor { continue }

            // Body cells must all be empty
            var bodyClear = true
            for dy in 0..<species.height {
                for dx in 0..<species.width {
                    if materialAt(wx + dx, wy + dy) != .empty { bodyClear = false; break }
                }
                if !bodyClear { break }
            }
            if !bodyClear { continue }

            // Distance from character spawn (Chebyshev ≥ 10)
            if max(abs(wx - spawnX), abs(wy - spawnY)) < 10 { continue }

            // Above fall limit with margin
            if wy <= fallLimit + 2 { continue }

            // Validate spawn rules
            if !satisfiesRules(entry.spawnRules, pos: pos, species: species, materialAt: materialAt) {
                continue
            }

            candidates.append(SpawnCandidate(pos: pos, kind: entry.kind, bandIndex: bandIndex, entry: entry))
        }
    }

    return candidates
}

/// Computes effective budget per kind based on band weights and depth scaling.
private func computeEffectiveBudgets(
    spawnTable: BiomeSpawnTable,
    biomeBands: [CaveBiomeBand],
    candidates: [SpawnCandidate],
    level: Int
) -> [Creature.Kind: Int] {
    let N = biomeBands.count

    func baseWeight(forBandIndex i: Int) -> Double {
        guard N > 0 else { return 1.0 }
        let w = 1.0 - 0.2 * Double(N - 1 - i)
        return max(0.2, w)
    }

    var kindEffectiveBudget: [Creature.Kind: Int] = [:]

    // Group candidates by kind
    var candidatesByKind: [Creature.Kind: [SpawnCandidate]] = [:]
    for c in candidates {
        candidatesByKind[c.kind, default: []].append(c)
    }

    for (kind, cands) in candidatesByKind {
        if cands.isEmpty {
            kindEffectiveBudget[kind] = 0
            continue
        }
        let bandIndices = Set(cands.map { $0.bandIndex })
        let avgWeight = bandIndices.map { baseWeight(forBandIndex: $0) }.reduce(0, +) / Double(bandIndices.count)

        // Find the roster entry for this kind to get base budget
        // We'll use the first candidate's entry as reference
        let refEntry = cands[0].entry
        let baseBudget = Int((refEntry.weight / refEntry.rarity.multiplier / refEntry.depthScaling).rounded())
        // Compute effective budget directly without multiply-then-divide truncation by sizeTier.budgetCost
        let eff = Int((Double(baseBudget) * refEntry.depthScaling * avgWeight * spawnTable.budgetDepthScaling).rounded())
        kindEffectiveBudget[kind] = max(0, eff)
    }

    // Global cap adjustment: if sum > 20, scale proportionally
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
        for kind in fractional.keys.sorted(by: { fractional[$0]! > fractional[$1]! }) {
            if remaining > 0 {
                scaled[kind]! += 1
                remaining -= 1
            }
        }
        kindEffectiveBudget = scaled
    }

    return kindEffectiveBudget
}

/// Stable FNV-1a hash for strings, ensuring reproducible seeds across
/// process boundaries (unlike Swift's randomized `String.hashValue`).
private func stableStringHash(_ s: String) -> UInt64 {
    var h: UInt64 = 0xcbf29ce484222325 // FNV-1a offset basis
    for byte in s.utf8 {
        h ^= UInt64(byte)
        h &*= 0x100000001b3 // FNV prime
    }
    return h
}

/// Validates that a spawn position does not overlap any existing body rect
/// and respects the cross-kind minimum spacing (8 cells Chebyshev).
/// Same-kind spawns (pack mates) are allowed closer than 8 cells
/// but must still not overlap body rects.
private func isValidSpawnPosition(
    pos: CellPosition,
    kind: Creature.Kind,
    spawnSpecies: CreatureSpecies,
    selected: [CreatureSpawn]
) -> Bool {
    for existing in selected {
        let existingSpecies = species(for: existing.kind)
        // Body rect overlap check (top-left origin, extents +width/+height)
        let overlap = pos.x < existing.position.x + existingSpecies.width
            && existing.position.x < pos.x + spawnSpecies.width
            && pos.y < existing.position.y + existingSpecies.height
            && existing.position.y < pos.y + spawnSpecies.height
        if overlap { return false }

        // Cross-kind minimum spacing
        if existing.kind != kind {
            let chebyshev = max(abs(pos.x - existing.position.x), abs(pos.y - existing.position.y))
            if chebyshev < 8 { return false }
        }
    }
    return true
}

/// Attempts to place a pack of creatures around a leader position.
/// Optimized: uses simple integer loops only, no ClosedRange to avoid Swift generic metadata overhead.
private func tryPlacePack(
    leader: SpawnCandidate,
    packSize: Int,
    packDef: PackDefinition,
    species: CreatureSpecies,
    selected: inout [CreatureSpawn],
    kindSelectedCounts: inout [Creature.Kind: Int],
    kind: Creature.Kind,
    materialAt: (_ x: Int, _ y: Int) -> Material,
    exclusionZones: [ExclusionZone],
    layout: CaveSpawnTemplate.Layout,
    spawnX: Int,
    spawnY: Int,
    fallLimit: Int,
    rng: inout SplitMix64
) -> Bool {
    // Validate the leader against already-selected spawns before placing it.
    guard isValidSpawnPosition(pos: leader.pos, kind: kind, spawnSpecies: species, selected: selected) else {
        return false
    }

    // Place leader
    selected.append(CreatureSpawn(position: leader.pos, kind: kind))
    kindSelectedCounts[kind] = (kindSelectedCounts[kind] ?? 0) + 1

    if packSize == 1 { return true }

    // Generate spiral positions around leader for pack members using simple integer loops
    var memberPositions: [CellPosition] = []
    let maxRing = 5
    let spacing = packDef.spacing
    let lx = leader.pos.x
    let ly = leader.pos.y
    let sWidth = species.width
    let sHeight = species.height
    let lWidth = layout.width - 1
    let lHeight = layout.height - 1
    let exclusionCount = exclusionZones.count
    let exZones = exclusionZones  // local copy to avoid captures
    let isLiquidKind = leader.entry.spawnRules.contains("inSlime") || leader.entry.spawnRules.contains("inWater")
    let spawnRules = leader.entry.spawnRules

    var ring = 1
    while memberPositions.count < packSize - 1 && ring <= maxRing {
        let r = ring
        let negR = -r
        
        // Top and bottom edges (dx varies, dy = -r and +r)
        var dx = negR
        while dx <= r {
            // Top edge
            let mx1 = lx + dx * spacing
            let my1 = ly + negR * spacing
            if mx1 >= 1 && mx1 + sWidth <= lWidth && my1 >= 1 && my1 + sHeight <= lHeight {
                let pos1 = CellPosition(x: mx1, y: my1)
                var excluded1 = false
                var zi1 = 0
                while zi1 < exclusionCount {
                    let zone = exZones[zi1]
                    if max(abs(pos1.x - zone.center.x), abs(pos1.y - zone.center.y)) <= zone.radius {
                        excluded1 = true
                        break
                    }
                    zi1 += 1
                }
                if !excluded1 && isValidSpawnPosition(pos: pos1, kind: kind, spawnSpecies: species, selected: selected) {
                    // Floor check
                    var hasFloor = true
                    var dxx1 = 0
                    while dxx1 < sWidth {
                        let floor = materialAt(mx1 + dxx1, my1 - 1)
                        if floor == .empty { hasFloor = false; break }
                        if !isLiquidKind && !floor.blocksCharacter { hasFloor = false; break }
                        dxx1 += 1
                    }
                    if hasFloor {
                        // Body check
                        var bodyClear = true
                        var dyy1 = 0
                        while dyy1 < sHeight && bodyClear {
                            var dxx2 = 0
                            while dxx2 < sWidth {
                                if materialAt(mx1 + dxx2, my1 + dyy1) != .empty { bodyClear = false; break }
                                dxx2 += 1
                            }
                            dyy1 += 1
                        }
                        if bodyClear {
                            // Rules & distance checks
                            if satisfiesRules(spawnRules, pos: pos1, species: species, materialAt: materialAt) {
                                if max(abs(mx1 - spawnX), abs(my1 - spawnY)) >= 10 {
                                    if my1 > fallLimit + 2 {
                                        memberPositions.append(pos1)
                                        if memberPositions.count >= packSize - 1 { break }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            
            // Bottom edge (only if r > 0 to avoid duplicate)
            let my2 = ly + r * spacing
            if my2 != my1 {
                let mx2 = mx1
                if mx2 >= 1 && mx2 + sWidth <= lWidth && my2 >= 1 && my2 + sHeight <= lHeight {
                    let pos2 = CellPosition(x: mx2, y: my2)
                    var excluded2 = false
                    var zi2 = 0
                    while zi2 < exclusionCount {
                        let zone = exZones[zi2]
                        if max(abs(pos2.x - zone.center.x), abs(pos2.y - zone.center.y)) <= zone.radius {
                            excluded2 = true
                            break
                        }
                        zi2 += 1
                    }
                    if !excluded2 && isValidSpawnPosition(pos: pos2, kind: kind, spawnSpecies: species, selected: selected) {
                        var hasFloor = true
                        var dxx3 = 0
                        while dxx3 < sWidth {
                            let floor = materialAt(mx2 + dxx3, my2 - 1)
                            if floor == .empty { hasFloor = false; break }
                            if !isLiquidKind && !floor.blocksCharacter { hasFloor = false; break }
                            dxx3 += 1
                        }
                        if hasFloor {
                            var bodyClear = true
                            var dyy2 = 0
                            while dyy2 < sHeight && bodyClear {
                                var dxx4 = 0
                                while dxx4 < sWidth {
                                    if materialAt(mx2 + dxx4, my2 + dyy2) != .empty { bodyClear = false; break }
                                    dxx4 += 1
                                }
                                dyy2 += 1
                            }
                            if bodyClear {
                                if satisfiesRules(spawnRules, pos: pos2, species: species, materialAt: materialAt) {
                                    if max(abs(mx2 - spawnX), abs(my2 - spawnY)) >= 10 {
                                        if my2 > fallLimit + 2 {
                                            memberPositions.append(pos2)
                                            if memberPositions.count >= packSize - 1 { break }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if memberPositions.count >= packSize - 1 { break }
            dx += 1
        }
        if memberPositions.count >= packSize - 1 { break }
        
        // Left and right edges (dy varies, dx = -r and +r), skip corners already done
        var dy = negR + 1
        while dy <= r - 1 {
            // Left edge
            let mx3 = lx + negR * spacing
            let my3 = ly + dy * spacing
            if mx3 >= 1 && mx3 + sWidth <= lWidth && my3 >= 1 && my3 + sHeight <= lHeight {
                let pos3 = CellPosition(x: mx3, y: my3)
                var excluded3 = false
                var zi3 = 0
                while zi3 < exclusionCount {
                    let zone = exZones[zi3]
                    if max(abs(pos3.x - zone.center.x), abs(pos3.y - zone.center.y)) <= zone.radius {
                        excluded3 = true
                        break
                    }
                    zi3 += 1
                }
                if !excluded3 && isValidSpawnPosition(pos: pos3, kind: kind, spawnSpecies: species, selected: selected) {
                    var hasFloor = true
                    var dxx5 = 0
                    while dxx5 < sWidth {
                        let floor = materialAt(mx3 + dxx5, my3 - 1)
                        if floor == .empty { hasFloor = false; break }
                        if !isLiquidKind && !floor.blocksCharacter { hasFloor = false; break }
                        dxx5 += 1
                    }
                    if hasFloor {
                        var bodyClear = true
                        var dyy3 = 0
                        while dyy3 < sHeight && bodyClear {
                            var dxx6 = 0
                            while dxx6 < sWidth {
                                if materialAt(mx3 + dxx6, my3 + dyy3) != .empty { bodyClear = false; break }
                                dxx6 += 1
                            }
                            dyy3 += 1
                        }
                        if bodyClear {
                            if satisfiesRules(spawnRules, pos: pos3, species: species, materialAt: materialAt) {
                                if max(abs(mx3 - spawnX), abs(my3 - spawnY)) >= 10 {
                                    if my3 > fallLimit + 2 {
                                        memberPositions.append(pos3)
                                        if memberPositions.count >= packSize - 1 { break }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if memberPositions.count >= packSize - 1 { break }
            
            // Right edge
            let mx4 = lx + r * spacing
            let my4 = my3
            if mx4 >= 1 && mx4 + sWidth <= lWidth && my4 >= 1 && my4 + sHeight <= lHeight {
                let pos4 = CellPosition(x: mx4, y: my4)
                var excluded4 = false
                var zi4 = 0
                while zi4 < exclusionCount {
                    let zone = exZones[zi4]
                    if max(abs(pos4.x - zone.center.x), abs(pos4.y - zone.center.y)) <= zone.radius {
                        excluded4 = true
                        break
                    }
                    zi4 += 1
                }
                if !excluded4 && isValidSpawnPosition(pos: pos4, kind: kind, spawnSpecies: species, selected: selected) {
                    var hasFloor = true
                    var dxx7 = 0
                    while dxx7 < sWidth {
                        let floor = materialAt(mx4 + dxx7, my4 - 1)
                        if floor == .empty { hasFloor = false; break }
                        if !isLiquidKind && !floor.blocksCharacter { hasFloor = false; break }
                        dxx7 += 1
                    }
                    if hasFloor {
                        var bodyClear = true
                        var dyy4 = 0
                        while dyy4 < sHeight && bodyClear {
                            var dxx8 = 0
                            while dxx8 < sWidth {
                                if materialAt(mx4 + dxx8, my4 + dyy4) != .empty { bodyClear = false; break }
                                dxx8 += 1
                            }
                            dyy4 += 1
                        }
                        if bodyClear {
                            if satisfiesRules(spawnRules, pos: pos4, species: species, materialAt: materialAt) {
                                if max(abs(mx4 - spawnX), abs(my4 - spawnY)) >= 10 {
                                    if my4 > fallLimit + 2 {
                                        memberPositions.append(pos4)
                                        if memberPositions.count >= packSize - 1 { break }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if memberPositions.count >= packSize - 1 { break }
            dy += 1
        }
        if memberPositions.count >= packSize - 1 { break }
        ring += 1
    }

    // Place pack members
    var i = 0
    let memberCount = memberPositions.count
    while i < memberCount {
        selected.append(CreatureSpawn(position: memberPositions[i], kind: kind))
        kindSelectedCounts[kind] = (kindSelectedCounts[kind] ?? 0) + 1
        i += 1
    }

    return true
}

/// Validate spawn rules against the final stamped world.
/// Rules: "validFloor", "nearLava", "inSlime", "inWater", "onCeiling", "air", "inIce", "inCrystal", "pack", "group", "legendary", "rare", "uncommon".
func satisfiesRules(
    _ rules: [String],
    pos: CellPosition,
    species: CreatureSpecies,
    materialAt: (_ x: Int, _ y: Int) -> Material
) -> Bool {
    for rule in rules {
        switch rule {
        case "validFloor":
            continue
        case "nearLava":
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
            var found = false
            let floorY = pos.y - 1
            for dx in 0..<species.width {
                if materialAt(pos.x + dx, floorY) == .slime { found = true; break }
            }
            if !found { return false }
        case "inWater":
            var found = false
            let floorY = pos.y - 1
            for dx in 0..<species.width {
                if materialAt(pos.x + dx, floorY) == .water { found = true; break }
            }
            if !found { return false }
        case "onCeiling":
            var found = false
            for dx in 0..<species.width {
                let above1 = materialAt(pos.x + dx, pos.y + species.height)
                let above2 = materialAt(pos.x + dx, pos.y + species.height + 1)
                if above1.blocksCharacter || above2.blocksCharacter { found = true; break }
            }
            if !found { return false }
        case "air":
            var open = true
            for dx in 0..<species.width {
                let above3 = materialAt(pos.x + dx, pos.y + species.height + 3)
                if above3.blocksCharacter { open = false; break }
            }
            if !open { return false }
        case "inIce":
            var found = false
            for dy in -2..<(species.height + 2) {
                for dx in -2..<(species.width + 2) {
                    if materialAt(pos.x + dx, pos.y + dy) == .ice { found = true; break }
                }
                if found { break }
            }
            if !found { return false }
        case "inCrystal":
            var found = false
            for dy in -2..<(species.height + 2) {
                for dx in -2..<(species.width + 2) {
                    if materialAt(pos.x + dx, pos.y + dy) == .crystal { found = true; break }
                }
                if found { break }
            }
            if !found { return false }
        case "pack", "group", "legendary", "rare", "uncommon":
            // These are metadata tags, not spatial rules
            continue
        default:
            continue
        }
    }
    return true
}
