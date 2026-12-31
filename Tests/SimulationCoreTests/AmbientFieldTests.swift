import XCTest
@testable import SimulationCore

/// Which ambient temperature a tile has, and that every chunk of a world holds
/// the values of its own tiles whichever way it was made.
final class AmbientFieldTests: XCTestCase {
    private static let seed = DailySeed.seed(for: Date())
    private static let generator = StreamedWorldGenerator(seed: seed)

    // MARK: - Levels

    func testLevelAmbients() {
        let celsius = [20, 20, 20, 12, -5, 20, 35, 20]
        XCTAssertEqual((1...8).map(CaveBiomeRoster.ambientTemperature(forLevel:)),
                       celsius.map { ThermalCellState.temperature(celsius: $0) })
    }

    /// Surroundings exactly at an edge would leave a material between two phases
    /// for ever. Checks each material that starts at its level's temperature.
    func testNoLevelAmbientLiesOnAPhaseEdge() {
        for level in 1...8 {
            let ambient = CaveBiomeRoster.ambientTemperature(forLevel: level)
            for material in Material.allCases where material != .empty {
                let row = ThermalPropertyTable.rows[Int(material.rawValue)]
                guard row.startState(ambient: ambient).temperature == ambient else { continue }
                let edges = [row.warming?.temperature, row.cooling?.temperature,
                             row.warming?.unnucleatedTemperature, row.cooling?.unnucleatedTemperature]
                XCTAssertFalse(edges.contains(ambient), "level \(level), \(material)")
            }
        }
    }

    // MARK: - Bands

    /// `ambientTemperature(at:)` skips the noise away from a boundary; its value
    /// must stay that of the cell's band.
    func testAmbientTemperatureIsThatOfTheCellsBand() {
        for boundary in 1..<StreamedWorldGenerator.bandCount {
            for x in stride(from: 5, to: StreamedWorldGenerator.worldWidth, by: 1_021) {
                for offset in -8...520 {
                    let cell = CellPosition(x: x, y: -1 - (StreamedWorldGenerator.bandSpacing * boundary + offset))
                    XCTAssertEqual(Self.generator.ambientTemperature(at: cell),
                                   CaveBiomeRoster.ambientTemperature(forLevel: Self.generator.band(at: cell) + 1),
                                   "\(cell)")
                }
            }
        }
        for y in [0, 40, -1, -StreamedWorldGenerator.worldHeight, -StreamedWorldGenerator.worldHeight - 40] {
            let cell = CellPosition(x: 8_000, y: y)
            XCTAssertEqual(Self.generator.ambientTemperature(at: cell),
                           CaveBiomeRoster.ambientTemperature(forLevel: Self.generator.band(at: cell) + 1), "\(cell)")
        }
    }

    /// The tile rows of the boundary between bands `boundary - 1` and `boundary`.
    private func tileRows(boundary: Int) -> ClosedRange<Int> {
        let depth = StreamedWorldGenerator.bandSpacing * boundary
        return (-(depth + 512) / 32)...(-depth / 32)
    }

    func testABorderTileHasTheValueOfItsCentreCell() {
        let field = AmbientField.streamedBands(Self.generator)
        for boundary in 3...7 {
            for tileX in stride(from: 0, to: 512, by: 37) {
                var values = Set<Int16>()
                for tileY in tileRows(boundary: boundary) {
                    let centre = CellPosition(x: tileX * 32 + 16, y: tileY * 32 + 16)
                    let expected = CaveBiomeRoster.ambientTemperature(forLevel: Self.generator.band(at: centre) + 1)
                    XCTAssertEqual(field.temperature(tileX: tileX, tileY: tileY), expected, "\(tileX) \(tileY)")
                    values.insert(expected)
                }
                XCTAssertEqual(values, [CaveBiomeRoster.ambientTemperature(forLevel: boundary),
                                        CaveBiomeRoster.ambientTemperature(forLevel: boundary + 1)],
                               "both sides of the border")
            }
        }
    }

    /// A chunk with the border between its tile rows: 12 °C above, -5 °C below.
    private func borderChunk() throws -> ChunkPosition {
        let cold = ThermalCellState.temperature(celsius: -5)
        let mild = ThermalCellState.temperature(celsius: 12)
        let rows = tileRows(boundary: 4)
        let candidates = (0..<256).lazy.flatMap { x in
            ((rows.lowerBound >> 1)...(rows.upperBound >> 1)).lazy.map { ChunkPosition(x: x, y: $0) }
        }
        return try XCTUnwrap(candidates.first { position in
            let ambients = Self.generator.tileAmbients(of: position)
            return ambients[0, 0] == cold && ambients[1, 0] == cold && ambients[0, 1] == mild && ambients[1, 1] == mild
        })
    }

    func testAWrittenCellStartsInTheStateOfItsOwnTile() throws {
        let position = try borderChunk()
        var simulation = try Simulation(seed: Self.seed, streamingWorldRect: StreamedWorld.worldChunks, workers: 1)
        simulation.ambientField = .streamedBands(Self.generator)
        try simulation.installResidentChunk(ChunkSnapshot(
            position: position, cells: [Material](repeating: .solid, count: SimulationGrid.cellCount),
            thermalStates: Self.generator.tileAmbients(of: position)
                .startStates(of: [Material](repeating: .solid, count: SimulationGrid.cellCount))),
            externallyModified: false)
        XCTAssertEqual(simulation.warmTileRows(at: position)?.isEmpty, true)
        let below = CellPosition(x: position.x * 64 + 10, y: position.y * 64 + 31)
        let above = CellPosition(x: position.x * 64 + 10, y: position.y * 64 + 32)
        for material in [Material.water, .sand, .coal] {
            simulation.set(material, at: below)
            simulation.set(material, at: above)
            XCTAssertEqual(try simulation.thermalState(at: below),
                           ThermalCellState(temperature: ThermalCellState.temperature(celsius: -5)), "\(material)")
            XCTAssertEqual(try simulation.thermalState(at: above),
                           ThermalCellState(temperature: ThermalCellState.temperature(celsius: 12)), "\(material)")
        }
        XCTAssertEqual(simulation.warmTileRows(at: position)?.isEmpty, true)
        simulation.set(.ice, at: below)
        simulation.set(.ice, at: above)
        XCTAssertEqual(try simulation.thermalState(at: below).temperature, ThermalCellState.temperature(celsius: -5))
        XCTAssertEqual(try simulation.thermalState(at: above).temperature, ThermalCellState.temperature(celsius: -20))
    }

    // MARK: - Chunks

    func testChangingTheFieldMarksTheCellsThatAreNoLongerAtRest() throws {
        var simulation = Simulation(seed: 1)
        let cell = CellPosition(x: 5, y: 40)
        let position = ChunkPosition(x: 0, y: 0)
        simulation.set(.solid, at: cell)
        let copy = simulation
        simulation.ambientField = .uniform(-400)
        XCTAssertEqual(simulation.warmTileRows(at: position)?[0, 1], UInt32(1) << 8)
        XCTAssertEqual(try simulation.thermalState(at: cell), .zero, "no cell changes")
        XCTAssertEqual(simulation.snapshot.digest, copy.snapshot.digest)
        XCTAssertEqual(copy.warmTileRows(at: position)?.isEmpty, true, "a copy keeps its own field")
        XCTAssertEqual(copy.ambientTemperature(at: cell), 0)
        simulation.ambientField = .uniform(0)
        XCTAssertEqual(simulation.warmTileRows(at: position)?.isEmpty, true)
    }

    /// Water poured down a shaft through empty chunks makes the workers add
    /// chunks, some of them recycled; each must have the values of its place.
    func testChunksTheWorkersMakeHaveTheValuesOfTheirTiles() throws {
        let position = try borderChunk()
        for workers in [1, 4] {
            var simulation = try Simulation(seed: Self.seed, streamingWorldRect: StreamedWorld.worldChunks,
                                            workers: workers)
            let field = AmbientField.streamedBands(Self.generator)
            simulation.ambientField = field
            let region = ChunkRegion(x: position.x...position.x, y: (position.y - 3)...(position.y + 3))
            for chunk in region.positions {
                try simulation.installResidentChunk(ChunkSnapshot(
                    position: chunk, cells: [Material](repeating: .empty, count: SimulationGrid.cellCount)),
                    externallyModified: false)
            }
            var seen = Set<ChunkPosition>()
            for tick in 0..<600 {
                if tick % 40 == 0 {
                    for x in 20..<24 {
                        simulation.set(.water, at: CellPosition(x: position.x * 64 + x, y: (position.y + 3) * 64 + 60))
                    }
                }
                try simulation.advance(activeChunks: region)
                for chunk in region.positions where simulation.residentChunkContent(at: chunk) != nil {
                    seen.insert(chunk)
                    let ambients = field.tileAmbients(of: chunk)
                    for (x, y) in [(0, 0), (32, 0), (0, 32), (32, 32)] {
                        let cell = CellPosition(x: chunk.x * 64 + x, y: chunk.y * 64 + y)
                        guard simulation.ambientTemperature(at: cell) == ambients[x / 32, y / 32] else {
                            return XCTFail("tick \(tick), \(workers) workers, \(cell)")
                        }
                    }
                }
            }
            XCTAssertEqual(seen.count, 7, "the water fell through every chunk")
        }
    }
}
