import XCTest
@testable import SimulationCore

/// `Simulation.phaseChangeCounts`: every conversion the material rules make by
/// temperature is counted once, under its kind, at every worker count.
final class PhaseChangeCountTests: XCTestCase {
    private let region = ChunkRegion(x: 0...0, y: 0...0)

    /// A row of `cells` starting at (`x`, 8), sealed in rock.
    private func sealedRow(_ cells: [(material: Material, thermal: ThermalCellState)], x: Int = 8) -> Simulation {
        var simulation = Simulation(seed: 7)
        for y in 7...9 {
            for column in (x - 1)...(x + cells.count) {
                simulation.set(.solid, at: CellPosition(x: column, y: y))
            }
        }
        for (offset, cell) in cells.enumerated() {
            simulation.set(cell.material, at: CellPosition(x: x + offset, y: 8), thermal: cell.thermal)
        }
        return simulation
    }

    private func initial(_ material: Material) -> (material: Material, thermal: ThermalCellState) {
        (material, MaterialBehavior.forMaterial(material).initialThermalState(ambient: 0))
    }

    private func advance(_ simulation: inout Simulation, ticks: Int) throws {
        for _ in 0..<ticks { try simulation.advance(activeChunks: region) }
    }

    /// Every kind's count; a kind missing from `expected` must be zero.
    private func assertCounts(_ counts: PhaseChangeCounts, _ expected: [PhaseChangeKind: Int],
                              file: StaticString = #filePath, line: UInt = #line) {
        for kind in PhaseChangeKind.allCases {
            XCTAssertEqual(counts[kind], expected[kind, default: 0], kind.rawValue, file: file, line: line)
        }
    }

    func testIceBesideLavaCountsMeltedThenItsWaterQuenched() throws {
        var simulation = sealedRow([initial(.lava), initial(.ice)])
        try advance(&simulation, ticks: 4)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 9, y: 8)), .steam)
        assertCounts(simulation.phaseChangeCounts, [.melted: 1, .quenched: 1])
    }

    /// Water at 0 °C, 10 e short of the 1280 it gives when it freezes.
    private let nearlyFrozen = ThermalCellState(temperature: -320, latentHeat: -1_270)

    func testWaterFrozenByIceCountsFrozen() throws {
        var simulation = sealedRow([initial(.ice), (.water, nearlyFrozen)])
        try advance(&simulation, ticks: 4)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 9, y: 8)), .ice)
        assertCounts(simulation.phaseChangeCounts, [.frozen: 1])
    }

    func testCooledSteamCountsCondensed() throws {
        let nearlyCold = ThermalCellState(temperature: 1_280, latentHeat: -445)
        var simulation = sealedRow([(.steam, nearlyCold)])
        assertCounts(simulation.phaseChangeCounts, [:])
        try advance(&simulation, ticks: 4)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 8, y: 8)), .water)
        assertCounts(simulation.phaseChangeCounts, [.condensed: 1])
    }

    func testCooledLavaCountsHardened() throws {
        let nearlyCold = ThermalCellState.lava(energyAboveHardening: 1)
        var simulation = sealedRow([(.lava, nearlyCold)])
        try advance(&simulation, ticks: 4)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 8, y: 8)), .solid)
        assertCounts(simulation.phaseChangeCounts, [.hardened: 1])
    }

    func testLavaBoilingWaterCountsQuenched() throws {
        var simulation = sealedRow([initial(.lava), initial(.water)])
        try advance(&simulation, ticks: 3)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 8, y: 8)), .lava)
        assertCounts(simulation.phaseChangeCounts, [.quenched: 1])
    }

    func testLavaHardenedByItsQuenchCountsQuenchedOnly() throws {
        var simulation = sealedRow([(.lava, .lava(energyAboveHardening: ThermalCellState.waterBoilPrice)), initial(.water)])
        try advance(&simulation, ticks: 3)
        XCTAssertEqual(simulation.material(at: CellPosition(x: 8, y: 8)), .solid)
        assertCounts(simulation.phaseChangeCounts, [.quenched: 1])
    }

    func testFireBoilingWaterCountsQuenched() throws {
        var simulation = sealedRow([initial(.fire), initial(.water)])
        try advance(&simulation, ticks: 3)
        assertCounts(simulation.phaseChangeCounts, [.quenched: 1])
    }

    func testHotAndBurningFlammablesBoilingWaterCountQuenched() throws {
        for state in [ThermalCellState(ignitionUnits: 100), ThermalCellState(ignitionUnits: 300, isBurning: true)] {
            var simulation = sealedRow([(.pitch, state), initial(.water)])
            try advance(&simulation, ticks: 3)
            XCTAssertEqual(simulation.material(at: CellPosition(x: 9, y: 8)), .steam)
            assertCounts(simulation.phaseChangeCounts, [.quenched: 1])
        }
    }

    /// The heated cell boils the water inside the heat source's action, which
    /// must carry the count.
    func testWaterBoiledByAFlammableHeatedFromLavaOrFireCountsQuenched() throws {
        for source in [Material.lava, .fire] {
            var simulation = sealedRow([initial(source), initial(.pitch), initial(.water)])
            try advance(&simulation, ticks: 5)
            XCTAssertEqual(simulation.material(at: CellPosition(x: 10, y: 8)), .steam, "\(source)")
            assertCounts(simulation.phaseChangeCounts, [.quenched: 1])
        }
    }

    func testCountsAreTheSameAtEveryWorkerCount() throws {
        func run(workers: Int) throws -> (counts: PhaseChangeCounts, digest: UInt64) {
            var simulation = Simulation(seed: 11, schedule: try .phased(workers: workers))
            let materials: [Material] = [.ice, .water, .lava, .solid, .ice, .water, .water]
            for y in 0..<64 {
                for x in 0..<128 {
                    let index = (x / 3 + y / 2 * 5) % materials.count
                    simulation.set(materials[index], at: CellPosition(x: x, y: y),
                                   thermal: index == 5 ? nearlyFrozen : nil)
                }
            }
            let region = ChunkRegion(x: 0...1, y: 0...0)
            for _ in 0..<20 { try simulation.advance(activeChunks: region) }
            return (simulation.phaseChangeCounts, simulation.snapshot.digest)
        }
        let one = try run(workers: 1)
        for kind in [PhaseChangeKind.melted, .frozen, .quenched] {
            XCTAssertGreaterThan(one.counts[kind], 0, kind.rawValue)
        }
        for workers in [2, 4] {
            let other = try run(workers: workers)
            XCTAssertEqual(other.counts, one.counts, "\(workers) workers")
            XCTAssertEqual(other.digest, one.digest, "\(workers) workers")
        }
    }
}
