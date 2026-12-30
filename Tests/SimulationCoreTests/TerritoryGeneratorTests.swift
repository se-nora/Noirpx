import XCTest
@testable import SimulationCore
import WorldTestSupport

/// Territories of the streamed world: a pure function of seed and chunk, in
/// non-overlapping squares with waypoints, clear of the spawn pad room and the
/// sanctuary rooms.
final class TerritoryGeneratorTests: XCTestCase {
    private let seedA = StreamedRunTests.seed
    private let seedB = DailyWorld.seeds[1]

    /// Four rows of every band's 64 chunk rows at the world's edges and middle
    /// columns.
    private var bandSamples: [[ChunkPosition]] {
        (0..<StreamedWorldGenerator.bandCount).map { band in
            [0, 21, 42, 63].flatMap { offset in
                [0, 1, 2, 3, 4, 5, 127, 128, 254, 255].map { x in
                    ChunkPosition(x: x, y: -1 - 64 * band - offset)
                }
            }
        }
    }

    /// A contiguous block of chunks.
    private var block: [ChunkPosition] {
        ChunkRegion(x: 60...75, y: -150 ... -139).positions
    }

    private var outsideSamples: [ChunkPosition] {
        let columns = [-1, -4, -5].flatMap { x in [-1, -150].map { ChunkPosition(x: x, y: $0) } }
        let rows = [0, -513].flatMap { y in [0, 63].map { ChunkPosition(x: $0, y: y) } }
        return columns + rows
    }

    private var samples: [ChunkPosition] {
        bandSamples.flatMap { $0 } + block + outsideSamples
    }

    private func generator(seed: UInt64) -> TerritoryGenerator {
        TerritoryGenerator(generator: StreamedWorldGenerator(seed: seed))
    }

    private func firstTerritory(_ generator: TerritoryGenerator) throws -> TerritoryComponent {
        try XCTUnwrap(samples.lazy.compactMap { generator.territory(containing: $0) }.first)
    }

    func testSameSeedGivesEqualTerritoriesInAnyQueryOrder() {
        let forward = generator(seed: seedA)
        let backward = generator(seed: seedA)
        var first: [ChunkPosition: TerritoryComponent?] = [:]
        for chunk in samples {
            first.updateValue(forward.territory(containing: chunk), forKey: chunk)
        }
        var second: [ChunkPosition: TerritoryComponent?] = [:]
        for chunk in samples.reversed() {
            second.updateValue(backward.territory(containing: chunk), forKey: chunk)
        }
        XCTAssertEqual(first, second)
        for (band, chunks) in bandSamples.enumerated() {
            XCTAssertTrue(chunks.contains { forward.territory(containing: $0) != nil }, "band \(band)")
        }
    }

    func testTileUsesFloorDivision() {
        let cases = [(-1, -1), (-4, -1), (-5, -2), (0, 0), (3, 0), (4, 1)]
        for (value, tile) in cases {
            XCTAssertEqual(TerritoryGenerator.tile(of: ChunkPosition(x: value, y: value)),
                           ChunkPosition(x: tile, y: tile), "\(value)")
        }
    }

    func testEveryChunkOfASquareResolvesToTheSameTerritory() throws {
        let generator = generator(seed: seedA)
        let territory = try firstTerritory(generator)
        let tile = TerritoryGenerator.tile(of: territory.center)
        let size = TerritoryGenerator.tileChunks
        let tileRegion = ChunkRegion(x: tile.x * size ... tile.x * size + size - 1,
                                     y: tile.y * size ... tile.y * size + size - 1)
        var covered = 0
        for chunk in tileRegion.positions {
            if territory.contains(chunk) {
                XCTAssertEqual(generator.territory(containing: chunk), territory, "\(chunk)")
                covered += 1
            } else {
                XCTAssertNil(generator.territory(containing: chunk), "\(chunk)")
            }
        }
        XCTAssertEqual(covered, 9)
        XCTAssertEqual(tileRegion.chunkCount - covered, 7)
    }

    func testChunksOutsideTheWorldHaveNoTerritory() {
        let generator = generator(seed: seedA)
        for chunk in outsideSamples {
            XCTAssertNil(generator.territory(containing: chunk), "\(chunk)")
        }
    }

    func testDifferentSeedsGiveDifferentTerritories() {
        let generatorA = generator(seed: seedA)
        let generatorB = generator(seed: seedB)
        let pairs = samples.compactMap { chunk -> (TerritoryComponent, TerritoryComponent)? in
            guard let a = generatorA.territory(containing: chunk),
                  let b = generatorB.territory(containing: chunk) else { return nil }
            return (a, b)
        }
        XCTAssertGreaterThanOrEqual(pairs.count, 10)
        XCTAssertTrue(pairs.contains { $0.0.center != $0.1.center })
        XCTAssertTrue(pairs.contains { $0.0.waypoints != $0.1.waypoints })
    }

    /// The pinned territory belongs to this seed.
    func testPinnedTerritoryForSeedAndChunk() throws {
        let generator = generator(seed: 0x5717_EA3D_0000_0011)
        let chunk = ChunkPosition(x: 1, y: -1)
        XCTAssertEqual(samples.first { generator.territory(containing: $0) != nil }, chunk)
        let territory = try XCTUnwrap(generator.territory(containing: chunk))
        XCTAssertEqual(territory.center, ChunkPosition(x: 2, y: -2))
        XCTAssertEqual(territory.waypoints.count, 8)
        XCTAssertEqual(territory.waypoints, [
            CellPosition(x: 163, y: -9), CellPosition(x: 243, y: -131), CellPosition(x: 106, y: -6),
            CellPosition(x: 141, y: -19), CellPosition(x: 225, y: -103), CellPosition(x: 224, y: -188),
            CellPosition(x: 178, y: -30), CellPosition(x: 138, y: -1),
        ])
    }

    func testWaypointsAreFourToEightInsideTheSquareAndWorld() {
        var sampled = 0
        for seed in [seedA, seedB] {
            let generator = generator(seed: seed)
            for chunk in samples {
                guard let territory = generator.territory(containing: chunk) else { continue }
                sampled += 1
                XCTAssertEqual(territory.radius, 1)
                XCTAssertTrue((4...8).contains(territory.waypoints.count), "\(chunk)")
                for waypoint in territory.waypoints {
                    XCTAssertTrue(territory.cells.contains(waypoint), "\(chunk) \(waypoint)")
                    XCTAssertTrue(StreamedWorld.worldCells.contains(waypoint), "\(chunk) \(waypoint)")
                }
            }
        }
        XCTAssertGreaterThan(sampled, 0)
        print("territory waypoints: \(sampled) territories sampled")
    }

    func testTerritorySquaresDoNotOverlap() {
        let generator = generator(seed: seedA)
        var owners: [ChunkPosition: ChunkPosition] = [:]
        var blockCenters: Set<ChunkPosition> = []
        func claim(_ chunk: ChunkPosition) -> ChunkPosition? {
            guard let territory = generator.territory(containing: chunk) else { return nil }
            for covered in territory.chunks.positions {
                let owner = owners[covered] ?? territory.center
                XCTAssertEqual(owner, territory.center, "\(covered)")
                owners[covered] = owner
            }
            return territory.center
        }
        for chunk in block {
            if let center = claim(chunk) { blockCenters.insert(center) }
        }
        for chunk in samples {
            _ = claim(chunk)
        }
        XCTAssertGreaterThanOrEqual(blockCenters.count, 2)
    }

    func testTerritoriesMissSpawnPadRoomAndSanctuaries() {
        var checked = 0
        for seed in [seedA, seedB] {
            let world = StreamedWorldGenerator(seed: seed)
            let territories = TerritoryGenerator(generator: world)
            let padX = world.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
            let rooms = [CellRect(minX: padX - 48, minY: -73, maxX: padX + 48, maxY: -9)]
                + world.sanctuaries.map(\.outer)
            XCTAssertEqual(rooms.count, 8)
            for (index, room) in rooms.enumerated() {
                let low = ChunkPosition(cell: CellPosition(x: room.minX, y: room.minY))
                let high = ChunkPosition(cell: CellPosition(x: room.maxX, y: room.maxY))
                for chunk in ChunkRegion(x: low.x...high.x, y: low.y...high.y).positions {
                    XCTAssertNil(territories.territory(containing: chunk), "room \(index) \(chunk)")
                    checked += 1
                }
                let center = ChunkPosition(cell: CellPosition(x: (room.minX + room.maxX) / 2,
                                                              y: (room.minY + room.maxY) / 2))
                let around = ChunkRegion(x: center.x - 12 ... center.x + 12, y: center.y - 12 ... center.y + 12)
                let found = around.positions.filter { territories.territory(containing: $0) != nil }
                XCTAssertFalse(found.isEmpty, "room \(index)")
                checked += around.chunkCount
            }
        }
        print("territory rooms: \(checked) chunks checked")
    }

    func testTerritoryComponentIsSendableAndEquatable() {
        func require<T: Sendable & Equatable>(_: T.Type) {}
        require(TerritoryComponent.self)
    }
}
