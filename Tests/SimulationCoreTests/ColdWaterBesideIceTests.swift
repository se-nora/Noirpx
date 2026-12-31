import XCTest
@testable import SimulationCore

/// Water that rests at an ambient temperature below 0 °C beside ice, in a rock
/// pit x 10...13, y 10...12, with walls up to y 15, of a world at one
/// temperature. Every cell starts in its start state, so nothing marks a row
/// before the ice acts.
final class ColdWaterBesideIceTests: XCTestCase {
    private static let origin = ChunkPosition(x: 0, y: 0)

    private func pit(celsius: Int, iceColumns: ClosedRange<Int>?) -> Simulation {
        var simulation = Simulation(seed: 1)
        simulation.ambientField = .uniform(ThermalCellState.temperature(celsius: celsius))
        for x in 9...14 {
            for y in 9...15 where x == 9 || x == 14 || y == 9 {
                simulation.set(.solid, at: CellPosition(x: x, y: y))
            }
        }
        for x in 10...13 {
            for y in 10...12 {
                simulation.set(iceColumns?.contains(x) == true ? .ice : .water, at: CellPosition(x: x, y: y))
            }
        }
        return simulation
    }

    private func counts(_ simulation: Simulation) -> (water: Int, ice: Int) {
        let counts = simulation.materialCounts(in: ThermalTestRegion(x: 0...63, y: 0...63))
        return (counts[.water, default: 0], counts[.ice, default: 0])
    }

    func testRestingColdWaterBesideRestingIceFreezes() throws {
        var simulation = pit(celsius: -5, iceColumns: 10...10)
        XCTAssertEqual(simulation.warmTileRows(at: Self.origin)?.isEmpty, true, "every cell starts at rest")
        XCTAssertEqual(counts(simulation).water, 9)
        for _ in 0..<3_600 {
            try simulation.advance()
        }
        XCTAssertEqual(counts(simulation).water, 0, "\(simulation.phaseChangeCounts)")
        XCTAssertEqual(counts(simulation).ice, 12)
        XCTAssertEqual(simulation.phaseChangeCounts.frozen, 9)
    }

    func testIceFallingIntoRestingColdWaterFreezesIt() throws {
        var simulation = pit(celsius: -5, iceColumns: nil)
        simulation.set(.ice, at: CellPosition(x: 12, y: 20))
        for _ in 0..<3_600 {
            try simulation.advance()
        }
        XCTAssertEqual(counts(simulation).water, 0, "\(simulation.phaseChangeCounts)")
        XCTAssertEqual(counts(simulation).ice, 13)
    }

    func testRestingColdWaterWithoutIceStaysWater() throws {
        var simulation = pit(celsius: -5, iceColumns: nil)
        for _ in 0..<600 {
            try simulation.advance()
        }
        XCTAssertEqual(counts(simulation).water, 12)
        XCTAssertEqual(simulation.warmTileRows(at: Self.origin)?.isEmpty, true)
    }

    func testIceInWaterAtTwentyDegreesMelts() throws {
        var simulation = pit(celsius: 20, iceColumns: 10...10)
        for _ in 0..<3_600 {
            try simulation.advance()
        }
        XCTAssertEqual(counts(simulation).water, 12)
        XCTAssertEqual(simulation.phaseChangeCounts.frozen, 0)
    }
}
