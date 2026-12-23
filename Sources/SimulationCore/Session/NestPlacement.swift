/// Limits of nest placement.
enum NestPlacement {
    /// Most nests one level receives.
    static let maxNestsPerLevel = 5
    /// Chebyshev distance every footprint cell keeps from the spawn cell.
    static let minimumSpawnDistance = 15
    /// Chebyshev distance between two nest centres.
    static let minimumNestSpacing = 12
    /// A nest only offers creatures whose spawn rules ask for nothing else.
    static let eligibleSpawnRules: Set<String> = ["validFloor", "air"]

    /// The roster indices a nest of this configuration offers, ascending.
    static func eligibleRosterIndices(for config: NestKindConfig, in roster: [CreatureRosterEntry]) -> [Int] {
        roster.indices.filter { index in
            config.creatureKinds.contains(roster[index].kind)
                && roster[index].spawnRules.allSatisfy(eligibleSpawnRules.contains)
        }
    }
}

/// Chooses where a level's spawner nests stand, without touching the world.
///
/// A position is the minimum-x, minimum-y cell of the footprint in world
/// coordinates (y up). Once a run uses the result, changing the scan order, the
/// draw order or `NestBiomeConfig` changes the nests a seed generates.
///
/// - Parameters:
///   - seed: The raw run seed, not the level-mixed world generation seed.
///   - width: World width in cells.
///   - height: World height in cells.
///   - layout: The precomputed spawn template layout.
///   - termination: The termination result (for descent/fallLimit).
///   - materialAt: Material lookup for a world cell `(x, y)`.
///   - roster: The biome's creature roster.
///   - biomeBands: A footprint's bottom row must lie in one of these.
///   - creatureSpawns: Creatures already placed; no footprint covers one.
///   - level: Current level index (1-indexed).
///   - biomeName: Display name of the current biome.
/// - Returns: Up to `NestPlacement.maxNestsPerLevel` nests; none when the world
///   has no legal site.
func generateNestSpawns(
    seed: UInt64,
    width: Int,
    height: Int,
    layout: CaveSpawnTemplate.Layout,
    termination: CaveSpawnTemplate.Termination,
    materialAt: (_ x: Int, _ y: Int) -> Material,
    roster: [CreatureRosterEntry],
    biomeBands: [CaveBiomeBand],
    creatureSpawns: [CreatureSpawn],
    level: Int = 1,
    biomeName: String = "surface"
) -> [NestSpawn] {
    guard !roster.isEmpty, width == layout.width, height == layout.height else { return [] }
    let kinds = NestBiomeConfig.kinds(forLevel: level)
        .map { (config: $0, rosterIndices: NestPlacement.eligibleRosterIndices(for: $0, in: roster)) }
        .filter { !$0.rosterIndices.isEmpty }
    guard !kinds.isEmpty else { return [] }

    // One lookup per cell: the world is a dictionary, too slow to ask again for
    // every footprint that covers a cell.
    let openCell: UInt8 = 1
    let floorCell: UInt8 = 2
    var cells = [UInt8](repeating: 0, count: width * height)
    for gy in 0..<height {
        for gx in 0..<width {
            let material = materialAt(layout.worldX(gx), layout.worldY(gy))
            if material == .empty {
                cells[gy * width + gx] = openCell
            } else if material.blocksCharacter && material != .sanctuaryWall {
                cells[gy * width + gx] = floorCell
            }
        }
    }
    for spawn in creatureSpawns {
        let body = species(for: spawn.kind)
        let left = spawn.position.x - layout.originX
        let bottom = spawn.position.y - layout.originY
        for gy in bottom..<(bottom + body.height) where (0..<height).contains(gy) {
            for gx in left..<(left + body.width) where (0..<width).contains(gx) {
                cells[gy * width + gx] &= ~openCell
            }
        }
    }

    let (spawnColumn, spawnRow) = layout.spawnCell
    let fallLimit = min(layout.worldY(spawnRow) - termination.descent - 4, layout.worldY(0))

    // Legal sites of each kind, as grid cells in row-then-column order.
    var sites = [[CellPosition]](repeating: [], count: kinds.count)
    for gy in 1..<height {
        guard layout.worldY(gy) > fallLimit + 2,
              biomeBands.contains(where: { $0.rowRange.contains(gy) }) else { continue }
        for gx in 1..<width {
            guard cells[gy * width + gx] & openCell != 0,
                  cells[(gy - 1) * width + gx] & floorCell != 0 else { continue }
            for (kindIndex, kind) in kinds.enumerated() {
                let size = kind.config.nestKind.size
                let right = gx + size.x - 1
                let top = gy + size.y - 1
                // Inside the border, clear of the descent corridor, away from the spawn.
                guard right <= width - 2, top <= height - 2,
                      right < layout.shaftLeftCol - size.x - 2 || gx > layout.shaftRightCol + size.x + 2,
                      max(gx - spawnColumn, spawnColumn - right,
                          gy - spawnRow, spawnRow - top) >= NestPlacement.minimumSpawnDistance
                else { continue }
                guard (gx...right).allSatisfy({ cells[(gy - 1) * width + $0] & floorCell != 0 }),
                      (gy...top).allSatisfy({ row in
                          (gx...right).allSatisfy { cells[row * width + $0] & openCell != 0 }
                      })
                else { continue }
                sites[kindIndex].append(CellPosition(x: gx, y: gy))
            }
        }
    }

    var rng = SplitMix64(seed: seed ^ stableStringHash("nest/\(level)/\(biomeName)"))
    func draw(_ count: Int) -> Int { Int(rng.next() % UInt64(count)) }

    var nests: [NestSpawn] = []
    while nests.count < NestPlacement.maxNestsPerLevel {
        let open = kinds.indices.filter { !sites[$0].isEmpty }
        guard var chosen = open.first else { break }
        // Five draws per nest: kind, site, interval, cap, nest seed.
        var roll = draw(open.reduce(0) { $0 + kinds[$1].config.weight })
        for index in open {
            chosen = index
            roll -= kinds[index].config.weight
            if roll < 0 { break }
        }
        let config = kinds[chosen].config
        let site = sites[chosen][draw(sites[chosen].count)]
        let interval = config.spawnIntervalTicks.lowerBound + draw(config.spawnIntervalTicks.count)
        let maxAlive = config.maxAliveCreatures.lowerBound + draw(config.maxAliveCreatures.count)
        nests.append(NestSpawn(
            position: CellPosition(x: layout.worldX(site.x), y: layout.worldY(site.y)),
            nestKind: config.nestKind,
            rosterIndices: kinds[chosen].rosterIndices,
            spawnIntervalTicks: interval,
            maxAliveCreatures: maxAlive,
            rngSeed: rng.next()
        ))

        let centreX = site.x + config.nestKind.size.x / 2
        let centreY = site.y + config.nestKind.size.y / 2
        for index in kinds.indices {
            let size = kinds[index].config.nestKind.size
            sites[index].removeAll { other in
                max(abs(other.x + size.x / 2 - centreX), abs(other.y + size.y / 2 - centreY))
                    < NestPlacement.minimumNestSpacing
            }
        }
    }
    return nests
}
