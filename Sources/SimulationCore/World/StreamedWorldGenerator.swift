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
/// 2. Carved paths (empty): the spawn room at the top, the guide corridor from
///    top to bottom, and one full-width gallery per depth band.
/// 3. The depth band, from wobbling boundaries near every 8,192 cells of depth.
/// 4. Caverns: open where layered noise is below the band's threshold.
/// 5. Pockets of the band's material in solid rock away from carved paths.
///    Pocket cells are the only cells the generator produces that act every
///    tick, so `pocketAbove` sets the world's tick cost.
/// 6. Solid rock otherwise.
public struct StreamedWorldGenerator: Sendable {
    public let seed: UInt64

    public static let bandCount = 4

    // World geometry in cells; depth = -1 - y.
    static let worldWidth = 16_384
    static let worldHeight = 32_768
    static let borderWidth = 8
    static let bandSpacing = 8_192
    /// Simulation chunks per generation-chunk side (512 / 64).
    static let unitsPerGenerationChunk = 8

    // Carved paths.
    static let corridorHalfWidth = 12
    static let galleryHalfHeight = 12
    static let spawnRoomDepth = 8...71
    static let spawnRoomHalfWidth = 48
    /// Pockets keep this many cells of rock between them and any carved path.
    static let pocketClearance = 24

    /// Cavern threshold per band: a cell is open when its density is below it.
    static let openBelow = [29_500, 30_500, 28_500, 29_500]
    /// Pocket threshold per band: a cell is a pocket when its pocket noise is
    /// above it. Sized so a simulated region stays within
    /// `StreamedWorld.maxActingCellsInSimulatedRegion` acting cells; band 3 is
    /// sparser because lava sets fire to every empty neighbor each turn and
    /// cools only over about 120,000 processed turns: on the `--streaming`
    /// path (phased, WORKERS=2) its live acting-cell peak measured 9.000 times
    /// its generated peak, so its generated count is charged a factor of 9
    /// (`StreamedWorldContentBudgetTests`).
    static let pocketAbove = [62_000, 61_500, 62_500, 64_000]

    /// One value-noise layer: lattice spacing `1 << shiftX` by `1 << shiftY`.
    struct Layer {
        let salt: UInt64
        let shiftX: Int
        let shiftY: Int
    }

    static let corridorMeander = Layer(salt: 1, shiftX: 11, shiftY: 0)
    static let galleryMeanders = (0..<4).map { Layer(salt: 2 + UInt64($0), shiftX: 11, shiftY: 0) }
    /// Band boundary wobble for k = 1...3 (index 0 unused).
    static let bandWobbles = (0..<4).map { Layer(salt: 6 + UInt64($0), shiftX: 10, shiftY: 0) }
    static let densityCoarse = Layer(salt: 10, shiftX: 8, shiftY: 7)
    static let densityMedium = Layer(salt: 11, shiftX: 6, shiftY: 5)
    static let densityFine = Layer(salt: 12, shiftX: 4, shiftY: 3)
    static let pocketCoarse = Layer(salt: 13, shiftX: 5, shiftY: 4)
    static let pocketFine = Layer(salt: 14, shiftX: 3, shiftY: 2)
    static let pocketSelector = Layer(salt: 15, shiftX: 7, shiftY: 6)

    public init(seed: UInt64) {
        self.seed = seed
    }

    // MARK: - Public queries

    /// The material of one cell (reference path).
    public func material(at cell: CellPosition) -> Material {
        let x = cell.x
        let y = cell.y
        let depth = -1 - y
        if Self.isBorder(x: x, depth: depth) { return .solid }
        let corridorX = corridorCenterX(atY: y)
        let galleryYs = (0..<Self.bandCount).map { galleryCenterY(band: $0, atX: x) }
        if Self.isCarved(x: x, y: y, depth: depth, corridorX: corridorX, spawnX: spawnCenterX,
                         galleryYs: galleryYs) {
            return .empty
        }
        let band = band(atX: x, depth: depth)
        let density = Self.density(coarse: noise(x, y, Self.densityCoarse), medium: noise(x, y, Self.densityMedium),
                                   fine: noise(x, y, Self.densityFine))
        if density < Self.openBelow[band] { return .empty }
        guard Self.isPocketEligible(x: x, y: y, depth: depth, corridorX: corridorX,
                                    spawnX: spawnCenterX, galleryYs: galleryYs) else { return .solid }
        let pocket = Self.pocket(coarse: noise(x, y, Self.pocketCoarse), fine: noise(x, y, Self.pocketFine))
        guard pocket > Self.pocketAbove[band] else { return .solid }
        return Self.pocketMaterial(band: band, selector: noise(x, y, Self.pocketSelector))
    }

    /// Materials of every cell in `rect`, row-major with index
    /// `(y - minY) * width + (x - minX)`; equal to `material(at:)` per cell.
    public func materials(in rect: CellRect) -> [Material] {
        let width = rect.maxX - rect.minX + 1
        let height = rect.maxY - rect.minY + 1
        precondition(width > 0 && height > 0, "empty rect")
        let spawnX = spawnCenterX
        let bandCount = Self.bandCount
        let openBelow = Self.openBelow
        let pocketAbove = Self.pocketAbove
        let minimumPocketAbove = pocketAbove.min() ?? 0

        // Per-column inputs.
        var galleryYs = [Int](repeating: 0, count: width * bandCount)
        var bandBoundaries = [Int](repeating: 0, count: width * bandCount)
        for column in 0..<width {
            let x = rect.minX + column
            for k in 0..<bandCount {
                galleryYs[column * bandCount + k] = galleryCenterY(band: k, atX: x)
                bandBoundaries[column * bandCount + k] = k == 0 ? Int.min : bandBoundaryDepth(k, atX: x)
            }
        }
        var densityCoarse = RectLayer(Self.densityCoarse, seed: seed, rect: rect)
        var densityMedium = RectLayer(Self.densityMedium, seed: seed, rect: rect)
        var densityFine = RectLayer(Self.densityFine, seed: seed, rect: rect)
        var pocketCoarse = RectLayer(Self.pocketCoarse, seed: seed, rect: rect)
        var pocketFine = RectLayer(Self.pocketFine, seed: seed, rect: rect)
        var pocketSelector = RectLayer(Self.pocketSelector, seed: seed, rect: rect)

        var result = [Material](repeating: .solid, count: width * height)
        for row in 0..<height {
            let y = rect.minY + row
            let depth = -1 - y
            let corridorX = corridorCenterX(atY: y)
            let inSpawnRows = Self.spawnRoomDepth.contains(depth)
            let inSpawnClearanceRows = depth <= Self.spawnRoomDepth.upperBound + Self.pocketClearance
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
            let rowBase = row * width
            for column in 0..<width {
                let x = rect.minX + column
                if Self.isBorder(x: x, depth: depth) { continue }
                // The same tests as `isCarved` and `isPocketEligible`, with the
                // galleries reduced to the nearest one.
                let galleryBase = column * bandCount
                var galleryDistance = Int.max
                for k in 0..<bandCount {
                    galleryDistance = min(galleryDistance, abs(y - galleryYs[galleryBase + k]))
                }
                let spawnDistance = abs(x - spawnX)
                let corridorDistance = abs(x - corridorX)
                if (inSpawnRows && spawnDistance <= Self.spawnRoomHalfWidth)
                    || corridorDistance <= Self.corridorHalfWidth
                    || galleryDistance <= Self.galleryHalfHeight {
                    result[rowBase + column] = .empty
                    continue
                }
                var band = 0
                for k in 1..<bandCount where depth >= bandBoundaries[galleryBase + k] {
                    band += 1
                }
                let density = Self.density(coarse: densityCoarse.value(column), medium: densityMedium.value(column),
                                           fine: densityFine.value(column))
                if density < openBelow[band] {
                    result[rowBase + column] = .empty
                    continue
                }
                if !rowMayHoldPocket
                    || (inSpawnClearanceRows && spawnDistance <= Self.spawnRoomHalfWidth + Self.pocketClearance)
                    || corridorDistance <= Self.corridorHalfWidth + Self.pocketClearance
                    || galleryDistance <= Self.galleryHalfHeight + Self.pocketClearance {
                    continue
                }
                let pocket = Self.pocket(coarse: pocketCoarse.value(column), fine: pocketFine.value(column))
                guard pocket > pocketAbove[band] else { continue }
                result[rowBase + column] = Self.pocketMaterial(band: band,
                                                               selector: pocketSelector.value(column))
            }
        }
        return result
    }

    /// One simulation chunk: generated cells, each cell's
    /// `initialThermalState(mode: .deterministic)`, and zero motion.
    public func simulationChunkContent(at position: ChunkPosition) -> ChunkSnapshot {
        let size = SimulationGrid.chunkSize
        let cells = materials(in: CellRect(minX: position.x * size, minY: position.y * size,
                                           maxX: position.x * size + size - 1,
                                           maxY: position.y * size + size - 1))
        // Initial thermal state per material, looked up once per material.
        var initialThermal = [ThermalCellState?](repeating: nil, count: Int(UInt8.max) + 1)
        var thermalStates = [ThermalCellState](repeating: .zero, count: cells.count)
        for (index, material) in cells.enumerated() where material != .empty {
            let key = Int(material.rawValue)
            if let state = initialThermal[key] {
                thermalStates[index] = state
            } else {
                let state = MaterialBehavior.forMaterial(material).initialThermalState(mode: .deterministic)
                initialThermal[key] = state
                thermalStates[index] = state
            }
        }
        return ChunkSnapshot(position: position, cells: cells, thermalStates: thermalStates)
    }

    /// The guide corridor's center column at row `y`.
    public func corridorCenterX(atY y: Int) -> Int {
        Self.worldWidth / 2 + Self.meanderOffset(meander(y, Self.corridorMeander))
    }

    /// The gallery center row of `band` at column `x`. Returns a cell y
    /// coordinate (`y = -1 - depth`), not a depth.
    public func galleryCenterY(band: Int, atX x: Int) -> Int {
        let centerDepth = Self.bandSpacing * band + 4_352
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

    /// The depth band (0...3) of a cell: the number of band boundaries at or
    /// above `depth` at column `x`.
    func band(atX x: Int, depth: Int) -> Int {
        var band = 0
        for k in 1..<Self.bandCount where depth >= bandBoundaryDepth(k, atX: x) {
            band += 1
        }
        return band
    }

    // MARK: - Layers

    private var spawnCenterX: Int { corridorCenterX(atY: -41) }

    /// Depth of the boundary between bands k - 1 and k at column `x`; inside
    /// the generation-chunk row at depth [8,192k, 8,192k + 511].
    private func bandBoundaryDepth(_ k: Int, atX x: Int) -> Int {
        Self.bandSpacing * k + 256 + ((meander(x, Self.bandWobbles[k]) * 385) >> 16) - 192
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

    private static func pocketMaterial(band: Int, selector: Int) -> Material {
        switch band {
        case 0: return .sand
        case 1: return selector < 32_768 ? .water : .sand
        case 2: return selector < 36_000 ? .ice : .water
        default: return .lava
        }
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
