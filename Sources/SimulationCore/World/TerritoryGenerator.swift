/// Territories of the streamed world: a pure function of the run seed and a
/// chunk position, reading no terrain.
///
/// The chunk grid is cut into square tiles of `tileChunks` chunks. A tile
/// holds at most one territory, a square of radius `radius` whose center and
/// waypoints come from the tile's own hashed random stream and which lies
/// inside the tile, so territories never overlap. A tile whose square would
/// touch the spawn pad room or a sanctuary room has none.
public struct TerritoryGenerator: Sendable {
    public static let radius = 1
    public static let tileChunks = 4
    public static let waypointCounts = 4...8
    /// Hash salt of the tile streams; salts 1...23 and 26 belong to terrain
    /// layers, 24 to creature slots.
    static let territorySalt: UInt64 = 25

    public let seed: UInt64
    /// The spawn pad room, then each sanctuary's `outer`.
    let excludedRooms: [CellRect]

    public init(generator: StreamedWorldGenerator) {
        precondition(Self.tileChunks >= 2 * Self.radius + 1, "a territory square must fit in its tile")
        seed = generator.seed
        let padX = generator.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
        let padRoom = CellRect(minX: padX - StreamedRun.spawnRoomHalfWidth, minY: StreamedRun.spawnFloorY,
                               maxX: padX + StreamedRun.spawnRoomHalfWidth,
                               maxY: -1 - StreamedWorldGenerator.spawnRoomDepth.lowerBound)
        excludedRooms = [padRoom] + generator.sanctuaries.map(\.outer)
    }

    /// The territory whose square holds `chunk`, or nil; always nil outside
    /// `StreamedWorld.worldChunks`.
    public func territory(containing chunk: ChunkPosition) -> TerritoryComponent? {
        guard StreamedWorld.worldChunks.contains(chunk),
              let territory = territory(ofTile: Self.tile(of: chunk)),
              territory.contains(chunk) else { return nil }
        return territory
    }

    /// The territory of `tile`, or nil when its square leaves the world or
    /// touches an excluded room.
    func territory(ofTile tile: ChunkPosition) -> TerritoryComponent? {
        var random = SplitMix64(seed: Self.territorySeed(seed: seed, tile: tile))
        let offsets = UInt64(Self.tileChunks - 2 * Self.radius)
        let centerDraw = random.next()
        let center = ChunkPosition(x: tile.x * Self.tileChunks + Self.radius + Int(centerDraw % offsets),
                                   y: tile.y * Self.tileChunks + Self.radius + Int((centerDraw >> 32) % offsets))
        let square = TerritoryComponent(center: center, radius: Self.radius, waypoints: [])
        let chunks = square.chunks
        let cells = square.cells
        guard StreamedWorld.worldChunks.contains(ChunkPosition(x: chunks.x.lowerBound, y: chunks.y.lowerBound)),
              StreamedWorld.worldChunks.contains(ChunkPosition(x: chunks.x.upperBound, y: chunks.y.upperBound)),
              !excludedRooms.contains(where: {
                  cells.penetrationX(with: $0) > 0 && cells.penetrationY(with: $0) > 0
              }) else { return nil }
        let counts = Self.waypointCounts
        let count = counts.lowerBound + Int(random.next() % UInt64(counts.count))
        let side = UInt64(cells.maxX - cells.minX + 1)
        let waypoints = (0..<count).map { _ in
            let draw = random.next()
            return CellPosition(x: cells.minX + Int(draw % side), y: cells.minY + Int((draw >> 32) % side))
        }
        return TerritoryComponent(center: center, radius: Self.radius, waypoints: waypoints)
    }

    /// The tile holding `chunk`, rounding toward negative infinity.
    static func tile(of chunk: ChunkPosition) -> ChunkPosition {
        func floorDivided(_ value: Int) -> Int {
            value >= 0 ? value / tileChunks : (value - tileChunks + 1) / tileChunks
        }
        return ChunkPosition(x: floorDivided(chunk.x), y: floorDivided(chunk.y))
    }

    /// Seed of `tile`'s random stream.
    static func territorySeed(seed: UInt64, tile: ChunkPosition) -> UInt64 {
        var z = seed &+ territorySalt &* 0x9e37_79b9_7f4a_7c15
        z ^= UInt64(bitPattern: Int64(tile.x)) &* 0xbf58_476d_1ce4_e5b9
        z ^= UInt64(bitPattern: Int64(tile.y)) &* 0x94d0_49bb_1331_11eb
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        z ^= z >> 31
        return z
    }
}
