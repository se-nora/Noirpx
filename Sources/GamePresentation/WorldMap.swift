import Foundation
import SimulationCore

/// Presentation-only explored-world map for large caves.
///
/// Built solely from immutable `SimulationSnapshot` values plus the viewport.
/// Never mutates simulation state and never affects the snapshot digest.
/// Reveal is monotonic within a run and keyed to `snapshot.tick`, so repeated
/// calls with the same snapshot are idempotent.
///
/// Downsampling: `blockSize`×`blockSize` world cells collapse to one map cell.
/// The 1,024×512 world maps to a 256×128 grid at `blockSize` 4.
/// World origin is centered at (-width/2, -height/2); map coordinates use
/// floor division so negative cells map correctly.
public struct WorldMap: Equatable, Sendable {
    public let blockSize: Int
    public let mapWidth: Int
    public let mapHeight: Int
    /// Inclusive world extents the map covers (world origin is centered, so
    /// these are frequently negative: e.g. -512..511, -256..255 for 1024×512).
    public let worldMinX: Int
    public let worldMinY: Int

    /// World dimensions in cells (used to convert generation-band rows to world Y).
    public let worldWidth: Int
    public let worldHeight: Int

    /// One bit per map cell (row-major: `my * mapWidth + mx`).
    public private(set) var revealed: [UInt64]
    /// Per-map-cell POI bitmask; same layout as `revealed`.
    public private(set) var poiFlags: [UInt8]
    /// Map rows that contain a biome band transition.
    public private(set) var biomeBoundaryRows: Set<Int>
    /// Last snapshot tick applied (monotonic guard). `nil` = no tick processed yet.
    public private(set) var lastUpdatedTick: UInt64?

    /// Internal chunk cache for incremental updates across ticks.
    /// Populated from snapshot.fullChunks on first tick, then merged with
    /// snapshot.chunks.dirty and pruned by snapshot.chunks.fullKeys each tick.
    /// Excluded from Equatable comparison (only public observable state compared).
    private var chunkByPosition: [ChunkPosition: ChunkSnapshot] = [:]

    /// POI flag bits.
    public enum POI: UInt8 {
        case gold = 1
        case magicLiquid = 2
        case sanctuaryWall = 4
        case spawnPad = 8
        case goal = 16
        // biomeBoundary is encoded in biomeBoundaryRows, not poiFlags
    }

    private var wordCount: Int { (mapWidth * mapHeight + 63) / 64 }

    /// - Parameters:
    ///   - worldMinX: Minimum world x covered (inclusive), typically negative.
    ///   - worldMinY: Minimum world y covered (inclusive), typically negative.
    ///   - worldWidth: World width in cells.
    ///   - worldHeight: World height in cells.
    ///   - blockSize: Cells per map cell (both axes).
    public init(worldMinX: Int, worldMinY: Int, worldWidth: Int, worldHeight: Int, blockSize: Int = 4) {
        precondition(blockSize >= 1)
        self.blockSize = blockSize
        self.worldMinX = worldMinX
        self.worldMinY = worldMinY
        self.worldWidth = worldWidth
        self.worldHeight = worldHeight
        self.mapWidth = (worldWidth + blockSize - 1) / blockSize
        self.mapHeight = (worldHeight + blockSize - 1) / blockSize
        let count = mapWidth * mapHeight
        self.revealed = Array(repeating: 0, count: (count + 63) / 64)
        self.poiFlags = Array(repeating: 0, count: count)
        self.biomeBoundaryRows = []
        self.lastUpdatedTick = nil
    }

    /// Convenience initializer from a `CaveWorldExtents`.
    public init(extents: CaveWorldExtents, blockSize: Int = 4) {
        self.init(worldMinX: extents.minX, worldMinY: extents.minY,
                  worldWidth: extents.width, worldHeight: extents.height,
                  blockSize: blockSize)
    }

    // Equatable compares only public observable state; the private chunk cache
    // is excluded so two maps with identical public state compare equal
    // regardless of cache contents.
    public static func == (lhs: WorldMap, rhs: WorldMap) -> Bool {
        lhs.blockSize == rhs.blockSize
            && lhs.mapWidth == rhs.mapWidth
            && lhs.mapHeight == rhs.mapHeight
            && lhs.worldMinX == rhs.worldMinX
            && lhs.worldMinY == rhs.worldMinY
            && lhs.worldWidth == rhs.worldWidth
            && lhs.worldHeight == rhs.worldHeight
            && lhs.revealed == rhs.revealed
            && lhs.poiFlags == rhs.poiFlags
            && lhs.biomeBoundaryRows == rhs.biomeBoundaryRows
            && lhs.lastUpdatedTick == rhs.lastUpdatedTick
    }

    // MARK: - Queries

    public func isRevealed(mx: Int, my: Int) -> Bool {
        guard mx >= 0, mx < mapWidth, my >= 0, my < mapHeight else { return false }
        let idx = my * mapWidth + mx
        return (revealed[idx / 64] & (UInt64(1) << UInt64(idx % 64))) != 0
    }

    public func poi(mx: Int, my: Int) -> UInt8 {
        guard mx >= 0, mx < mapWidth, my >= 0, my < mapHeight else { return 0 }
        return poiFlags[my * mapWidth + mx]
    }

    public func has(_ flag: POI, mx: Int, my: Int) -> Bool {
        poi(mx: mx, my: my) & flag.rawValue != 0
    }

    public func isBiomeBoundaryRow(my: Int) -> Bool {
        biomeBoundaryRows.contains(my)
    }

    /// Number of revealed map cells.
    public var revealedCount: Int {
        revealed.reduce(0) { $0 + $1.nonzeroBitCount }
    }

    // MARK: - Mutation

    /// Clears all map state. Called on restart / new run / level advance.
    public mutating func reset() {
        for i in revealed.indices { revealed[i] = 0 }
        for i in poiFlags.indices { poiFlags[i] = 0 }
        biomeBoundaryRows.removeAll()
        lastUpdatedTick = nil
        chunkByPosition.removeAll()
    }

    /// Incrementally reveal map cells that overlap `visibleCells` and sample POIs
    /// for newly revealed blocks.
    ///
    /// - Parameters:
    ///   - snapshot: Completed-tick snapshot (material source).
    ///   - visibleCells: World cell range the camera currently shows.
    ///   - biomeConfig: Biome bands for boundary marking (optional).
    ///   - spawn: Spawn pad world cell.
    ///   - goal: Goal shaft world cell.
    public mutating func update(
        snapshot: SimulationSnapshot,
        visibleCells: FixtureViewport.CellRange,
        biomeConfig: CaveBiomeConfig?,
        spawn: CellPosition,
        goal: CellPosition
    ) {
        // Tick guard: process strictly newer ticks only. nil means first tick (0) is processed.
        if let last = lastUpdatedTick, snapshot.tick <= last { return }

        // Cache maintenance: full rebuild on first tick, after reset, or
        // when tick gap > 1 (dirty set only covers last advance; gaps
        // lose intermediate chunk changes). Otherwise merge dirty + prune.
        if lastUpdatedTick == nil || snapshot.tick > lastUpdatedTick! + 1 {
            chunkByPosition.removeAll()
            chunkByPosition.reserveCapacity(snapshot.fullChunks.count)
            for chunk in snapshot.fullChunks {
                chunkByPosition[chunk.position] = chunk
            }
        } else {
            for chunk in snapshot.chunks.dirty {
                chunkByPosition[chunk.position] = chunk
            }
            // In-place prune of chunks no longer alive (no new dict allocation).
            let staleKeys = chunkByPosition.keys.filter { !snapshot.chunks.fullKeys.contains($0) }
            for key in staleKeys { chunkByPosition.removeValue(forKey: key) }
        }

        // Record biome boundary rows from the config.
        // biomeConfig.bands ordered bottom-to-top: [deep, mid, surface].
        // Generation coords: 0 = top of world, h-1 = bottom.
        // World Y increases upward (worldMinY = bottom, worldMaxY = top).
        // Band boundary between band i-1 (deeper) and band i (shallower) occurs at
        // generation row gy = bands[i].rowRange.upperBound + 1 = bands[i-1].rowRange.lowerBound.
        // Convert to world Y: worldY = worldMinY + (worldHeight - 1 - gy).
        if let config = biomeConfig {
            for i in 1..<config.bands.count {
                let boundaryGenY = config.bands[i].rowRange.upperBound + 1
                let boundaryWorldY = worldMinY + (worldHeight - 1 - boundaryGenY)
                let my = mapY(forWorldY: boundaryWorldY)
                if my >= 0, my < mapHeight { biomeBoundaryRows.insert(my) }
            }
        }

        // Map-cell range covered by the visible world cells.
        let x0 = min(visibleCells.x.lowerBound, visibleCells.x.upperBound)
        let x1 = max(visibleCells.x.lowerBound, visibleCells.x.upperBound)
        let y0 = min(visibleCells.y.lowerBound, visibleCells.y.upperBound)
        let y1 = max(visibleCells.y.lowerBound, visibleCells.y.upperBound)

        let mx0 = max(0, mapX(forWorldX: x0))
        let mx1 = min(mapWidth - 1, mapX(forWorldX: x1))
        let my0 = max(0, mapY(forWorldY: y0))
        let my1 = min(mapHeight - 1, mapY(forWorldY: y1))
        guard mx0 <= mx1, my0 <= my1 else {
            lastUpdatedTick = snapshot.tick
            return
        }

        for my in my0...my1 {
            for mx in mx0...mx1 {
                let idx = my * mapWidth + mx
                let bit = UInt64(1) << UInt64(idx % 64)
                guard revealed[idx / 64] & bit == 0 else { continue }
                revealed[idx / 64] |= bit

                // Newly revealed: sample POIs for this block.
                var flags: UInt8 = 0
                let bx0 = worldX(forMapX: mx)
                let by0 = worldY(forMapY: my)
                for wy in by0..<(by0 + blockSize) {
                    for wx in bx0..<(bx0 + blockSize) {
                        guard let material = material(at: wx, wy) else { continue }
                        switch material {
                        case .gold: flags |= POI.gold.rawValue
                        case .magicLiquid: flags |= POI.magicLiquid.rawValue
                        case .sanctuaryWall: flags |= POI.sanctuaryWall.rawValue
                        default: break
                        }
                    }
                }
                if contains(worldX: spawn.x, worldY: spawn.y, bx0: bx0, by0: by0) {
                    flags |= POI.spawnPad.rawValue
                }
                if contains(worldX: goal.x, worldY: goal.y, bx0: bx0, by0: by0) {
                    flags |= POI.goal.rawValue
                }
                poiFlags[idx] |= flags
            }
        }

        lastUpdatedTick = snapshot.tick
    }

    // MARK: - Coordinate helpers (floor division for negative coords)

    /// Map cell x for a world x.
    public func mapX(forWorldX wx: Int) -> Int {
        Self.floorDiv(wx - worldMinX, blockSize)
    }

    /// Map cell y for a world y.
    public func mapY(forWorldY wy: Int) -> Int {
        Self.floorDiv(wy - worldMinY, blockSize)
    }

    /// First world x of map cell `mx`.
    public func worldX(forMapX mx: Int) -> Int {
        worldMinX + mx * blockSize
    }

    /// First world y of map cell `my`.
    public func worldY(forMapY my: Int) -> Int {
        worldMinY + my * blockSize
    }

    static func floorDiv(_ a: Int, _ b: Int) -> Int {
        precondition(b > 0)
        let q = a / b
        return a % b < 0 ? q - 1 : q
    }

    // MARK: - Private helpers

    private func contains(worldX wx: Int, worldY wy: Int, bx0: Int, by0: Int) -> Bool {
        wx >= bx0 && wx < bx0 + blockSize && wy >= by0 && wy < by0 + blockSize
    }

    /// Look up a non-empty material at a world cell via the persistent chunk cache.
    /// Reimplements `SimulationGrid.locate` (internal to SimulationCore) with
    /// floor-correct chunk and local coordinates.
    private func material(at wx: Int, _ wy: Int) -> Material? {
        let (cx, lx) = Self.split(wx)
        let (cy, ly) = Self.split(wy)
        guard let chunk = chunkByPosition[ChunkPosition(x: cx, y: cy)] else { return nil }
        let index = ly * 64 + lx
        guard index >= 0, index < chunk.cells.count else { return nil }
        let material = chunk.cells[index]
        return material == .empty ? nil : material
    }

    private static func split(_ value: Int) -> (chunk: Int, local: Int) {
        let quotient = value / 64
        let remainder = value % 64
        return remainder < 0 ? (quotient - 1, remainder + 64) : (quotient, remainder)
    }
}