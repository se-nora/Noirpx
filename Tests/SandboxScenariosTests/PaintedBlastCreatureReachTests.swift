@testable import SandboxScenarios
import SimulationCore
import XCTest

final class PaintedBlastCreatureReachTests: XCTestCase {
    func testThePaintedBlastKillsTheDistantCrawlerAndSparesThePlayerWithinTheTimeBox() throws {
        let scenario = SandboxScenario.paintedBlastCreatureReach
        var runner = try SandboxRunner(scenario: scenario)
        let view = (1...110).flatMap { y in (1...190).map { x in CellPosition(x: x, y: y) } }
        // Free blood keeps stepping sideways on the flat floor, so it counts as empty.
        func endState() throws -> [Material] {
            let snapshot = runner.run.simulation.snapshot
            return try view.map {
                let material = try snapshot.material(at: $0)
                return material == .blood ? .empty : material
            }
        }

        let start = try XCTUnwrap(runner.run.creatures.first)
        guard case .paintedBlast(let blast, _)? = scenario.inputs.first?.action else {
            return XCTFail("the scenario starts with a painted blast")
        }
        // Farther than the 4 cells that reach a creature at any radius.
        XCTAssertGreaterThan(max(abs(start.center.x - blast.x), abs(start.center.y - blast.y)), 4)

        var previous = try endState()
        var changeTicks: [Int] = []
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(runner.tick)")
            // A completed level stops the simulation, so the blast would not apply.
            XCTAssertFalse(runner.run.isLevelComplete, "tick \(runner.tick)")
            let creature = runner.run.creatures.first
            if runner.tick < 31 {
                XCTAssertEqual(creature?.alive, true, "tick \(runner.tick)")
            } else if runner.tick == 31 {
                XCTAssertEqual(creature?.alive, false, "the blast kills the crawler")
                XCTAssertEqual(creature?.lastDamageSource, .explosion)
            }
            let current = try endState()
            if current != previous { changeTicks.append(runner.tick) }
            previous = current
        }

        XCTAssertTrue(changeTicks.contains(31), "the blast changes the view")
        let settled = try XCTUnwrap(changeTicks.last)
        XCTAssertTrue((settled + 1...settled + 10).contains(scenario.durationTicks),
                      "durationTicks \(scenario.durationTicks), view last changed at tick \(settled)")
    }
}
