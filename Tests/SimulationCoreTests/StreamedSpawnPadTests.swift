import GamePresentation
import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The spawn pad of `StreamedWorldGenerator`: every streamed world holds solid
/// ground under the character's start.
final class StreamedSpawnPadTests: XCTestCase {
    private typealias Generator = StreamedWorldGenerator
    private typealias CellRect = SimulationCore.CellRect

    /// Seeds tried for a world that needs the pad. About one in fourteen does,
    /// so a search that finds none points at the generator, not at the day.
    private static let mostSeedsTried = 500

    /// The day's first four worlds, and last the first one further along the
    /// day's sequence whose terrain has no floor for the start, so that the pad
    /// adds cells in at least one world every day.
    private func worlds() throws -> [UInt64] {
        let first = Array(DailyWorld.seeds.prefix(4))
        var random = SplitMix64(seed: DailyWorld.seed)
        for _ in first.dropFirst() { _ = random.next() }
        for _ in 0..<Self.mostSeedsTried {
            let seed = random.next()
            if !Self.terrainHasFloor(seed: seed) { return first + [seed] }
        }
        struct NoWorldNeedsThePad: Error { let startingSeed: UInt64, seedsTried: Int }
        throw NoWorldNeedsThePad(startingSeed: DailyWorld.seed, seedsTried: Self.mostSeedsTried)
    }

    /// The world's terrain without a pad.
    private static func terrain(seed: UInt64) -> Generator {
        Generator(seed: seed, sanctuaries: [], plannedSpawnPad: nil)
    }

    /// Whether the terrain alone holds a stretch as wide as the character in
    /// the floor row of the spawn room.
    private static func terrainHasFloor(seed: UInt64) -> Bool {
        let terrain = terrain(seed: seed)
        let centerX = terrain.corridorCenterX(atY: StreamedRun.spawnCenterRowY)
        let row = CellRect(minX: centerX - Generator.spawnRoomHalfWidth, minY: Generator.spawnPadRow,
                           maxX: centerX + Generator.spawnRoomHalfWidth, maxY: Generator.spawnPadRow)
        var stretch = 0
        for material in terrain.materials(in: row) {
            stretch = material.blocksCharacter ? stretch + 1 : 0
            if stretch == FixtureCharacter.width { return true }
        }
        return false
    }

    /// Ticks each world runs without input.
    private static let ticks = 600
    /// Ticks each world must run before something hurts the character.
    private static let leastUndisturbedTicks = 60

    func testStartsOnSolidGroundAndStaysWithoutInput() throws {
        for seed in try worlds() {
            var camera = StreamedRunCamera()
            var run = try StreamedRun(seed: seed) { camera.residency(focus: $0) }
            var undisturbedTicks = 0
            for tick in 1...Self.ticks {
                try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
                for cause in [run.vitals.lastDamageCause, run.vitals.causeOfDeath] {
                    XCTAssertNotEqual(cause, .fallDamage, "seed \(seed), tick \(tick)")
                    XCTAssertNotEqual(cause, .fellBelowLimit, "seed \(seed), tick \(tick)")
                }
                // A creature that found her may push or kill her from here on.
                if run.vitals.lastDamageCause != nil { break }
                guard run.character.position == run.spawn, run.character.grounded, run.vitals.outcome == .playing else {
                    XCTFail("seed \(seed), tick \(tick): at \(run.character.position), started at \(run.spawn), "
                        + "grounded \(run.character.grounded), \(run.vitals.outcome)")
                    break
                }
                undisturbedTicks += 1
            }
            XCTAssertGreaterThanOrEqual(undisturbedTicks, Self.leastUndisturbedTicks, "seed \(seed)")
        }
    }

    func testBothGenerationPathsHoldThePad() throws {
        let size = SimulationGrid.chunkSize
        for seed in try worlds() {
            let generator = Generator(seed: seed)
            let pad = generator.spawnPad
            XCTAssertEqual(pad.maxX - pad.minX + 1, FixtureCharacter.width, "seed \(seed)")
            XCTAssertEqual(pad.minY, Generator.spawnPadRow, "seed \(seed)")
            XCTAssertEqual(pad.maxY, Generator.spawnPadRow, "seed \(seed)")

            // From below the edge between two chunk rows (y = -128) to above
            // the one at y = -64, and past the pad on both sides.
            let rect = CellRect(minX: pad.minX - 20, minY: -2 * size - 4, maxX: pad.maxX + 20, maxY: -size + 4)
            let width = rect.maxX - rect.minX + 1
            let materials = generator.materials(in: rect)
            for y in rect.minY...rect.maxY {
                for x in rect.minX...rect.maxX {
                    let cell = CellPosition(x: x, y: y)
                    let index = (y - rect.minY) * width + (x - rect.minX)
                    XCTAssertEqual(materials[index], generator.material(at: cell), "seed \(seed), \(cell)")
                }
            }

            let corridorX = generator.corridorCenterX(atY: pad.minY)
            for x in pad.minX...pad.maxX {
                let cell = CellPosition(x: x, y: pad.minY)
                XCTAssertEqual(generator.material(at: cell), .solid, "seed \(seed), \(cell)")
                let position = ChunkPosition(cell: cell)
                let index: Int = (cell.y - position.y * size) * size + (cell.x - position.x * size)
                let chunk = generator.simulationChunkContent(at: position)
                XCTAssertEqual(chunk.cells[index], .solid, "seed \(seed), \(cell) in its chunk")
                let ambient = generator.tileAmbients(of: position)[cellIndex: index]
                XCTAssertEqual(chunk.thermalStates[index], ThermalCellState(temperature: ambient),
                               "seed \(seed), \(cell) starts at another temperature than the rock around it")
                XCTAssertGreaterThan(abs(x - corridorX), Generator.corridorHalfWidth,
                                     "seed \(seed): column \(x) is in the corridor")
            }
        }
    }

    func testPadAddsCellsOnlyWhereTheTerrainHasNoFloor() throws {
        let worlds = try worlds()
        for seed in worlds {
            let pad = Generator(seed: seed).spawnPad
            let added = Self.terrain(seed: seed).materials(in: pad).count { $0 != .solid }
            if Self.terrainHasFloor(seed: seed) {
                XCTAssertEqual(added, 0, "seed \(seed)")
            } else {
                XCTAssertGreaterThan(added, 0, "seed \(seed)")
            }
        }
        let last = try XCTUnwrap(worlds.last)
        XCTAssertFalse(Self.terrainHasFloor(seed: last), "seed \(last) does not need the pad")
    }

    // MARK: - Placement

    /// A floor row over columns 100...196 around center column 148 with the
    /// corridor at `corridorX`, blocking in `blocking` only.
    private func padMinX(blocking: [ClosedRange<Int>], width: Int, corridorX: Int = 1_000) -> Int? {
        let row = (100...196).map { x in blocking.contains { $0.contains(x) } }
        return Generator.spawnPadMinX(blocking: row, minX: 100, width: width, centerX: 148, corridorX: corridorX)
    }

    func testPadRule() {
        for width in [5, 7] {
            let centered = 148 - width / 2
            XCTAssertEqual(padMinX(blocking: [110...(110 + width - 1), 146...149], width: width), 110,
                           "width \(width): a full stretch beats a nearer one with a gap")
            XCTAssertEqual(padMinX(blocking: [120...(120 + width - 2), 147...148], width: width), 120,
                           "width \(width): the fewest missing cells win, then the nearest of them")
            let left = (centered - 20)...(centered - 21 + width)
            let right = (centered + 20)...(centered + 19 + width)
            XCTAssertEqual(padMinX(blocking: [left, right], width: width),
                           left.lowerBound, "width \(width): the left of two equally near stretches")
            XCTAssertEqual(padMinX(blocking: [], width: width), centered, "width \(width): an empty row")
            XCTAssertEqual(padMinX(blocking: [], width: width, corridorX: 150),
                           150 - Generator.corridorHalfWidth - width,
                           "width \(width): the nearest place left of the corridor")
            XCTAssertNil(Generator.spawnPadMinX(blocking: [Bool](repeating: true, count: width), minX: 100,
                                                width: width, centerX: 102, corridorX: 102),
                         "width \(width): no place outside the corridor")
        }
    }

    func testPadNeverOverlapsTheCorridor() throws {
        for width in [5, 7] {
            for corridorX in 80...216 {
                let minX = try XCTUnwrap(padMinX(blocking: [], width: width, corridorX: corridorX))
                XCTAssertGreaterThanOrEqual(minX, 100)
                XCTAssertLessThanOrEqual(minX + width - 1, 196)
                for x in minX..<(minX + width) {
                    XCTAssertGreaterThan(abs(x - corridorX), Generator.corridorHalfWidth,
                                         "width \(width), corridor \(corridorX), column \(x)")
                }
            }
        }
    }
}
