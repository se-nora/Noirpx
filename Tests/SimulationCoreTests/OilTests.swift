import XCTest
@testable import SimulationCore

final class OilTests: XCTestCase {
    private func p(_ x: Int, _ y: Int = 0) -> CellPosition { .init(x: x, y: y) }
    private var frozen: ChunkRegion { .init(x: 100...100, y: 100...100) }

    func testFlowCarriesAndCoolsThermalStateOnce() throws {
        var s = Simulation(seed: 3)
        let source = p(0, 2), destination = p(0, 1)
        try s.enqueue(SimulationCommand(tick: 1, position: source, material: .oil))
        try s.advance(activeChunks: frozen)
        try s.setThermalState(.init(ignitionUnits: 21), at: source)
        let old = s.snapshot
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: source), .empty)
        XCTAssertEqual(try s.snapshot.material(at: destination), .oil)
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .empty)
        XCTAssertEqual(try s.snapshot.thermalState(at: source), .zero)
        XCTAssertEqual(try s.snapshot.thermalState(at: destination).ignitionUnits, 20)
        XCTAssertEqual(try old.thermalState(at: source).ignitionUnits, 21)
        XCTAssertNotEqual(old.digest, s.snapshot.digest)
    }

    func testMovingBurningOilAgesAndBurnsOut() throws {
        var s = Simulation(seed: 0)
        try s.enqueue(.init(tick: 1, position: p(0, 3), material: .oil))
        try s.advance(activeChunks: frozen)
        try s.setThermalState(.init(ignitionUnits: 80, isBurning: true, burnElapsed: 45), at: p(0, 3))
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0, 2)).burnElapsed, 46)
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0, 1)).burnElapsed, 47)
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .empty)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0, 1)), .zero)
    }

    func testOilBurnoutTurnCanStillHeatPitch() throws {
        var s = Simulation(seed: 0)
        for (m, position) in [(Material.oil, p(0)), (.pitch, p(1))] {
            try s.enqueue(SimulationCommand(tick: 1, position: position, material: m))
        }
        try s.advance(activeChunks: frozen)
        let lastTurn = ThermalCellState(ignitionUnits: 80, isBurning: true, burnElapsed: 47)
        try s.setThermalState(lastTurn, at: p(0))
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .empty)
        XCTAssertEqual(try s.snapshot.material(at: p(0, -1)), .empty)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(1)).ignitionUnits, 40)
    }

    func testBurningOilSpreadsToOnlyOneNeighborBeforeMoving() throws {
        var s = Simulation(seed: 0)
        for (m, position) in [(Material.oil, p(0, 1)), (.pitch, p(-1, 1)), (.pitch, p(1, 1))] {
            try s.enqueue(.init(tick: 1, position: position, material: m))
        }
        try s.advance(activeChunks: frozen)
        try s.setThermalState(.init(ignitionUnits: 80, isBurning: true), at: p(0, 1))
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0)).burnElapsed, 1)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(-1, 1)).ignitionUnits, 0)
        // Restore the source alongside its neighbors to test the second processed turn.
        try s.enqueue(.init(tick: 3, position: p(0), material: .empty))
        try s.enqueue(.init(tick: 3, position: p(0, 1), material: .oil))
        try s.advance(activeChunks: frozen)
        try s.setThermalState(.init(ignitionUnits: 80, isBurning: true, burnElapsed: 1), at: p(0, 1))
        try s.advance()
        let heats = try [p(-1, 1), p(1, 1)].map { try s.snapshot.thermalState(at: $0).ignitionUnits }
        XCTAssertEqual(heats.sorted(), [0, 40])
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0)).burnElapsed, 2)
    }

    func testFireIgnitesOilThenOilIgnitesPitchWithDelay() throws {
        func run() throws -> [UInt64] {
            var s = Simulation(seed: 0)
            for (material, position) in [(Material.fire, p(-1)), (.oil, p(0)), (.pitch, p(1)),
                                         (.solid, p(0, -1)), (.solid, p(0, 1))] {
                try s.enqueue(.init(tick: 1, position: position, material: material))
            }
            var digests: [UInt64] = []
            // The oil (tile 0, phase 0) cools on its own turn before the fire
            // (tile -1, phase 1) heats it, so it reaches 79 on tick 3 and
            // ignites on tick 4 at 78 + 40.
            for tick in 1...8 {
                try s.advance()
                let oil = try s.snapshot.thermalState(at: p(0))
                let pitch = try s.snapshot.thermalState(at: p(1))
                if tick == 2 { XCTAssertEqual(oil.ignitionUnits, 40); XCTAssertFalse(oil.isBurning) }
                if tick == 3 { XCTAssertEqual(oil.ignitionUnits, 79); XCTAssertFalse(oil.isBurning) }
                if tick == 4 { XCTAssertEqual(oil.ignitionUnits, 118); XCTAssertTrue(oil.isBurning); XCTAssertEqual(oil.burnElapsed, 0) }
                if tick == 5 { XCTAssertEqual(oil.burnElapsed, 1); XCTAssertEqual(pitch.ignitionUnits, 0) }
                if tick == 6 { XCTAssertEqual(pitch.ignitionUnits, 40) }
                if tick == 8 { XCTAssertTrue(pitch.isBurning); XCTAssertEqual(pitch.burnElapsed, 0) }
                digests.append(s.snapshot.digest)
            }
            return digests
        }
        XCTAssertEqual(try run(), try run())
    }

    func testBurningPitchIgnitesOilAndTargetWaterCreatesSteam() throws {
        for withWater in [false, true] {
            var s = Simulation(seed: 0)
            for (material, position) in [(Material.pitch, p(0)), (.oil, p(1)),
                                         (.solid, p(1, -1)), (.solid, p(2)),
                                         (withWater ? .water : .solid, p(1, 1))] {
                try s.enqueue(.init(tick: 1, position: position, material: material))
            }
            try s.advance(activeChunks: frozen)
            try s.setThermalState(.init(ignitionUnits: 100, isBurning: true, burnElapsed: 1), at: p(0))
            try s.advance()
            if withWater {
                // Oil + water creates steam at water position
                XCTAssertEqual(try s.snapshot.material(at: p(1, 1)), .steam)
                // Oil is extinguished: it keeps its own heat, none here, and burnElapsed
                let oilThermal = try s.snapshot.thermalState(at: p(1))
                XCTAssertEqual(oilThermal.ignitionUnits, 0)
                XCTAssertFalse(oilThermal.isBurning)
                // burnElapsed preserved (was 0 when ignited, now preserved as 0)
                XCTAssertEqual(oilThermal.burnElapsed, 0)
                // The steam starts at 100 °C
                XCTAssertTrue(try s.snapshot.thermalState(at: p(1, 1)).isFreshlyBoiledSteam)
            } else {
                XCTAssertEqual(try s.snapshot.thermalState(at: p(1)).ignitionUnits, 40)
                try s.advance()
                XCTAssertTrue(try s.snapshot.thermalState(at: p(1)).isBurning)
            }
        }
    }

    func testOilWaterCreatesSteamAndExtinguishesOil() throws {
        var s = Simulation(seed: 0)
        for (m, position) in [(Material.oil, p(0)), (.water, p(0, 1))] {
            try s.enqueue(.init(tick: 1, position: position, material: m))
        }
        try s.advance(activeChunks: frozen)
        try s.setThermalState(.init(ignitionUnits: 80, isBurning: true), at: p(0))
        try s.advance()
        // Oil + water creates steam at water position
        XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .steam)
        // Oil goes out and keeps the 190 e of its 3200 that the water did not cost
        let oilThermal = try s.snapshot.thermalState(at: p(0))
        XCTAssertEqual(oilThermal.temperature, 190, accuracy: 8)
        XCTAssertFalse(oilThermal.isBurning)
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .oil)
        // The steam starts at 100 °C
        XCTAssertTrue(try s.snapshot.thermalState(at: p(0, 1)).isFreshlyBoiledSteam)
        try s.advance()
        // Oil flows down with its heat and cools by one unit on its turn
        XCTAssertEqual(try s.snapshot.material(at: p(0, -1)), .oil)
        XCTAssertEqual(try s.snapshot.thermalState(at: p(0, -1)).temperature, 150, accuracy: 8)

        let behavior = MaterialBehavior.forMaterial(.oil)
        let action = behavior.resolve(source: p(0), current: .oil, destinations: [],
                                      direction: 1, maximumY: 10, canVisit: { _ in true },
                                      material: { $0 == self.p(1) ? .water : .empty }, moved: .empty,
                                      secondary: [p(1)])
        // Cold oil doesn't react with water
        XCTAssertTrue(action.writes.isEmpty)
    }

    func testMovementCollisionProposalsAndBoundary() throws {
        let oil = MaterialBehavior.forMaterial(.oil)
        let sand = MaterialBehavior.forMaterial(.sand)
        for blocker in [Material.water, .sand, .oil, .solid, .fire] {
            let below = p(0, -1)
            let world: (CellPosition) -> Material = { $0 == below ? blocker : .empty }
            XCTAssertFalse(oil.destinations(source: p(0), direction: 1, canVisit: { _ in true },
                                            material: world).contains(below))
            if blocker == .oil {
                XCTAssertTrue(sand.destinations(source: p(0), direction: 1, canVisit: { _ in true },
                                                material: world).contains(below))
            }
        }
        var s = Simulation(seed: 0)
        let bottom = p(0, Simulation.coordinateBounds.lowerBound)
        try s.enqueue(.init(tick: 1, position: bottom, material: .oil))
        try s.advance()
        XCTAssertEqual(s.snapshot.fullChunks.flatMap(\.cells).filter { $0 == .oil }.count, 1)
    }

    func testOilWaterSandCollision() throws {
        var s = Simulation(seed: 0)
        let items: [(Material, CellPosition)] = [
            (.water, p(0)), (.oil, p(0, 1)), (.sand, p(0, 2)), (.solid, p(0, -1)),
            (.solid, p(-1)), (.solid, p(1)), (.solid, p(-1, 1)), (.solid, p(1, 1)),
            (.solid, p(-1, 2)), (.solid, p(1, 2))
        ]
        for (m, position) in items {
            try s.enqueue(SimulationCommand(tick: 1, position: position, material: m))
        }
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(0)), .water)
        XCTAssertEqual(try s.snapshot.material(at: p(0, 1)), .sand)
        XCTAssertEqual(try s.snapshot.material(at: p(0, 2)), .oil)
    }

    func testOilCannotCrossFrozenChunkUntilThawed() throws {
        var s = Simulation(seed: 0)
        for (m, position) in [(Material.oil, p(63, 2)), (.solid, p(63, 1)), (.solid, p(62, 2))] {
            try s.enqueue(.init(tick: 1, position: position, material: m))
        }
        try s.advance(activeChunks: .init(x: 0...0, y: 0...0))
        XCTAssertEqual(try s.snapshot.material(at: p(63, 2)), .oil)
        try s.advance()
        XCTAssertEqual(try s.snapshot.material(at: p(64, 1)), .oil)
    }

    func testFrozenChunkWakesOnThawAndFireHeatsOilAcrossTheEdge() throws {
        var s = Simulation(seed: 0)
        for (m, pos) in [(Material.fire, p(63)), (.oil, p(64)), (.solid, p(64, -1)),
                         (.solid, p(65)), (.solid, p(64, 1))] {
            try s.enqueue(.init(tick: 1, position: pos, material: m))
        }
        for _ in 0..<4 { try s.advance(activeChunks: .init(x: 0...0, y: -1...0)) }
        XCTAssertEqual(try s.snapshot.thermalState(at: p(64)), .zero)
        try s.advance()
        XCTAssertEqual(try s.snapshot.thermalState(at: p(64)).ignitionUnits, 40)
    }
}
