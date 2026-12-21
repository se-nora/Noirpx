/// One planned creature of a streamed-world chunk. Its identity is the chunk
/// and its index in `StreamedWorldGenerator.creatureSpawns(in:)`.
public struct StreamedCreatureSpawn: Equatable, Sendable {
    public let kind: Creature.Kind
    /// Bottom-left body cell; the floor row is `cell.y - 1`.
    public let cell: CellPosition
}

/// Creature spawns of the streamed world: a pure function of the run seed and
/// a chunk position, integer-only, reading only the generated terrain in and
/// around that chunk, so a chunk's list never depends on other chunks or on
/// the order chunks are asked for.
///
/// Each chunk has `maxCreatureSpawnsPerChunk` slots, each with its own hashed
/// random stream. A slot draws an anchor cell in the chunk, whose blend picks
/// the roster band (`creatureRosterBand(blend:anchorDraw:)`): the anchor's
/// band, or in a blend zone either of its two bands, the deeper one the more
/// often the deeper the anchor. Then a roll picks a kind by that roster's
/// weight or nothing. A kind is placed on one of the chunk's valid sites for
/// it, drawn uniformly; a slot with no valid site stays empty.
extension StreamedWorldGenerator {
    /// Spawns per chunk at most: the slot count.
    public static let maxCreatureSpawnsPerChunk = 2
    /// Smallest Chebyshev gap, in cells, between a spawn's body and the body
    /// of any `StreamedRun.Start`: the largest rostered detection radius (50,
    /// turretmoth). A body gap above it puts the centres at least D + 3 apart,
    /// outside every detection radius. Territory notice is not bounded by it.
    public static let creatureSafeDistance = 50

    /// Cells around a chunk the spawn rules read (`satisfiesRules` reaches 3
    /// cells sideways and 4 rows above a body that ends on the chunk's top row).
    static let creatureRuleMargin = 4
    /// Hash salt of the slot streams; salts 1...23 and 26 belong to terrain
    /// layers, 25 to territory tiles.
    static let creatureSpawnSalt: UInt64 = 24
    /// Rules a rostered kind may carry: spatial rules only.
    static let creatureSpatialRules: Set<String> = [
        "validFloor", "nearLava", "inSlime", "inWater", "onCeiling", "air", "inIce", "inCrystal",
    ]

    /// Roster of each band, from `CaveBiomeRoster` level `band + 1`, in roster
    /// order.
    static let creatureRosterTable: [[CreatureRosterSlot]] = (0..<bandCount).map { band in
        let roster = CaveBiomeRoster.config(forLevel: band + 1, height: 128).creatureRoster
        let slots = roster.map { entry in
            precondition(entry.spawnRules.allSatisfy { creatureSpatialRules.contains($0) },
                         "band \(band) \(entry.kind) has a rarity or metadata tag: \(entry.spawnRules)")
            let kindSpecies = species(for: entry.kind)
            return CreatureRosterSlot(kind: entry.kind,
                                      weight: Int((256.0 * Double(entry.countBudget) * entry.depthScaling).rounded()),
                                      width: kindSpecies.width, height: kindSpecies.height,
                                      rules: entry.spawnRules, species: kindSpecies)
        }
        precondition(slots.reduce(0) { $0 + $1.weight } < 65_536, "band \(band) roster weights reach 65,536")
        return slots
    }

    /// The creatures planned for `chunk`, in slot order; empty outside
    /// `StreamedWorld.worldChunks`.
    public func creatureSpawns(in chunk: ChunkPosition) -> [StreamedCreatureSpawn] {
        let rolled = creatureSpawnRolls(in: chunk)
        guard !rolled.isEmpty else { return [] }
        return creatureSpawns(in: chunk, rolled: rolled, cells: CreatureCellWindow(generator: self, chunk: chunk))
    }

    /// `simulationChunkContent(at:)` and `creatureSpawns(in:)` of one chunk,
    /// generating its terrain once: when a slot rolls a kind, the chunk's cells
    /// come from the spawn plan's cell window.
    func simulationChunkContentAndCreatureSpawns(
        at position: ChunkPosition
    ) -> (content: ChunkSnapshot, creatureSpawns: [StreamedCreatureSpawn]) {
        let rolled = creatureSpawnRolls(in: position)
        guard !rolled.isEmpty else { return (simulationChunkContent(at: position), []) }
        let cells = CreatureCellWindow(generator: self, chunk: position)
        return (simulationChunkContent(at: position, cells: cells.chunkCells),
                creatureSpawns(in: position, rolled: rolled, cells: cells))
    }

    /// The slots of `chunk` that roll a kind, in slot order, each with its
    /// roster band and its random stream after the roll; empty outside
    /// `StreamedWorld.worldChunks`. Reads no terrain.
    private func creatureSpawnRolls(
        in chunk: ChunkPosition
    ) -> [(entry: CreatureRosterSlot, band: Int, random: SplitMix64)] {
        guard StreamedWorld.worldChunks.contains(chunk) else { return [] }
        let size = SimulationGrid.chunkSize
        var rolled: [(entry: CreatureRosterSlot, band: Int, random: SplitMix64)] = []
        for slot in 0..<Self.maxCreatureSpawnsPerChunk {
            var random = SplitMix64(seed: Self.creatureSlotSeed(seed: seed, chunk: chunk, slot: slot))
            let anchorDraw = random.next()
            let anchor = CellPosition(x: chunk.x * size + Int(anchorDraw & 63),
                                      y: chunk.y * size + Int((anchorDraw >> 6) & 63))
            let rosterBand = Self.creatureRosterBand(blend: bandBlend(atX: anchor.x, depth: -1 - anchor.y),
                                                     anchorDraw: anchorDraw)
            let roll = Int(random.next() >> 48)
            var cumulative = 0
            for entry in Self.creatureRosterTable[rosterBand] {
                cumulative += entry.weight
                if roll < cumulative {
                    rolled.append((entry, rosterBand, random))
                    break
                }
            }
        }
        return rolled
    }

    /// The band whose roster a slot draws from, for an anchor cell with
    /// `blend` and the slot's `anchorDraw` (whose bits 0...11 picked the
    /// anchor): the anchor's band when unmixed, else the deeper band when bits
    /// 16...23 of the draw, a byte no other part of the plan reads, lie below
    /// `deeperWeight`, and the shallower band otherwise. A mixed anchor so
    /// draws the deeper roster with probability `deeperWeight / 256`.
    static func creatureRosterBand(blend: BandBlend, anchorDraw: UInt64) -> Int {
        guard blend.isMixed else { return blend.deeperBand }
        return Int((anchorDraw >> 16) & 0xFF) < blend.deeperWeight ? blend.deeperBand : blend.shallowerBand
    }

    /// Whether a site at `cell` admits a slot of roster band `band`: a mixed
    /// cell admits either band of its blend, any other cell only its own band.
    /// Every cell admits its own band (`band(at:)`), which a mixed cell's
    /// blend holds.
    func creatureSiteAdmits(band: Int, at cell: CellPosition) -> Bool {
        let blend = bandBlend(atX: cell.x, depth: -1 - cell.y)
        return blend.isMixed ? band == blend.shallowerBand || band == blend.deeperBand : band == blend.deeperBand
    }

    /// The spawns of `chunk` for its `rolled` slots, placed on `cells`.
    private func creatureSpawns(in chunk: ChunkPosition,
                                rolled: [(entry: CreatureRosterSlot, band: Int, random: SplitMix64)],
                                cells: CreatureCellWindow) -> [StreamedCreatureSpawn] {
        let exclusion = StartExclusion(generator: self, chunk: chunk)
        var spawns: [StreamedCreatureSpawn] = []
        for var slot in rolled {
            let sites = creatureSpawnSites(for: slot.entry, band: slot.band, chunk: chunk, cells: cells,
                                           exclusion: exclusion, earlier: spawns)
            guard !sites.isEmpty else { continue }
            let site = sites[Int(slot.random.next() % UInt64(sites.count))]
            spawns.append(StreamedCreatureSpawn(kind: slot.entry.kind, cell: site))
        }
        return spawns
    }

    /// Seed of slot `slot`'s random stream in `chunk`.
    static func creatureSlotSeed(seed: UInt64, chunk: ChunkPosition, slot: Int) -> UInt64 {
        var z = seed &+ creatureSpawnSalt &* 0x9e37_79b9_7f4a_7c15
        z ^= UInt64(bitPattern: Int64(chunk.x)) &* 0xbf58_476d_1ce4_e5b9
        z ^= UInt64(bitPattern: Int64(chunk.y)) &* 0x94d0_49bb_1331_11eb
        z ^= UInt64(slot) &* 0xd6e8_feb8_6659_fd93
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        z ^= z >> 31
        return z
    }

    /// Every bottom-left body cell in `chunk` where `entry` of roster `band`
    /// may spawn, row-major from the lowest row: a blocking floor row under
    /// the whole body, an empty body, the site admits `band`
    /// (`creatureSiteAdmits(band:at:)`), body and floor clear of the bodies
    /// and floors of `earlier`, outside the start exclusion, more than
    /// `creatureSafeDistance` from every sanctuary room's `outer`, and the
    /// entry's rules hold.
    ///
    /// A chunk wholly inside `nominalDepths(band:)` skips the admission check:
    /// it may hold mixed cells, but every cell's own band is `band` there, and
    /// every cell admits its own band.
    func creatureSpawnSites(for entry: CreatureRosterSlot, band: Int, chunk: ChunkPosition,
                            cells: CreatureCellWindow, exclusion: StartExclusion,
                            earlier: [StreamedCreatureSpawn]) -> [CellPosition] {
        let size = SimulationGrid.chunkSize
        let minX = chunk.x * size
        let minY = chunk.y * size
        let maxX = minX + size - 1
        let maxY = minY + size - 1
        let width = entry.width
        let height = entry.height
        let nominal = Self.nominalDepths(band: band)
        let checksBand = !(nominal.contains(-1 - maxY) && nominal.contains(-1 - minY))
        let safeDistance = Self.creatureSafeDistance
        let chunkRect = CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
        let rooms = sanctuaries.filter { StartExclusion.gap(chunkRect, $0.outer) <= safeDistance }
        let earlierFootprints = earlier.map { spawn in
            let earlierSpecies = species(for: spawn.kind)
            return CellRect(minX: spawn.cell.x, minY: spawn.cell.y - 1,
                            maxX: spawn.cell.x + earlierSpecies.width - 1,
                            maxY: spawn.cell.y + earlierSpecies.height - 1)
        }
        var sites: [CellPosition] = []
        for y in (minY + 1)...(maxY - height + 1) {
            let corridorCenters = exclusion.corridorCenterRange(bodyMinY: y, height: height)
            for x in minX...(maxX - width + 1) {
                guard (x..<x + width).allSatisfy({ cells.material($0, y - 1).blocksCharacter }),
                      (y..<y + height).allSatisfy({ row in
                          (x..<x + width).allSatisfy { cells.material($0, row) == .empty }
                      }) else { continue }
                let footprint = CellRect(minX: x, minY: y - 1, maxX: x + width - 1, maxY: y + height - 1)
                guard !earlierFootprints.contains(where: {
                    footprint.penetrationX(with: $0) > 0 && footprint.penetrationY(with: $0) > 0
                }) else { continue }
                let site = CellPosition(x: x, y: y)
                if checksBand && !creatureSiteAdmits(band: band, at: site) { continue }
                let body = CellRect(minX: x, minY: y, maxX: x + width - 1, maxY: y + height - 1)
                guard !exclusion.excludes(body, corridorCenters: corridorCenters),
                      !rooms.contains(where: { StartExclusion.gap(body, $0.outer) <= safeDistance }),
                      satisfiesRules(entry.rules, pos: site, species: entry.species,
                                     materialAt: { cells.material($0, $1) }) else { continue }
                sites.append(site)
            }
        }
        return sites
    }
}
