import XCTest
@testable import SimulationCore
@testable import SimBenchmark

/// The geometry and events `thermal_stress` and `lava_band` are timed for.
final class SimBenchmarkThermalSceneTests: XCTestCase {
    private let tileWidth = 32

    private func cells(_ rect: SimulationCore.CellRect) -> [CellPosition] {
        (rect.minY...rect.maxY).flatMap { y in (rect.minX...rect.maxX).map { CellPosition(x: $0, y: y) } }
    }

    private func assertHolds(_ material: Material, in rect: SimulationCore.CellRect, of scene: ThermalScene,
                             line: UInt = #line) throws {
        let snapshot = scene.snapshot
        for cell in cells(rect) {
            guard try snapshot.material(at: cell) == material else {
                return XCTFail("\(scene.name): no \(material) at \(cell)", line: line)
            }
        }
    }

    private func advance(_ scene: ThermalScene) throws {
        try scene.advanceTick(horizontal: 0, jump: false,
                              activeChunks: scene.activeChunks(for: try scene.currentViewport()))
    }

    func testSteamBlockIsOneAlignedTileAndTheColumnFieldWantsMoreThan512ExchangesPerTile() throws {
        let block = ThermalScene.steamBlock
        XCTAssertEqual(block.minX % tileWidth, 0)
        XCTAssertEqual(block.minY % tileWidth, 0)
        XCTAssertEqual(block.maxX - block.minX + 1, tileWidth)
        XCTAssertEqual(block.maxY - block.minY + 1, tileWidth)

        let scene = ThermalScene.stress()
        try scene.prepare()
        try assertHolds(.steam, in: block, of: scene)
        try assertHolds(.ice, in: ThermalScene.iceBay, of: scene)
        try assertHolds(.water, in: ThermalScene.waterBay, of: scene)

        let field = ThermalScene.columnField
        let snapshot = scene.snapshot
        for tileY in stride(from: field.minY, through: field.maxY, by: tileWidth) {
            for tileX in stride(from: field.minX, through: field.maxX, by: tileWidth) {
                var faces = 0
                for y in tileY..<(tileY + tileWidth) {
                    for x in tileX..<(tileX + tileWidth - 1) {
                        let pair = [try snapshot.material(at: CellPosition(x: x, y: y)),
                                    try snapshot.material(at: CellPosition(x: x + 1, y: y))]
                        if Set(pair) == [.lava, .solid] { faces += 1 }
                    }
                }
                XCTAssertGreaterThan(faces, 512, "tile at \(tileX), \(tileY)")
            }
        }
    }

    /// Sealed steam has no open face and loses only 8 energy a turn, so it
    /// outlives the measured ticks. The edge of the block, which also warms the
    /// rock, condenses first, and a tile changes at most 128 cells a turn.
    func testSealedSteamCondensesInCappedBurstsAfterTheMeasuredTicks() throws {
        let scene = ThermalScene.stress()
        try scene.prepare()
        for _ in 0..<scene.warmUpCount { try advance(scene) }
        XCTAssertEqual(scene.phaseChangeCounts, PhaseChangeCounts())
        var perTick: [(tick: Int, count: Int)] = []
        for tick in 1...1_600 {
            let before = scene.phaseChangeCounts.condensed
            try advance(scene)
            let condensed = scene.phaseChangeCounts.condensed - before
            if condensed > 0 { perTick.append((tick, condensed)) }
        }
        // Measured: from tick 1,279 to tick 1,430.
        XCTAssertEqual(perTick.reduce(0) { $0 + $1.count }, 1_024)
        XCTAssertGreaterThan(try XCTUnwrap(perTick.first).tick, scene.measuredCount)
        XCTAssertEqual(try XCTUnwrap(perTick.last).tick, 1_430, accuracy: 20)
        XCTAssertEqual(perTick.map(\.count).max(), ThermalExchangeRules.phaseChangesPerTile)
    }

    func testLavaBandSpansSixChunksAndStaysFull() throws {
        let scene = ThermalScene.lavaBand()
        try scene.prepare()
        for _ in 0..<5 { try advance(scene) }
        let pool = ThermalScene.lavaPool
        try assertHolds(.lava, in: pool, of: scene)
        let lavaChunks = Set(scene.snapshot.fullChunks.filter { $0.cells.contains(.lava) }.map(\.position))
        XCTAssertEqual(lavaChunks, Set((-3...2).map { ChunkPosition(x: $0, y: 0) }))
        XCTAssertEqual(scene.region.chunkCount, 16)
    }
}
