import XCTest
@testable import SimulationCore

/// Every write of a thermal state marks its tile row, and copies, saves and
/// installed chunks carry the marks. A lost mark would freeze a warm cell.
final class WarmTileRowsTests: XCTestCase {
    private static let warm = ThermalCellState(temperature: 100)
    private let origin = ChunkPosition(x: 0, y: 0)

    /// The marks the cells of `position`'s chunk call for.
    private func expectedRows(_ simulation: Simulation, at position: ChunkPosition) -> WarmTileRows {
        var rows = WarmTileRows()
        for index in 0..<SimulationGrid.cellCount {
            let cell = CellPosition(x: position.x * 64 + index % 64, y: position.y * 64 + index / 64)
            rows.note(simulation.thermalUnchecked(at: cell), atIndex: index, ambients: TileAmbients(uniform: 0))
        }
        return rows
    }

    private func assertMarked(_ simulation: Simulation, at position: ChunkPosition, _ message: String = "",
                              file: StaticString = #filePath, line: UInt = #line) {
        let expected = expectedRows(simulation, at: position)
        XCTAssertFalse(expected.isEmpty, "nothing warm: \(message)", file: file, line: line)
        var union = simulation.warmTileRows(at: position) ?? WarmTileRows()
        let actual = union
        union.formUnion(expected)
        XCTAssertEqual(actual, union, message, file: file, line: line)
    }

    func testNoteMarksOnlyTheRowOfACellOffAmbientOrWithLatentHeat() {
        for index in stride(from: 0, to: SimulationGrid.cellCount, by: 37) {
            for state in [Self.warm, ThermalCellState(temperature: -1), ThermalCellState(latentHeat: 1)] {
                var rows = WarmTileRows()
                rows.note(state, atIndex: index, ambients: TileAmbients(uniform: 0))
                let x = index % 64
                let y = index / 64
                for tileRow in 0..<2 {
                    for tileColumn in 0..<2 {
                        let isHere = tileColumn == x / 32 && tileRow == y / 32
                        XCTAssertEqual(rows[tileColumn, tileRow], isHere ? 1 << UInt32(y % 32) : 0)
                    }
                }
            }
            var rows = WarmTileRows()
            rows.note(ThermalCellState(burnElapsed: 30_000, fireElapsed: 4, turnCount: 1), atIndex: index, ambients: TileAmbients(uniform: 0))
            XCTAssertTrue(rows.isEmpty, "ages and turn counts mark nothing")
        }
    }

    func testSerialWritesMarkTheirRow() throws {
        let cell = CellPosition(x: 40, y: 50)
        var simulation = Simulation(seed: 1)
        simulation.set(.sand, at: cell, thermal: Self.warm)
        assertMarked(simulation, at: origin, "new cell")

        simulation.setWarmTileRowsForTesting(WarmTileRows(), at: origin)
        simulation.set(.sand, at: cell, thermal: ThermalCellState(temperature: 200))
        assertMarked(simulation, at: origin, "thermal-only write")

        simulation.setWarmTileRowsForTesting(WarmTileRows(), at: origin)
        XCTAssertTrue(try simulation.setThermalState(Self.warm, at: cell))
        assertMarked(simulation, at: origin, "setThermalState")
    }

    /// Sand falls within a chunk (rows it enters have no mark yet) and across a
    /// chunk edge.
    func testPhasedVerticalMovesMarkTheirRow() throws {
        for workerCount in [1, 4] {
            var simulation = Simulation(seed: 1, schedule: try .phased(workers: workerCount))
            simulation.set(.sand, at: CellPosition(x: 5, y: 40), thermal: Self.warm)
            var chunks: Set<Int> = []
            var rows: Set<Int> = []
            for _ in 0..<40 {
                for y in [0, -1] {
                    simulation.setWarmTileRowsForTesting(WarmTileRows(), at: ChunkPosition(x: 0, y: y))
                }
                let before = sandRow(in: simulation)
                try simulation.advance()
                guard let row = sandRow(in: simulation), row != before else { continue }
                rows.insert(row)
                chunks.insert(row >> 6)
                assertMarked(simulation, at: ChunkPosition(x: 0, y: row >> 6), "sand in row \(row)")
            }
            XCTAssertGreaterThan(rows.count, 5)
            XCTAssertEqual(chunks, [0, -1])
        }
    }

    /// Water spreading over a floor moves sideways through `PhasedWorker.set`.
    func testPhasedSidewaysMovesMarkTheirRow() throws {
        var simulation = Simulation(seed: 1)
        for x in 0..<64 { simulation.set(.solid, at: CellPosition(x: x, y: 0)) }
        for y in 1...6 { simulation.set(.water, at: CellPosition(x: 30, y: y), thermal: Self.warm) }
        for _ in 0..<30 {
            simulation.setWarmTileRowsForTesting(WarmTileRows(), at: origin)
            let before = waterColumns(in: simulation)
            try simulation.advance()
            guard waterColumns(in: simulation) != before else { continue }
            XCTAssertNotEqual(simulation.warmTileRows(at: origin), WarmTileRows())
        }
        XCTAssertGreaterThan(waterColumns(in: simulation).count, 3)
    }

    /// Wood beside a fire keeps its place and gets a new thermal state: a
    /// thermal-only write of the phased pass.
    func testPhasedThermalOnlyWritesMarkTheirRow() throws {
        var simulation = Simulation(seed: 1)
        let wood = CellPosition(x: 10, y: 10)
        simulation.set(.wood, at: wood, thermal: Self.warm)
        for x in 9...11 { simulation.set(.lava, at: CellPosition(x: x, y: 9)) }
        for x in 9...11 { simulation.set(.solid, at: CellPosition(x: x, y: 8)) }
        for y in 8...10 { for x in [8, 12] { simulation.set(.solid, at: CellPosition(x: x, y: y)) } }
        var writes = 0
        for _ in 0..<60 where simulation.material(at: wood) == .wood {
            simulation.setWarmTileRowsForTesting(WarmTileRows(), at: origin)
            let before = simulation.thermalUnchecked(at: wood)
            try simulation.advance()
            guard simulation.material(at: wood) == .wood, simulation.thermalUnchecked(at: wood) != before else { continue }
            writes += 1
            XCTAssertEqual(try XCTUnwrap(simulation.warmTileRows(at: origin))[0, 0] & (1 << 10), 1 << 10)
        }
        XCTAssertGreaterThan(writes, 0)
    }

    func testValueCopiesKeepTheirOwnMarks() {
        var simulation = Simulation(seed: 1)
        simulation.set(.solid, at: CellPosition(x: 1, y: 1), thermal: Self.warm)
        var copy = simulation
        copy.set(.solid, at: CellPosition(x: 1, y: 9), thermal: Self.warm)
        assertMarked(copy, at: origin, "copied chunk")
        XCTAssertEqual(simulation.warmTileRows(at: origin), expectedRows(simulation, at: origin))
    }

    func testRestoredAndInstalledChunksAreMarked() throws {
        let position = ChunkPosition(x: -1, y: 2)
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var thermalStates = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        for index in [0, 31, 32, 2_047, 2_048, 4_095] {
            cells[index] = .solid
            thermalStates[index] = ThermalCellState(temperature: Int16(index % 3 - 1), latentHeat: 5)
        }
        cells[700] = .solid
        let motion = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        let restored = Simulation(seed: 1, tick: 0, randomState: 1, worldRect: Simulation(seed: 1).worldRect,
                                  chunksWithMotion: [position: (cells, thermalStates, motion, motion)], commands: [:])
        XCTAssertEqual(restored.warmTileRows(at: position), expectedRows(restored, at: position))
        XCTAssertEqual(restored.warmTileRows(at: position)?.isEmpty, false)

        let installed = try XCTUnwrap(StreamedResidency.validatedChunk(
            from: ChunkSnapshot(position: position, cells: cells, thermalStates: thermalStates,
                                velocityYQ8: motion, travelRemainderQ8: motion),
            tileAmbients: TileAmbients(uniform: 0)))
        XCTAssertEqual(installed.warmTileRows, restored.warmTileRows(at: position))
    }

    func testRecycledProvisionalChunksStartUnmarked() {
        let table = PhasedChunkTable()
        let chunk = Simulation.SimulationChunk(tileAmbients: TileAmbients(uniform: 0))
        chunk.warmTileRows.note(Self.warm, atIndex: 9, ambients: TileAmbients(uniform: 0))
        table.recycle(chunk)
        XCTAssertTrue(chunk.warmTileRows.isEmpty)
    }

    private func sandRow(in simulation: Simulation) -> Int? {
        (-64..<64).first { simulation.material(at: CellPosition(x: 5, y: $0)) == .sand }
    }

    private func waterColumns(in simulation: Simulation) -> Set<Int> {
        Set((0..<64).filter { x in (1...6).contains { simulation.material(at: CellPosition(x: x, y: $0)) == .water } })
    }
}
