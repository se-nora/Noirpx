@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

/// The `generated-water-basin-wade` showcase: in a generated cave the character
/// sinks into water deeper than it is tall, climbs out on the far side and reaches
/// a slime puddle within the time box.
final class GeneratedWaterBasinWadeTests: XCTestCase {
    /// Completed ticks at which the body first touches the water, is first wholly
    /// under it, last was, is first wholly past it, and then first touches slime.
    private struct Events: Equatable {
        var entersWater = 0
        var goesUnder = 0
        var lastUnder = 0
        var leavesWater = 0
        var entersSlime = 0
    }

    /// The water and the slime puddle, in the stored window.
    private static let waterColumns = 28...55
    private static let waterRows = 12...29
    private static let slimeColumns = 98...110

    /// The catalog keeps the cells as text, so that reading it generates no cave.
    func testTheStoredCellsAreThoseOfTheGeneratedCave() throws {
        let scenario = SandboxScenario.generatedWaterBasinWade
        let window = SandboxScenario.generatedWaterBasinWindow
        let (width, height) = (768, 384)
        let inspected = CaveWorldGenerator(
            seed: scenario.seed, width: width, height: height,
            biomeConfig: CaveBiomeRoster.config(forLevel: 7, height: height)
        ).generateBasinInspected()
        func inWindow(_ basin: CaveBasin) -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
            (basin.columns.lowerBound - window.x...basin.columns.upperBound - window.x,
             basin.rows.lowerBound - window.y...basin.rows.upperBound - window.y)
        }
        let puddles = inspected.basins.filter { $0.kind == .puddle }
        XCTAssertTrue(puddles.contains {
            $0.liquid == .water && inWindow($0) == (columns: Self.waterColumns, rows: Self.waterRows)
        })
        XCTAssertTrue(puddles.contains { $0.liquid == .slime && inWindow($0).columns == Self.slimeColumns })
        XCTAssertEqual(scenario.cave.map { ThermalCellState.temperature(celsius: $0.ambientCelsius) },
                       CaveBiomeRoster.ambientTemperature(forLevel: 7))

        var stored = [[Material]](repeating: [Material](repeating: .empty, count: window.width), count: window.height)
        for shape in try XCTUnwrap(scenario.cave).layout.shapes {
            for column in shape.rect.x..<(shape.rect.x + shape.rect.width) { stored[shape.rect.y][column] = shape.material }
        }
        let generated = (0..<window.height).map { row in
            (0..<window.width).map { column in
                inspected.world.material(at: CellPosition(x: window.x + column - width / 2,
                                                          y: window.y + row - height / 2))
            }
        }
        let symbols: [Material: String] = [.empty: ".", .solid: "#", .water: "w", .gold: "g", .slime: "l", .sand: "s", .pitch: "p", .lava: "v"]
        XCTAssertTrue(stored == generated, "store these rows:\n" + generated.reversed().map { row in
            row.map { symbols[$0] ?? "(\($0))" }.joined()
        }.joined(separator: "\n"))
    }

    func testSinksIntoTheWaterAndClimbsOutToTheSlime() throws {
        let scenario = SandboxScenario.generatedWaterBasinWade
        XCTAssertGreaterThan(Self.waterRows.count, FixtureCharacter.height)

        var runner = try SandboxRunner(scenario: scenario)
        XCTAssertLessThan(runner.run.character.position.x + FixtureCharacter.width, Self.waterColumns.lowerBound)
        var events = Events()
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            let position = runner.run.character.position
            func touches(_ material: Material) -> Bool {
                (0..<FixtureCharacter.height).contains { row in
                    (0..<FixtureCharacter.width).contains { column in
                        runner.run.simulation.materialForGameplay(
                            at: CellPosition(x: position.x + column, y: position.y + row)) == material
                    }
                }
            }
            if events.entersWater == 0, touches(.water) { events.entersWater = runner.tick }
            if Self.waterColumns.contains(position.x), position.y + FixtureCharacter.height - 1 <= Self.waterRows.upperBound {
                if events.goesUnder == 0 { events.goesUnder = runner.tick }
                events.lastUnder = runner.tick
            }
            if events.leavesWater == 0, position.x > Self.waterColumns.upperBound { events.leavesWater = runner.tick }
            if events.leavesWater > 0, events.entersSlime == 0, touches(.slime) { events.entersSlime = runner.tick }
        }
        XCTAssertEqual(events, Events(entersWater: 56, goesUnder: 61, lastUnder: 120, leavesWater: 162, entersSlime: 209))
        XCTAssertTrue(Self.slimeColumns.contains(runner.run.character.position.x))
        XCTAssertEqual(runner.run.health, runner.run.maxHealth)
    }
}
