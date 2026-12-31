import XCTest
@testable import SimulationCore

final class SteamLiquidInteractionTests: XCTestCase {
    private let origin = CellPosition(x: 0, y: 0)

    // Helper: build a column of material
    private func column(_ material: Material, x: Int, yStart: Int, count: Int) -> [SimulationCommand] {
        (0..<count).map { SimulationCommand(tick: 1, position: .init(x: x, y: yStart + $0), material: material) }
    }

    // Helper to get material at position (non-throwing wrapper for use in closures)
    private func materialAt(_ snapshot: SimulationSnapshot, _ pos: CellPosition) -> Material {
        try! snapshot.material(at: pos)
    }

    // Steam rises through a water column taller than the displacement climb
    // reaches, so it swaps with the water above it: the water stays in the
    // sealed column and refills the cells below the steam.
    func testSteamRisesThroughTallWaterColumnBySwapping() throws {
        var sim = Simulation(seed: 42)
        let wallHeight = 300
        for y in -1..<wallHeight {
            try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: -1, y: y), material: .solid))
            try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 1, y: y), material: .solid))
        }
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: -2), material: .solid))
        for y in 0..<50 {
            try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: y), material: .water))
        }
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: -1), material: .steam))
        try sim.advance()
        for _ in 0..<20 { try sim.advance() }
        let snapshot = sim.snapshot
        let steamY = (-1...wallHeight).first { materialAt(snapshot, .init(x: 0, y: $0)) == .steam }
        let waterCount = (-1...wallHeight).count { materialAt(snapshot, .init(x: 0, y: $0)) == .water }

        XCTAssertNotNil(steamY)
        XCTAssertGreaterThan(steamY ?? 0, 10)
        XCTAssertEqual(waterCount, 50)
        XCTAssertTrue((-1..<(steamY ?? -1)).allSatisfy { materialAt(snapshot, .init(x: 0, y: $0)) == .water },
                      "the water refills every cell below the steam")
    }

    // A water surface within the four-row climb of the steam is pushed up: the
    // water goes on top of the column, not into the cell the steam left.
    func testSteamLiftsShortWaterColumnAboveItself() throws {
        var sim = Simulation(seed: 7)
        for y in -1...8 {
            try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: -1, y: y), material: .solid))
            try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 1, y: y), material: .solid))
        }
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: -1), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 0), material: .steam))
        for command in column(.water, x: 0, yStart: 1, count: 2) {
            try sim.enqueue(command)
        }

        try sim.advance()

        let snapshot = sim.snapshot
        XCTAssertEqual(materialAt(snapshot, .init(x: 0, y: 0)), .empty)
        XCTAssertEqual(materialAt(snapshot, .init(x: 0, y: 1)), .steam)
        XCTAssertEqual(materialAt(snapshot, .init(x: 0, y: 3)), .water,
                       "water rises above the old surface at y=2")
        XCTAssertEqual((0...8).count { materialAt(snapshot, .init(x: 0, y: $0)) == .water }, 2)
    }

    // When upward displacement is blocked by a solid, steam swaps with water.
    func testSteamSwapsWithWaterWhenDisplacementBlocked() throws {
        var sim = Simulation(seed: 123)
        // Solid walls on sides at y=0 and y=1 (to block side displacement) and ceiling at y=2 (to block upward displacement)
        // Floor at y=-1 to prevent water from falling after swap
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: -1, y: 0), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 1, y: 0), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: -1, y: 1), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 1, y: 1), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 2), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 1, y: 2), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: -1, y: 2), material: .solid))
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: -1), material: .solid))
        // Water at y=1
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .water))
        // Steam at y=0
        try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 0), material: .steam))

        try sim.advance()

        let snapshot = sim.snapshot
        // Steam at y=1, water at y=0
        XCTAssertEqual(materialAt(snapshot, .init(x: 0, y: 1)), .steam)
        XCTAssertEqual(materialAt(snapshot, .init(x: 0, y: 0)), .water)
    }

    // Deterministic steam accelerates upward and respects its four-cell sweep cap.
    func testSteamVerticalSpeedInAir() throws {
        var simulation = Simulation(seed: 1)
        try simulation.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 0), material: .steam))
        for _ in 0..<100 { try simulation.advance() }

        let steamY = (0...500).first { materialAt(simulation.snapshot, .init(x: 0, y: $0)) == .steam }
        XCTAssertNotNil(steamY)
        XCTAssertGreaterThan(steamY ?? 0, 300)
        let motion = try simulation.snapshot.motionState(at: .init(x: 0, y: steamY ?? 0))
        XCTAssertEqual(motion.velocityYQ8, 1024)
        XCTAssertTrue((0...255).contains(motion.travelRemainderQ8))
    }

    // 4. Falling water/oil/sand/gold/ice pass through steam without getting stuck
    func testFallingMaterialsPassThroughSteam() throws {
        // Water falling through steam
        var simWater = Simulation(seed: 10)
        try simWater.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .steam))
        try simWater.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 2), material: .water))
        for i in 0..<10 { try simWater.advance(); print("Water tick \(i): steam at y=\(findY(simWater, .steam)), water at y=\(findY(simWater, .water))") }
        let waterPos = (0...10).first { y in materialAt(simWater.snapshot, .init(x: 0, y: y)) == .water } ?? -1
        print("Water final: waterPos=\(waterPos)")
        XCTAssertLessThan(waterPos, 1, "Water should fall below steam's original position")

        // Oil falling through steam
        var simOil = Simulation(seed: 11)
        try simOil.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .steam))
        try simOil.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 2), material: .oil))
        for i in 0..<10 { try simOil.advance(); print("Oil tick \(i): steam at y=\(findY(simOil, .steam)), oil at y=\(findY(simOil, .oil))") }
        let oilPos = (0...10).first { y in materialAt(simOil.snapshot, .init(x: 0, y: y)) == .oil } ?? -1
        print("Oil final: oilPos=\(oilPos)")
        XCTAssertLessThan(oilPos, 1)

        // Sand falling through steam
        var simSand = Simulation(seed: 12)
        try simSand.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .steam))
        try simSand.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 2), material: .sand))
        for i in 0..<10 { try simSand.advance(); print("Sand tick \(i): steam at y=\(findY(simSand, .steam)), sand at y=\(findY(simSand, .sand))") }
        let sandPos = (0...10).first { y in materialAt(simSand.snapshot, .init(x: 0, y: y)) == .sand } ?? -1
        print("Sand final: sandPos=\(sandPos)")
        XCTAssertLessThan(sandPos, 1)

        // Gold falling through steam
        var simGold = Simulation(seed: 13)
        try simGold.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .steam))
        try simGold.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 2), material: .gold))
        for i in 0..<10 { try simGold.advance(); print("Gold tick \(i): steam at y=\(findY(simGold, .steam)), gold at y=\(findY(simGold, .gold))") }
        let goldPos = (0...10).first { y in materialAt(simGold.snapshot, .init(x: 0, y: y)) == .gold } ?? -1
        print("Gold final: goldPos=\(goldPos)")
        XCTAssertLessThan(goldPos, 1)

        // Ice falling through steam
        var simIce = Simulation(seed: 14)
        try simIce.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 1), material: .steam))
        try simIce.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: 2), material: .ice))
        for i in 0..<10 { try simIce.advance(); print("Ice tick \(i): steam at y=\(findY(simIce, .steam)), ice at y=\(findY(simIce, .ice))") }
        let icePos = (0...10).first { y in materialAt(simIce.snapshot, .init(x: 0, y: y)) == .ice } ?? -1
        print("Ice final: icePos=\(icePos)")
        XCTAssertLessThan(icePos, 1)
    }
    
    private func findY(_ sim: Simulation, _ material: Material) -> Int {
        for y in -10...10 {
            if (try? sim.snapshot.material(at: .init(x: 0, y: y))) == material { return y }
        }
        return -999
    }

    // 5. Deterministic replay: same seed produces identical steam column rise
    func testDeterministicSteamColumnRise() throws {
        func runSimulation(seed: UInt64) throws -> [CellPosition: Material] {
            var sim = Simulation(seed: seed)
            // Add walls to prevent side dissipation
            let wallHeight = 110
            for y in -1..<wallHeight {
                try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: -1, y: y), material: .solid))
                try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 1, y: y), material: .solid))
            }
            for y in 0..<50 { try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: y), material: .water)) }
            try sim.enqueue(SimulationCommand(tick: 1, position: .init(x: 0, y: -1), material: .steam))
            // Apply tick 1, then heat the steam so it lasts
            try sim.advance()
            try sim.setThermalState(ThermalCellState(temperature: 20_000), at: .init(x: 0, y: -1))
            for _ in 0..<799 { try sim.advance() }
            var result: [CellPosition: Material] = [:]
            for y in -1...55 {
                result[.init(x: 0, y: y)] = try sim.snapshot.material(at: .init(x: 0, y: y))
            }
            return result
        }

        let run1 = try runSimulation(seed: 999)
        let run2 = try runSimulation(seed: 999)
        XCTAssertEqual(run1, run2, "Deterministic replay must be bit-for-bit identical")
    }
}