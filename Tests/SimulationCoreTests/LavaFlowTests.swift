import XCTest
@testable import SimulationCore

final class LavaFlowTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { CellPosition(x: x, y: y) }

    /// The eight cells around the origin.
    private let ring = [(0, -1), (1, 0), (-1, 0), (0, 1), (-1, -1), (1, -1), (-1, 1), (1, 1)]

    private func lavaCount(_ snapshot: SimulationSnapshot, x: ClosedRange<Int>, y: ClosedRange<Int>) throws -> Int {
        var count = 0
        for cy in y {
            for cx in x where try snapshot.material(at: p(cx, cy)) == .lava { count += 1 }
        }
        return count
    }

    /// Lava at the origin enclosed by solid, enqueued for tick 1.
    private func boxedLava(seed: UInt64) throws -> Simulation {
        var sim = Simulation(seed: seed)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
        for (x, y) in ring { try sim.enqueue(.init(tick: 1, position: p(x, y), material: .solid)) }
        return sim
    }

    // MARK: - Flowing through fire

    func testLavaFallsIntoFireBelow() throws {
        var sim = Simulation(seed: 11)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .fire))
        try sim.advance()
        try sim.setThermalState(ThermalCellState(temperature: 12_000, isBurning: true, fireElapsed: 5), at: p(0, 0))
        try sim.enqueue(.init(tick: 2, position: p(0, 1), material: .lava))
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .fire)
        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(try snapshot.material(at: p(0, 0)), .lava)
        XCTAssertEqual(try snapshot.thermalState(at: p(0, 0)).temperature, 17_280, accuracy: 8)
        XCTAssertFalse(try snapshot.thermalState(at: p(0, 0)).isBurning)
        XCTAssertEqual(try snapshot.material(at: p(0, 1)), .empty)
        XCTAssertEqual(try snapshot.thermalState(at: p(0, 1)), .zero)
        XCTAssertEqual(try lavaCount(snapshot, x: -2...2, y: -2...3), 1)
    }

    func testLavaFlowsSidewaysIntoFire() throws {
        var sim = Simulation(seed: 12)
        for x in -1...1 { try sim.enqueue(.init(tick: 1, position: p(x, -1), material: .solid)) }
        try sim.enqueue(.init(tick: 1, position: p(-1, 0), material: .solid))
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .fire))
        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(try snapshot.material(at: p(1, 0)), .lava)
        XCTAssertEqual(try snapshot.thermalState(at: p(1, 0)).temperature, 17_280, accuracy: 8)
        XCTAssertEqual(try snapshot.material(at: p(0, 0)), .empty)
        XCTAssertEqual(try snapshot.thermalState(at: p(0, 0)), .zero)
        XCTAssertEqual(try lavaCount(snapshot, x: -2...2, y: -2...2), 1)
    }

    func testLavaFlowsDiagonallyThroughFire() throws {
        var sim = Simulation(seed: 13)
        for (x, y) in [(0, -1), (-1, 0), (-1, -1)] {
            try sim.enqueue(.init(tick: 1, position: p(x, y), material: .solid))
        }
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .lava))
        try sim.enqueue(.init(tick: 1, position: p(1, 0), material: .fire))
        try sim.enqueue(.init(tick: 1, position: p(1, -1), material: .fire))
        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(try snapshot.material(at: p(1, -1)), .lava)
        XCTAssertEqual(try snapshot.material(at: p(1, 0)), .fire)
        XCTAssertEqual(try snapshot.material(at: p(0, 0)), .empty)
        XCTAssertEqual(try lavaCount(snapshot, x: -2...2, y: -2...2), 1)
    }

    /// Lava falls into a live fire cell placed by command. Commands apply
    /// before the tick's material pass, and fire younger than two turns does
    /// not spread, so nothing else writes (0, 0).
    func testLavaFallsIntoFreshlyPlacedFire() throws {
        var sim = Simulation(seed: 0)
        try sim.enqueue(.init(tick: 1, position: p(0, 0), material: .fire))
        try sim.advance()
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .fire)
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 1)), .empty)
        try sim.enqueue(.init(tick: 2, position: p(0, 1), material: .lava))
        try sim.advance()
        let snapshot = sim.snapshot
        XCTAssertEqual(try snapshot.material(at: p(0, 0)), .lava, "lava must fall into the fire cell")
        XCTAssertNotEqual(try snapshot.material(at: p(0, 1)), .lava)
        XCTAssertEqual(try lavaCount(snapshot, x: -2...2, y: -2...2), 1)
    }

    // MARK: - Cooling

    func testFreshLavaCoolsSlowerThanOnePerTick() throws {
        var sim = try boxedLava(seed: 21)
        for _ in 0..<1000 { try sim.advance() }
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .lava)
        // Per exchange turn (four ticks) the lava loses 1 e itself and at most 2 e to
        // each of its four rock neighbours.
        let lost = ThermalCellState.freshLavaEnergy
            - (try sim.snapshot.thermalState(at: p(0, 0))).lavaEnergyAboveHardening
        XCTAssertGreaterThanOrEqual(lost, 1000 / 4)
        XCTAssertLessThanOrEqual(lost, 9 * 1000 / 4)
    }

    func testIsolatedLavaStaysMoltenFor10000Ticks() throws {
        var sim = try boxedLava(seed: 22)
        for _ in 0..<10000 { try sim.advance() }
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .lava)
        let lost = ThermalCellState.freshLavaEnergy
            - (try sim.snapshot.thermalState(at: p(0, 0))).lavaEnergyAboveHardening
        XCTAssertGreaterThanOrEqual(lost, 10000 / 4)
        XCTAssertLessThanOrEqual(lost, 9 * 10000 / 4)
    }

    func testLavaOneUnitAboveHardeningSolidifiesOnItsNextExchangeTurn() throws {
        var sim = try boxedLava(seed: 0)
        try sim.advance()
        try sim.setThermalState(.lava(energyAboveHardening: 1), at: p(0, 0))
        // A tile has its exchange turn every fourth tick.
        for _ in 0..<4 { try sim.advance() }
        XCTAssertEqual(try sim.snapshot.material(at: p(0, 0)), .solid)
        let rock = try sim.snapshot.thermalState(at: p(0, 0)).temperatureCelsius
        XCTAssertEqual(rock, 700, accuracy: 3, "the new rock is as hot as the lava was")
    }

    // MARK: - Determinism

    func testLavaThroughFireReplayIsDeterministic() throws {
        var simulations = try (0..<2).map { _ in
            var sim = Simulation(seed: 77)
            for x in -10...10 { try sim.enqueue(.init(tick: 1, position: p(x, -1), material: .solid)) }
            for y in 0...3 {
                for x in -4...4 { try sim.enqueue(.init(tick: 1, position: p(x, y), material: .fire)) }
            }
            for y in 6...8 {
                for x in -1...1 { try sim.enqueue(.init(tick: 1, position: p(x, y), material: .lava)) }
            }
            return sim
        }
        var sawFireBecomeLava = false
        var previous = simulations[0].snapshot
        for tick in 1...120 {
            for index in simulations.indices { try simulations[index].advance() }
            let snapshot = simulations[0].snapshot
            XCTAssertEqual(snapshot.digest, simulations[1].snapshot.digest, "tick \(tick)")
            if !sawFireBecomeLava {
                search: for y in 0...3 {
                    for x in -4...4
                    where try previous.material(at: p(x, y)) == .fire && snapshot.material(at: p(x, y)) == .lava {
                        sawFireBecomeLava = true
                        break search
                    }
                }
            }
            previous = snapshot
        }
        XCTAssertTrue(sawFireBecomeLava, "lava must flow into the fire block")
    }
}
