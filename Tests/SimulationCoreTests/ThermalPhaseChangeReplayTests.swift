import XCTest
@testable import SimulationCore

/// A world in which every phase change happens is the same for every worker
/// count, through whole game ticks.
final class ThermalPhaseChangeReplayTests: XCTestCase {
    /// Pools of water with ice and lava, burning oil, cold rock and steam over a
    /// chunk corner.
    private func makeWorld(workers: Int) throws -> Simulation {
        var simulation = Simulation(seed: 11, schedule: try .phased(workers: workers))
        for x in -60...59 {
            for y in -40...(-37) { simulation.set(.solid, at: CellPosition(x: x, y: y)) }
        }
        for wall in [-60, -40, -20, 0, 20, 40, 59] {
            for y in -36...20 { simulation.set(.solid, at: CellPosition(x: wall, y: y)) }
        }
        func fill(_ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>, state: ThermalCellState? = nil) {
            for cell in ThermalTestRegion(x: x, y: y).positions { simulation.set(material, at: cell, thermal: state) }
        }
        // Ice melts, and its water boils, beside lava.
        fill(.lava, x: -59 ... -41, y: -36 ... -30)
        fill(.ice, x: -55 ... -45, y: -25 ... -22)
        // Water freezes onto ice far below 0 °C.
        fill(.water, x: -39 ... -21, y: -36 ... -28)
        fill(.ice, x: -35 ... -28, y: -27 ... -24, state: ThermalCellState(temperature: -4_000))
        // Burning oil on water.
        fill(.water, x: -19 ... -1, y: -36 ... -32)
        fill(.oil, x: -19 ... -1, y: -31 ... -28)
        fill(.fire, x: -12 ... -8, y: -27 ... -27)
        // Steam under a cold ceiling condenses.
        fill(.steam, x: 1...19, y: -10...10)
        fill(.solid, x: 1...19, y: 11...14, state: ThermalCellState(temperature: -4_000))
        // A thin film of nearly hardened lava on very cold rock hardens without water.
        fill(.solid, x: 21...39, y: -36 ... -33, state: ThermalCellState(temperature: -5_000))
        fill(.lava, x: 21...39, y: -32 ... -32, state: .lava(energyAboveHardening: 100))
        // Water at 100 °C in pits of hot rock boils by the exchange alone.
        fill(.solid, x: 41...58, y: -36 ... -28, state: ThermalCellState(temperature: 15_000))
        for x in stride(from: 42, through: 58, by: 2) {
            fill(.water, x: x...x, y: -29 ... -28, state: ThermalCellState(temperature: 1_280, latentHeat: 400))
        }
        return simulation
    }

    /// A save refuses a state its material cannot hold, so no tick may leave one.
    private func assertEveryStateCanBeSaved(_ snapshot: SimulationSnapshot, tick: Int) {
        for chunk in snapshot.fullChunks {
            for (index, state) in chunk.thermalStates.enumerated()
            where state != .zero && !SaveCodec.isValidThermalState(state, of: chunk.cells[index]) {
                return XCTFail("tick \(tick), chunk \(chunk.position), cell \(index): \(chunk.cells[index]) \(state)")
            }
        }
    }

    func testEveryWorkerCountPlaysTheSameTicks() throws {
        var worlds = try [1, 4, 16, 64].map { (workers: $0, simulation: try makeWorld(workers: $0)) }
        for tick in 1...600 {
            for index in worlds.indices { try worlds[index].simulation.advance() }
            guard tick % 20 == 0 else { continue }
            let digest = worlds[0].simulation.snapshot.digest
            assertEveryStateCanBeSaved(worlds[0].simulation.snapshot, tick: tick)
            for world in worlds.dropFirst() {
                XCTAssertEqual(world.simulation.snapshot.digest, digest, "\(world.workers) workers, tick \(tick)")
            }
        }
        for world in worlds {
            let counts = world.simulation.phaseChangeCounts
            XCTAssertEqual(counts, worlds[0].simulation.phaseChangeCounts)
            for kind in PhaseChangeKind.allCases {
                XCTAssertGreaterThan(counts[kind], 0, "\(kind)")
            }
        }
    }
}
