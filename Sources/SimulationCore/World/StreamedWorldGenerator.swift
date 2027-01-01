/// Terrain of the streamed world: a pure function of the run seed and a world
/// cell. It has no mutable state, no caches between calls and no neighbor
/// reads, so any chunk generated in any order, alone or inside a larger
/// rectangle, is identical, and generation chunks meet without seams.
///
/// All arithmetic is integer. Noise is hashed integer value noise on
/// power-of-two lattices with a fixed-point smoothstep, so results are equal
/// on every platform and build.
///
/// Layers, in priority order per cell:
/// 1. A solid border of 8 cells on every side of the world.
/// 2. Sanctuary rooms (`StreamedSanctuary`), one where the guide corridor
///    crosses each band boundary: indestructible shell and empty interior.
/// 3. Carved paths (empty): the spawn room at the top, the guide corridor from
///    top to bottom, and one full-width gallery per depth band.
/// 4. The spawn pad (`spawnPad`): solid rock, one row as wide as the
///    character directly under the spawn room, so that she starts on solid
///    ground in every world. It lies beside the guide corridor, which stays
///    open. A world whose terrain has such a stretch gains no cell.
/// 5. The depth band, from wobbling boundaries near every 4,096 cells of depth.
///    Band b is the biome of `CaveBiomeRoster` level b + 1. Each boundary is
///    the middle of a blend zone `blendWidth` rows tall (`bandBlend(atX:depth:)`)
///    whose pockets belong to either band, more of them to the deeper band the
///    deeper the row.
/// 6. Caverns: open where layered noise is below the band's threshold.
/// 7. Pockets of their owner band's two palette materials (`palettes`) in
///    solid rock away from carved paths and sanctuary rooms. A pocket's owner
///    is its band, or in a blend zone the band its owner noise picks
///    (`pocketOwnerBand(for:atX:depth:)`). Pocket cells are the only cells the
///    generator produces that act every tick, so each band's `pocketAbove`
///    sets the world's tick cost. Two seams of rock keep pockets of different
///    materials apart, the owner seam between the two bands of a blend zone
///    and the material seam between a band's two materials, so no two palette
///    materials touch when the world generates.
/// 8. Solid rock otherwise.
public struct StreamedWorldGenerator: Sendable {
    public let seed: UInt64
    /// The sanctuary room of boundary k (1..<`bandCount`) at index k - 1.
    public let sanctuaries: [StreamedSanctuary]
    /// The pad of layer 4. Nil only in the generator `init(seed:)` plans with,
    /// whose terrain has no pad.
    private let plannedSpawnPad: CellRect?

    /// One depth band per roster biome.
    public static let bandCount = CaveBiomeRoster.allSpecsCount

    /// Display name of each band: its roster biome's name.
    public static let bandNames = palettes.map(\.name)

    /// Temperature of each band's surroundings: its roster biome's.
    private static let bandAmbients = (1...bandCount).map(CaveBiomeRoster.ambientTemperature(forLevel:))

    /// Version of the generated terrain. Any change to the output of
    /// `simulationChunkContent(at:)` bumps it and re-pins
    /// `StreamedWorldGeneratorFingerprintTests`. Streamed run saves
    /// (`StreamedRunCodec`) record it and reject another version, because
    /// they store only the chunks that differ from generation.
    public static let terrainVersion: UInt16 = 8

    // World geometry in cells; depth = -1 - y.
    static let worldWidth = 16_384
    static let worldHeight = 32_768
    static let borderWidth = 8
    static let bandSpacing = worldHeight / bandCount
    /// Simulation chunks per generation-chunk side (512 / 64).
    static let unitsPerGenerationChunk = 8

    // Carved paths.
    static let corridorHalfWidth = 12
    public static let galleryHalfHeight = 12
    /// Depth of a band's gallery center below the band's nominal top
    /// (`bandSpacing * band`), before the meander of -640...640.
    static let galleryCenterOffset = 2_304
    static let spawnRoomDepth = 8...71
    static let spawnRoomHalfWidth = 48
    /// Row of the spawn pad (-73: one below the spawn room's deepest row).
    static let spawnPadRow = -2 - spawnRoomDepth.upperBound
    /// Pockets keep this many cells of rock between them and any carved path.
    static let pocketClearance = 24
    /// Rows of a blend zone: from 64 rows above its boundary to 63 below it
    /// (`blendWeight(offset:)`).
    static let blendWidth = 128
    /// Owner seam: a mixed cell (`BandBlend.isMixed`) whose owner noise `n`
    /// (0...65,535) lies within this distance of `T = deeperWeight * 256`
    /// holds rock; below `T - ownerSeamWidth` its pocket belongs to the deeper
    /// band, at or above `T + ownerSeamWidth` to the shallower one.
    ///
    /// Pockets of different owners are never 8-adjacent. A boundary moves at
    /// most one row per column, so between 8-adjacent cells the offset from
    /// it changes by at most 2 and the weight by at most 5: T changes by at
    /// most 1,280. The owner noise (lattice 128 × 64, smoothstep slope at most
    /// 1.5) changes by at most 768 per column and 1,536 per row, 2,304 in all.
    /// Two 8-adjacent mixed cells with different owners need noises more
    /// than 2 * 2,048 - 1,280 = 2,816 apart: impossible. A mixed cell beside
    /// an unmixed one of the shallower band has T <= 1,280, so
    /// `n < T - 2,048` cannot hold and its owner is never the deeper band;
    /// beside the deeper band T >= 64,256 and `n >= T + 2,048` cannot hold.
    /// Cells of one owner keep its two materials apart by the material seam.
    static let ownerSeamWidth = 2_048
    /// Material seam: pocket selectors within this distance of the owner
    /// band's `primaryBelow` hold rock. The selector changes by at most about
    /// 2,304 between 8-adjacent cells, less than twice this, so a band's two
    /// pocket materials are never 8-adjacent.
    static let materialSeamWidth = 1_280

    /// Cavern threshold per band: a cell is open when its density is below it.
    static let openBelow = [29_500, 29_500, 29_500, 29_500, 29_500, 29_500, 29_500, 29_500]
    /// Pocket threshold per band: a cell is a pocket when its pocket noise is
    /// above its owner band's threshold. Sized so a simulated region stays within
    /// `StreamedWorld.maxActingCellsInSimulatedRegion` acting cells once each
    /// band's generated count is charged its reaction growth, while most views
    /// along every gallery still show the band's pockets
    /// (`StreamedWorldContentBudgetTests`). Bands 1 and 6 have the highest
    /// thresholds because their primary is lava, which sets fire to every
    /// empty neighbor each turn and cools only over about 120,000 processed
    /// turns. Bands 2...5 share one value, so the palette share across their
    /// boundaries follows the owner alone.
    static let pocketAbove = [58_000, 61_500, 58_925, 58_925, 58_925, 58_925, 60_750, 59_750]

    /// The pocket materials of one band, derived from its roster biome.
    struct BandPalette: Equatable, Sendable {
        let name: String
        let primary: Material
        let secondary: Material
        /// Pocket selectors (0...65,535) below this, less the material seam,
        /// hold `primary`; selectors at or above it plus the seam hold
        /// `secondary`. Splits the selector range by the two scores.
        let primaryBelow: Int
    }

    /// One palette per band, built once from `CaveBiomeRoster`.
    static let palettes = (0..<bandCount).map { band in palette(band: band) }

    /// The bands a cell's pocket may belong to and its weight toward the
    /// deeper one (0...256). A mixed cell lies in the blend zone of boundary
    /// `deeperBand` between `shallowerBand` (`deeperBand - 1`) and
    /// `deeperBand`; any other cell carries its hard band (`band(atX:depth:)`)
    /// as both bands with weight 256.
    struct BandBlend: Equatable, Sendable {
        let shallowerBand: Int
        let deeperBand: Int
        let deeperWeight: Int
        var isMixed: Bool { deeperWeight > 0 && deeperWeight < 256 }
    }

    /// One value-noise layer: lattice spacing `1 << shiftX` by `1 << shiftY`.
    struct Layer {
        let salt: UInt64
        let shiftX: Int
        let shiftY: Int
    }

    static let corridorMeander = Layer(salt: 1, shiftX: 11, shiftY: 0)
    /// Salts 2...5 for bands 0...3 and 16...19 for bands 4...7: 10...15
    /// belong to the density, pocket and selector layers.
    static let galleryMeanders = (0..<bandCount).map { band in
        Layer(salt: UInt64(band < 4 ? 2 + band : 12 + band), shiftX: 11, shiftY: 0)
    }
    /// Band boundary wobble for k = 1..<bandCount (index 0 unused); salts
    /// 6...9 for k < 4 and 20...23 above.
    static let bandWobbles = (0..<bandCount).map { k in
        Layer(salt: UInt64(k < 4 ? 6 + k : 16 + k), shiftX: 10, shiftY: 0)
    }
    static let densityCoarse = Layer(salt: 10, shiftX: 8, shiftY: 7)
    static let densityMedium = Layer(salt: 11, shiftX: 6, shiftY: 5)
    static let densityFine = Layer(salt: 12, shiftX: 4, shiftY: 3)
    static let pocketCoarse = Layer(salt: 13, shiftX: 5, shiftY: 3)
    static let pocketFine = Layer(salt: 14, shiftX: 3, shiftY: 2)
    static let pocketSelector = Layer(salt: 15, shiftX: 7, shiftY: 6)
    /// Salt 26: 24 and 25 belong to the creature slot and territory tile
    /// streams.
    static let pocketOwner = Layer(salt: 26, shiftX: 7, shiftY: 6)

    public init(seed: UInt64) {
        let terrain = StreamedWorldGenerator(seed: seed, sanctuaries: [], plannedSpawnPad: nil)
        self.init(seed: seed, sanctuaries: (1..<Self.bandCount).map { terrain.sanctuary(boundary: $0) },
                  plannedSpawnPad: terrain.planSpawnPad())
    }

    init(seed: UInt64, sanctuaries: [StreamedSanctuary], plannedSpawnPad: CellRect?) {
        self.seed = seed
        self.sanctuaries = sanctuaries
        self.plannedSpawnPad = plannedSpawnPad
    }

    // MARK: - Spawn pad

    /// The rock the character starts on: one row, as wide as she is, directly
    /// under the spawn room.
    var spawnPad: CellRect {
        guard let plannedSpawnPad else { preconditionFailure("the planning generator of seed \(seed) has no spawn pad") }
        return plannedSpawnPad
    }

    /// The pad for this generator's terrain, which holds none yet.
    private func planSpawnPad() -> CellRect {
        let row = Self.spawnPadRow
        let centerX = spawnCenterX
        let floor = CellRect(minX: centerX - Self.spawnRoomHalfWidth, minY: row,
                             maxX: centerX + Self.spawnRoomHalfWidth, maxY: row)
        let width = FixtureCharacter.width
        let minX = Self.spawnPadMinX(blocking: materials(in: floor).map(\.blocksCharacter), minX: floor.minX,
                                     width: width, centerX: centerX, corridorX: corridorCenterX(atY: row))
        guard let minX else { preconditionFailure("seed \(seed) leaves no room for a spawn pad beside the corridor") }
        return CellRect(minX: minX, minY: row, maxX: minX + width - 1, maxY: row)
    }

    /// Left column of the pad: the fewest cells to add, then nearest the
    /// room's center, then leftmost. `blocking[i]` tells whether the floor row
    /// blocks the character at column `minX + i`. Every column of the pad lies
    /// in that row and outside the guide corridor; nil when none fits.
    static func spawnPadMinX(blocking: [Bool], minX: Int, width: Int, centerX: Int, corridorX: Int) -> Int? {
        var best: (key: (Int, Int, Int), x: Int)?
        for x in stride(from: minX, through: minX + blocking.count - width, by: 1) {
            let columns = x..<x + width
            guard columns.allSatisfy({ abs($0 - corridorX) > corridorHalfWidth }) else { continue }
            let key = (columns.count { !blocking[$0 - minX] }, abs(x + width / 2 - centerX), x)
            if best.map({ key < $0.key }) ?? true {
                best = (key, x)
            }
        }
        return best?.x
    }

    // MARK: - Public queries

    /// The material of one cell (reference path).
    public func material(at cell: CellPosition) -> Material {
        let x = cell.x
        let y = cell.y
        let depth = -1 - y
        if Self.isBorder(x: x, depth: depth) { return .solid }
        let corridorX = corridorCenterX(atY: y)
        let room = sanctuary(nearDepth: depth)
        if let room, room.outer.contains(cell) {
            return room.material(atX: x, depth: depth, corridorX: corridorX)
        }
        let galleryYs = (0..<Self.bandCount).map { galleryCenterY(band: $0, atX: x) }
        if Self.isCarved(x: x, y: y, depth: depth, corridorX: corridorX, spawnX: spawnCenterX,
                         galleryYs: galleryYs) {
            return .empty
        }
        if let plannedSpawnPad, plannedSpawnPad.contains(cell) { return .solid }
        let band = band(atX: x, depth: depth)
        let density = Self.density(coarse: noise(x, y, Self.densityCoarse), medium: noise(x, y, Self.densityMedium),
                                   fine: noise(x, y, Self.densityFine))
        if density < Self.openBelow[band] { return .empty }
        guard !(room?.pocketExclusion.contains(cell) ?? false),
              Self.isPocketEligible(x: x, y: y, depth: depth, corridorX: corridorX,
                                    spawnX: spawnCenterX, galleryYs: galleryYs) else { return .solid }
        let pocket = Self.pocket(coarse: noise(x, y, Self.pocketCoarse), fine: noise(x, y, Self.pocketFine))
        guard let owner = pocketOwnerBand(for: bandBlend(atX: x, depth: depth, hardBand: band), atX: x, depth: depth),
              pocket > Self.pocketAbove[owner] else { return .solid }
        return Self.pocketMaterial(Self.palettes[owner], selector: noise(x, y, Self.pocketSelector))
    }

    /// Materials of every cell in `rect`, row-major with index
    /// `(y - minY) * width + (x - minX)`; equal to `material(at:)` per cell.
    public func materials(in rect: CellRect) -> [Material] {
        let width = rect.maxX - rect.minX + 1
        let height = rect.maxY - rect.minY + 1
        precondition(width > 0 && height > 0, "empty rect")
        let spawnX = spawnCenterX
        let openBelow = Self.openBelow
        let pocketAbove = Self.pocketAbove
        let palettes = Self.palettes
        // A cell at depth d lies in band d / bandSpacing - 1 or d / bandSpacing,
        // and only the gallery of band d / bandSpacing comes within carving or
        // clearance distance of it, so the rect needs only the bands from one
        // above its shallowest row's to one below its deepest row's.
        let firstBand = min(max(0, (-1 - rect.maxY) / Self.bandSpacing - 1), Self.bandCount - 1)
        let lastBand = max(firstBand, min(Self.bandCount - 1, (-1 - rect.minY) / Self.bandSpacing + 1))
        let candidateCount = lastBand - firstBand + 1
        let minimumPocketAbove = pocketAbove[firstBand...lastBand].min() ?? 0
        // Rooms lie 4,096 rows apart, so at most one reaches a row.
        let rooms = sanctuaries.filter { room in
            let reach = room.pocketExclusion
            return reach.minX <= rect.maxX && reach.maxX >= rect.minX && reach.minY <= rect.maxY
                && reach.maxY >= rect.minY
        }

        // Per-column inputs: the candidate bands' gallery rows, and their top
        // boundaries followed by the last one's bottom boundary.
        let boundaryCount = candidateCount + 1
        var galleryYs = [Int](repeating: 0, count: width * candidateCount)
        var bandBoundaries = [Int](repeating: 0, count: width * boundaryCount)
        for column in 0..<width {
            let x = rect.minX + column
            for index in 0..<candidateCount {
                galleryYs[column * candidateCount + index] = galleryCenterY(band: firstBand + index, atX: x)
            }
            for index in 0..<boundaryCount {
                bandBoundaries[column * boundaryCount + index] = bandBoundaryDepth(firstBand + index, atX: x)
            }
        }
        // Per candidate boundary (index 1..<candidateCount is boundary
        // firstBand + index): the depths of the rows its blend zone reaches in
        // some column. A mixed cell at depth d lies in the zone of boundary
        // d / bandSpacing, a candidate boundary.
        let halfBlend = Self.blendWidth / 2
        var blendDepths = [Range<Int>](repeating: 0..<0, count: candidateCount)
        for index in 1..<candidateCount {
            var shallowest = Int.max
            var deepest = Int.min
            for column in 0..<width {
                let boundary = bandBoundaries[column * boundaryCount + index]
                shallowest = min(shallowest, boundary)
                deepest = max(deepest, boundary)
            }
            blendDepths[index] = (shallowest - halfBlend)..<(deepest + halfBlend)
        }
        var densityCoarse = RectLayer(Self.densityCoarse, seed: seed, rect: rect)
        var densityMedium = RectLayer(Self.densityMedium, seed: seed, rect: rect)
        var densityFine = RectLayer(Self.densityFine, seed: seed, rect: rect)
        var pocketCoarse = RectLayer(Self.pocketCoarse, seed: seed, rect: rect)
        var pocketFine = RectLayer(Self.pocketFine, seed: seed, rect: rect)
        var pocketSelector = RectLayer(Self.pocketSelector, seed: seed, rect: rect)
        // Built on the first blend-zone row that may hold a pocket.
        var pocketOwner: RectLayer?

        var result = [Material](repeating: .solid, count: width * height)
        for row in 0..<height {
            let y = rect.minY + row
            let depth = -1 - y
            let corridorX = corridorCenterX(atY: y)
            let inSpawnRows = Self.spawnRoomDepth.contains(depth)
            let inSpawnClearanceRows = depth <= Self.spawnRoomDepth.upperBound + Self.pocketClearance
            let room = rooms.first { $0.pocketExclusion.minY <= y && y <= $0.pocketExclusion.maxY }
            let roomColumns = room.flatMap { room in
                room.outer.minY <= y && y <= room.outer.maxY ? room.outer.minX...room.outer.maxX : nil
            }
            let roomClearanceColumns = room.map { $0.pocketExclusion.minX...$0.pocketExclusion.maxX }
            densityCoarse.prepareRow(y)
            densityMedium.prepareRow(y)
            densityFine.prepareRow(y)
            pocketCoarse.prepareRow(y)
            pocketFine.prepareRow(y)
            // Interpolation stays within its lattice values, so a row whose
            // largest possible pocket noise is at or below every band's
            // threshold holds no pocket; it skips the pocket noise.
            let rowMayHoldPocket = Self.pocket(coarse: pocketCoarse.rowMaximum, fine: pocketFine.rowMaximum)
                > minimumPocketAbove
            if rowMayHoldPocket {
                pocketSelector.prepareRow(y)
            }
            // The candidate index of the boundary whose blend zone this row
            // lies in, if any.
            let blendBoundary = depth >> 12
            let blendIndex = blendBoundary - firstBand
            let rowBlendIndex: Int? = (1..<candidateCount).contains(blendIndex)
                && blendDepths[blendIndex].contains(depth) ? blendIndex : nil
            if rowMayHoldPocket, rowBlendIndex != nil {
                if pocketOwner == nil {
                    pocketOwner = RectLayer(Self.pocketOwner, seed: seed, rect: rect)
                }
                pocketOwner?.prepareRow(y)
            }
            let rowBase = row * width
            for column in 0..<width {
                let x = rect.minX + column
                if Self.isBorder(x: x, depth: depth) { continue }
                if let room, let columns = roomColumns, columns.contains(x) {
                    result[rowBase + column] = room.material(atX: x, depth: depth, corridorX: corridorX)
                    continue
                }
                // The same tests as `isCarved` and `isPocketEligible`, with the
                // galleries reduced to the nearest one.
                let galleryBase = column * candidateCount
                var galleryDistance = Int.max
                for index in 0..<candidateCount {
                    galleryDistance = min(galleryDistance, abs(y - galleryYs[galleryBase + index]))
                }
                let spawnDistance = abs(x - spawnX)
                let corridorDistance = abs(x - corridorX)
                if (inSpawnRows && spawnDistance <= Self.spawnRoomHalfWidth)
                    || corridorDistance <= Self.corridorHalfWidth
                    || galleryDistance <= Self.galleryHalfHeight {
                    result[rowBase + column] = .empty
                    continue
                }
                let boundaryBase = column * boundaryCount
                var band = firstBand
                for index in 1..<candidateCount where depth >= bandBoundaries[boundaryBase + index] {
                    band += 1
                }
                let density = Self.density(coarse: densityCoarse.value(column), medium: densityMedium.value(column),
                                           fine: densityFine.value(column))
                if density < openBelow[band] {
                    result[rowBase + column] = .empty
                    continue
                }
                if !rowMayHoldPocket
                    || (roomClearanceColumns?.contains(x) ?? false)
                    || (inSpawnClearanceRows && spawnDistance <= Self.spawnRoomHalfWidth + Self.pocketClearance)
                    || corridorDistance <= Self.corridorHalfWidth + Self.pocketClearance
                    || galleryDistance <= Self.galleryHalfHeight + Self.pocketClearance {
                    continue
                }
                let pocket = Self.pocket(coarse: pocketCoarse.value(column), fine: pocketFine.value(column))
                var owner = band
                if let blendIndex = rowBlendIndex {
                    let blend = Self.bandBlend(boundary: blendBoundary,
                                               offset: depth - bandBoundaries[boundaryBase + blendIndex],
                                               hardBand: band)
                    if blend.isMixed {
                        // No pocket under both bands' thresholds, whichever owns the cell.
                        guard pocket > min(pocketAbove[blend.shallowerBand], pocketAbove[blend.deeperBand]),
                              let ownerNoise = pocketOwner?.value(column),
                              let mixedOwner = Self.ownerBand(of: blend, ownerNoise: ownerNoise) else { continue }
                        owner = mixedOwner
                    }
                }
                guard pocket > pocketAbove[owner] else { continue }
                result[rowBase + column] = Self.pocketMaterial(palettes[owner], selector: pocketSelector.value(column))
            }
        }
        if let pad = plannedSpawnPad, pad.minX <= rect.maxX, pad.maxX >= rect.minX,
           pad.minY <= rect.maxY, pad.maxY >= rect.minY {
            for y in max(pad.minY, rect.minY)...min(pad.maxY, rect.maxY) {
                for x in max(pad.minX, rect.minX)...min(pad.maxX, rect.maxX) {
                    result[(y - rect.minY) * width + (x - rect.minX)] = .solid
                }
            }
        }
        return result
    }

    /// One simulation chunk: generated cells, each cell's
    /// `initialThermalState(ambient:)` in its tile, and zero motion.
    public func simulationChunkContent(at position: ChunkPosition) -> ChunkSnapshot {
        let size = SimulationGrid.chunkSize
        return simulationChunkContent(at: position,
                                      cells: materials(in: CellRect(minX: position.x * size, minY: position.y * size,
                                                                    maxX: position.x * size + size - 1,
                                                                    maxY: position.y * size + size - 1)))
    }

    /// The simulation chunk at `position` from its generated `cells`
    /// (row-major from the lowest row).
    func simulationChunkContent(at position: ChunkPosition, cells: [Material]) -> ChunkSnapshot {
        precondition(cells.count == SimulationGrid.cellCount, "a chunk holds \(SimulationGrid.cellCount) cells")
        return ChunkSnapshot(position: position, cells: cells,
                             thermalStates: tileAmbients(of: position).startStates(of: cells))
    }

    /// The ambient temperatures of the tiles of the chunk at `position`.
    func tileAmbients(of position: ChunkPosition) -> TileAmbients {
        AmbientField.streamedBands(self).tileAmbients(of: position)
    }

    /// The guide corridor's center column at row `y`.
    public func corridorCenterX(atY y: Int) -> Int {
        Self.worldWidth / 2 + Self.meanderOffset(meander(y, Self.corridorMeander))
    }

    /// The gallery center row of `band` at column `x`. Returns a cell y
    /// coordinate (`y = -1 - depth`), not a depth.
    public func galleryCenterY(band: Int, atX x: Int) -> Int {
        let centerDepth = Self.bandSpacing * band + Self.galleryCenterOffset
            + Self.meanderOffset(meander(x, Self.galleryMeanders[band]))
        return -1 - centerDepth
    }

    /// The cell depths (`-1 - y`) that lie in `band` at every column: clear of
    /// the wobbling band boundaries and of the border. A boundary k lies at
    /// depth `bandSpacing * k + 64 ... bandSpacing * k + 448` (256 - 192 plus a
    /// wobble of 0...384), so band k starts below the deepest boundary k and
    /// ends above the shallowest boundary k + 1.
    public static func nominalDepths(band: Int) -> ClosedRange<Int> {
        precondition((0..<bandCount).contains(band), "band \(band) outside 0..<\(bandCount)")
        let shallowest = band == 0 ? borderWidth : bandSpacing * band + 448
        let deepest = band == bandCount - 1 ? worldHeight - 1 - borderWidth : bandSpacing * (band + 1) + 63
        return shallowest...deepest
    }

    /// The depth band of `cell`: 0 above the world, `bandCount - 1` below it.
    public func band(at cell: CellPosition) -> Int {
        band(atX: cell.x, depth: -1 - cell.y)
    }

    /// The temperature of the surroundings at `cell`: that of its band. Reads
    /// the noise of a band boundary only within the boundary's reach
    /// (`nominalDepths(band:)`).
    func ambientTemperature(at cell: CellPosition) -> Int16 {
        let depth = max(0, min(-1 - cell.y, Self.worldHeight - 1))
        let nominal = depth / Self.bandSpacing
        let offset = depth % Self.bandSpacing
        if nominal == 0 || offset >= 448 { return Self.bandAmbients[nominal] }
        if offset < 64 { return Self.bandAmbients[nominal - 1] }
        return Self.bandAmbients[band(at: cell)]
    }

    /// The roster biome name of the band `cell` lies in.
    public func biomeName(at cell: CellPosition) -> String {
        Self.bandNames[band(at: cell)]
    }

    /// The index of the sanctuary room whose interior holds `cell`, if any.
    public func sanctuaryIndex(containing cell: CellPosition) -> Int? {
        guard let room = sanctuary(nearDepth: -1 - cell.y), room.interior.contains(cell) else { return nil }
        return room.index
    }

    /// The pocket materials of `band`: its palette's primary, then secondary.
    public static func pocketMaterials(band: Int) -> [Material] {
        precondition((0..<bandCount).contains(band), "band \(band) outside 0..<\(bandCount)")
        return [palettes[band].primary, palettes[band].secondary]
    }

    /// Generated cells in `rect` whose material acts every tick (the pocket
    /// cells): the acting-cell load the generator hands the simulation.
    public func actingCellCount(in rect: CellRect) -> Int {
        materials(in: rect).reduce(0) { $0 + (MaterialBehavior.acts(for: $1) ? 1 : 0) }
    }

    /// The 512 × 512 generation chunk (gx, gy), row-major from its lowest row,
    /// assembled from its 64 independently generated simulation chunks.
    func generationChunkCells(gx: Int, gy: Int) -> [Material] {
        let units = Self.unitsPerGenerationChunk
        let size = SimulationGrid.chunkSize
        let width = units * size
        var result = [Material](repeating: .empty, count: width * width)
        for unitY in 0..<units {
            for unitX in 0..<units {
                let minX = (gx * units + unitX) * size
                let minY = (gy * units + unitY) * size
                let cells = materials(in: CellRect(minX: minX, minY: minY, maxX: minX + size - 1, maxY: minY + size - 1))
                for localY in 0..<size {
                    let destination = (unitY * size + localY) * width + unitX * size
                    for localX in 0..<size {
                        result[destination + localX] = cells[localY * size + localX]
                    }
                }
            }
        }
        return result
    }

    /// The depth band (0..<`bandCount`) of a cell: the number of band
    /// boundaries at or above `depth` at column `x`.
    func band(atX x: Int, depth: Int) -> Int {
        var band = 0
        for k in 1..<Self.bandCount where depth >= bandBoundaryDepth(k, atX: x) {
            band += 1
        }
        return band
    }

    /// The blend of the cell at column `x` and `depth`: mixed between bands
    /// k - 1 and k inside the blend zone of boundary k = depth / `bandSpacing`
    /// (every boundary k lies at depth `bandSpacing * k + 64 ...
    /// bandSpacing * k + 448`, so its mixed cells do too, within 63 rows),
    /// else the cell's hard band.
    func bandBlend(atX x: Int, depth: Int) -> BandBlend {
        bandBlend(atX: x, depth: depth, hardBand: band(atX: x, depth: depth))
    }

    /// The weight toward the deeper band (0...256) of a cell `offset` rows
    /// below its boundary: 0 down to 64 rows above it, 128 on it, 256 from 63
    /// rows below it, rising at most 3 per row in between.
    static func blendWeight(offset: Int) -> Int {
        let half = blendWidth / 2
        if offset < -half { return 0 }
        if offset <= 0 { return 128 + 128 / half * offset }
        if offset < half { return 128 + offset * 128 / (half - 1) }
        return 256
    }

    /// The band a pocket of a cell with `blend` belongs to: its hard band when
    /// unmixed, else the band its owner noise picks, or nil on the owner seam.
    func pocketOwnerBand(for blend: BandBlend, atX x: Int, depth: Int) -> Int? {
        guard blend.isMixed else { return blend.deeperBand }
        return Self.ownerBand(of: blend, ownerNoise: noise(x, -1 - depth, Self.pocketOwner))
    }

    private func bandBlend(atX x: Int, depth: Int, hardBand: Int) -> BandBlend {
        let k = depth >> 12
        guard (1..<Self.bandCount).contains(k) else {
            return BandBlend(shallowerBand: hardBand, deeperBand: hardBand, deeperWeight: 256)
        }
        return Self.bandBlend(boundary: k, offset: depth - bandBoundaryDepth(k, atX: x), hardBand: hardBand)
    }

    /// The blend of a cell `offset` rows below boundary `k`, whose hard band
    /// is `hardBand`.
    private static func bandBlend(boundary k: Int, offset: Int, hardBand: Int) -> BandBlend {
        let weight = blendWeight(offset: offset)
        guard weight > 0 && weight < 256 else {
            return BandBlend(shallowerBand: hardBand, deeperBand: hardBand, deeperWeight: 256)
        }
        return BandBlend(shallowerBand: k - 1, deeperBand: k, deeperWeight: weight)
    }

    /// The owner of a mixed cell from its owner noise (`ownerSeamWidth`).
    private static func ownerBand(of blend: BandBlend, ownerNoise: Int) -> Int? {
        let threshold = blend.deeperWeight * 256
        if ownerNoise < threshold - ownerSeamWidth { return blend.deeperBand }
        if ownerNoise >= threshold + ownerSeamWidth { return blend.shallowerBand }
        return nil
    }

    // MARK: - Layers

    private var spawnCenterX: Int { corridorCenterX(atY: -41) }

    /// Depths below `bandSpacing * k` a room of boundary k and its pocket
    /// clearance can reach: crossing depths 64...448 less 58 and plus 59 rows.
    static let sanctuaryReachDepths = 6...507

    /// The room whose pocket clearance can reach `depth`: the room of
    /// boundary `depth / bandSpacing` when `depth` lies in its reach rows.
    private func sanctuary(nearDepth depth: Int) -> StreamedSanctuary? {
        let k = depth >> 12
        guard (1..<Self.bandCount).contains(k), Self.sanctuaryReachDepths.contains(depth & 4_095) else { return nil }
        return sanctuaries[k - 1]
    }

    /// The room of boundary `k`: its crossing depth is the first depth from
    /// the boundary's shallowest reach (`bandSpacing * k + 64`) at or below
    /// the boundary at the corridor. The boundary reaches at most
    /// `bandSpacing * k + 448`, so the scan ends there.
    private func sanctuary(boundary k: Int) -> StreamedSanctuary {
        let reach = (Self.bandSpacing * k + 64)...(Self.bandSpacing * k + 448)
        guard let crossing = reach.first(where: { depth in
            depth >= bandBoundaryDepth(k, atX: corridorCenterX(atY: -1 - depth))
        }) else {
            preconditionFailure("boundary \(k) lies below \(reach.upperBound)")
        }
        return StreamedSanctuary(index: k - 1, crossingDepth: crossing,
                                 centerX: corridorCenterX(atY: -1 - crossing),
                                 undercroftExitX: corridorCenterX(
                                    atY: -1 - (crossing + StreamedSanctuary.undercroftExitOffset)))
    }

    /// Depth of the boundary between bands k - 1 and k at column `x`; inside
    /// the generation-chunk row at depth [4,096k, 4,096k + 511]. A cell at
    /// this depth or deeper lies in band k. The world's top (k = 0) is
    /// `Int.min` and its bottom (k = `bandCount`) `Int.max`.
    public func bandBoundaryDepth(_ k: Int, atX x: Int) -> Int {
        if k == 0 { return Int.min }
        if k == Self.bandCount { return Int.max }
        return Self.bandSpacing * k + 256 + ((meander(x, Self.bandWobbles[k]) * 385) >> 16) - 192
    }

    private static func isBorder(x: Int, depth: Int) -> Bool {
        x < borderWidth || x > worldWidth - 1 - borderWidth
            || depth < borderWidth || depth > worldHeight - 1 - borderWidth
    }

    private static func isCarved(x: Int, y: Int, depth: Int, corridorX: Int, spawnX: Int,
                                 galleryYs: [Int]) -> Bool {
        if spawnRoomDepth.contains(depth) && abs(x - spawnX) <= spawnRoomHalfWidth { return true }
        if abs(x - corridorX) <= corridorHalfWidth { return true }
        for galleryY in galleryYs where abs(y - galleryY) <= galleryHalfHeight {
            return true
        }
        return false
    }

    private static func isPocketEligible(x: Int, y: Int, depth: Int, corridorX: Int, spawnX: Int,
                                         galleryYs: [Int]) -> Bool {
        if depth <= spawnRoomDepth.upperBound + pocketClearance
            && abs(x - spawnX) <= spawnRoomHalfWidth + pocketClearance { return false }
        if abs(x - corridorX) <= corridorHalfWidth + pocketClearance { return false }
        for galleryY in galleryYs where abs(y - galleryY) <= galleryHalfHeight + pocketClearance {
            return false
        }
        return true
    }

    /// Cavern density in 0...65,535 from its three octaves. The medium octave
    /// carries half the weight, so the open fraction of a 512 × 512 chunk
    /// varies less than the coarse caverns alone would make it.
    private static func density(coarse: Int, medium: Int, fine: Int) -> Int {
        (2 * coarse + 4 * medium + 2 * fine) >> 3
    }

    /// Pocket noise in 0...65,535 from its two octaves.
    private static func pocket(coarse: Int, fine: Int) -> Int {
        (3 * coarse + fine) >> 2
    }

    /// The material of a pocket cell owned by `palette`'s band: rock on the
    /// material seam, else the palette material its `selector` picks.
    private static func pocketMaterial(_ palette: BandPalette, selector: Int) -> Material {
        if selector < palette.primaryBelow - materialSeamWidth { return palette.primary }
        if selector >= palette.primaryBelow + materialSeamWidth { return palette.secondary }
        return .solid
    }

    /// The palette of `band` from the roster biome of level `band + 1`: each
    /// material scores the sum of `multiplier * 100`, rounded, over the
    /// biome's three sub-bands that may place it (`maxPlacements` not 0). The
    /// two highest scores are the primary and the secondary, ties to the lower
    /// raw value, and `primaryBelow` splits the selector range by them.
    private static func palette(band: Int) -> BandPalette {
        let config = CaveBiomeRoster.config(forLevel: band + 1, height: 128)
        var scores = [Int](repeating: 0, count: Int(UInt8.max) + 1)
        for subBand in config.bands {
            for material in Material.allCases {
                guard let density = subBand.densities[material], density.maxPlacements != 0 else { continue }
                scores[Int(material.rawValue)] += Int((density.multiplier * 100).rounded())
            }
        }
        let ranked = Material.allCases
            .filter { scores[Int($0.rawValue)] > 0 }
            .sorted { first, second in
                let firstScore = scores[Int(first.rawValue)]
                let secondScore = scores[Int(second.rawValue)]
                return firstScore != secondScore ? firstScore > secondScore : first.rawValue < second.rawValue
            }
        precondition(ranked.count >= 2, "band \(band) biome places fewer than two materials")
        let primaryScore = scores[Int(ranked[0].rawValue)]
        let secondaryScore = scores[Int(ranked[1].rawValue)]
        return BandPalette(name: CaveBiomeRoster.biomeName(forLevel: band + 1), primary: ranked[0],
                           secondary: ranked[1],
                           primaryBelow: 65_536 * primaryScore / (primaryScore + secondaryScore))
    }

    /// Maps a meander value (0...65,535) to an offset in -640...640.
    private static func meanderOffset(_ value: Int) -> Int {
        ((value * 1_281) >> 16) - 640
    }

    // MARK: - Integer value noise

    /// Lattice value in 0...65,535.
    static func latticeValue(seed: UInt64, salt: UInt64, _ ix: Int, _ iy: Int) -> Int {
        var z = seed &+ salt &* 0x9e37_79b9_7f4a_7c15
        z ^= UInt64(bitPattern: Int64(ix)) &* 0xbf58_476d_1ce4_e5b9
        z ^= UInt64(bitPattern: Int64(iy)) &* 0x94d0_49bb_1331_11eb
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        z ^= z >> 31
        return Int(z >> 48)
    }

    /// Smoothstep weight in 0..<65,536 of the in-cell offset `f` on a
    /// `1 << shift` lattice.
    static func smoothWeight(_ f: Int, shift: Int) -> Int {
        let u = shift == 0 ? 0 : f << (16 - shift)
        return (u * u * (196_608 - 2 * u)) >> 32
    }

    static func lerp(_ a: Int, _ b: Int, _ s: Int) -> Int {
        a + (((b - a) * s) >> 16)
    }

    /// 1D value noise along one coordinate (`iy = 0`).
    private func meander(_ t: Int, _ layer: Layer) -> Int {
        let it = t >> layer.shiftX
        let s = Self.smoothWeight(t & ((1 << layer.shiftX) - 1), shift: layer.shiftX)
        return Self.lerp(Self.latticeValue(seed: seed, salt: layer.salt, it, 0),
                         Self.latticeValue(seed: seed, salt: layer.salt, it + 1, 0), s)
    }

    /// 2D value noise: interpolated along y first, then along x.
    private func noise(_ x: Int, _ y: Int, _ layer: Layer) -> Int {
        let ix = x >> layer.shiftX
        let iy = y >> layer.shiftY
        let sx = Self.smoothWeight(x & ((1 << layer.shiftX) - 1), shift: layer.shiftX)
        let sy = Self.smoothWeight(y & ((1 << layer.shiftY) - 1), shift: layer.shiftY)
        let left = Self.lerp(Self.latticeValue(seed: seed, salt: layer.salt, ix, iy),
                             Self.latticeValue(seed: seed, salt: layer.salt, ix, iy + 1), sy)
        let right = Self.lerp(Self.latticeValue(seed: seed, salt: layer.salt, ix + 1, iy),
                              Self.latticeValue(seed: seed, salt: layer.salt, ix + 1, iy + 1), sy)
        return Self.lerp(left, right, sx)
    }

    /// One noise layer over a rectangle: lattice values and column weights are
    /// computed once; `prepareRow` interpolates the lattice columns along y,
    /// and `value` interpolates along x. Bit-equal to `noise(_:_:_:)`.
    struct RectLayer {
        private let layer: Layer
        private let latticeMinX: Int
        private let latticeMinY: Int
        private let latticeWidth: Int
        private let lattice: [Int]
        private let columnIndex: [Int]
        private let columnWeight: [Int]
        private var line: [Int]
        /// The largest value of the prepared row: no `value` exceeds it.
        private(set) var rowMaximum = 0

        init(_ layer: Layer, seed: UInt64, rect: CellRect) {
            self.layer = layer
            latticeMinX = rect.minX >> layer.shiftX
            latticeMinY = rect.minY >> layer.shiftY
            latticeWidth = (rect.maxX >> layer.shiftX) - latticeMinX + 2
            let latticeHeight = (rect.maxY >> layer.shiftY) - latticeMinY + 2
            var lattice = [Int](repeating: 0, count: latticeWidth * latticeHeight)
            for row in 0..<latticeHeight {
                for column in 0..<latticeWidth {
                    lattice[row * latticeWidth + column] = StreamedWorldGenerator.latticeValue(
                        seed: seed, salt: layer.salt, latticeMinX + column, latticeMinY + row)
                }
            }
            self.lattice = lattice
            let mask = (1 << layer.shiftX) - 1
            columnIndex = (rect.minX...rect.maxX).map { ($0 >> layer.shiftX) - (rect.minX >> layer.shiftX) }
            columnWeight = (rect.minX...rect.maxX).map {
                StreamedWorldGenerator.smoothWeight($0 & mask, shift: layer.shiftX)
            }
            line = [Int](repeating: 0, count: latticeWidth)
        }

        mutating func prepareRow(_ y: Int) {
            let row = (y >> layer.shiftY) - latticeMinY
            let sy = StreamedWorldGenerator.smoothWeight(y & ((1 << layer.shiftY) - 1), shift: layer.shiftY)
            let lower = row * latticeWidth
            let upper = lower + latticeWidth
            var maximum = 0
            for column in 0..<latticeWidth {
                let value = StreamedWorldGenerator.lerp(lattice[lower + column], lattice[upper + column], sy)
                line[column] = value
                maximum = max(maximum, value)
            }
            rowMaximum = maximum
        }

        func value(_ column: Int) -> Int {
            let index = columnIndex[column]
            return StreamedWorldGenerator.lerp(line[index], line[index + 1], columnWeight[column])
        }
    }
}
