@testable import SandboxScenarios
import SimulationCore
import XCTest

final class ExplosionBrushCratersTests: XCTestCase {
    func testBothCratersAppearWithinTheTimeBoxAndTheLargeOneRemovesFarMoreRock() throws {
        let scenario = SandboxScenario.explosionBrushCraters
        var runner = try SandboxRunner(scenario: scenario)
        // The rock mass, split between the two blast centres (x = 40 and 128).
        let smallSide = cells(x: 4...79, y: 4...85)
        let largeSide = cells(x: 80...199, y: 4...85)
        let view = cells(x: 1...207, y: 1...118)
        // Rock that is neither standing nor fallen as sand.
        func removed(_ region: [CellPosition]) -> Int {
            let snapshot = runner.run.simulation.snapshot
            return region.filter {
                let material = try? snapshot.material(at: $0)
                return material != .solid && material != .sand
            }.count
        }
        func materials() throws -> [Material] {
            let snapshot = runner.run.simulation.snapshot
            return try view.map { try snapshot.material(at: $0) }
        }

        var previous = try materials()
        var changeTicks: [Int] = []
        var removedAfterSmall = 0
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            XCTAssertEqual(runner.run.health, runner.run.maxHealth, "tick \(runner.tick)")
            // A completed level stops the simulation, so no blast would apply.
            XCTAssertFalse(runner.run.isLevelComplete, "tick \(runner.tick)")
            let current = try materials()
            if current != previous { changeTicks.append(runner.tick) }
            previous = current
            if runner.tick == 10 {
                XCTAssertEqual(removed(smallSide) + removed(largeSide), 0, "the rock is whole before the first blast")
            }
            if runner.tick == 40 {
                removedAfterSmall = removed(smallSide)
                XCTAssertEqual(removed(largeSide), 0, "the large side is whole until its blast")
            }
        }

        // Each blast changes the view in the step that queues and applies it.
        XCTAssertTrue(changeTicks.contains(11), "small blast")
        XCTAssertTrue(changeTicks.contains(41), "large blast")
        XCTAssertGreaterThan(removedAfterSmall, 0)
        XCTAssertGreaterThan(removed(largeSide), 10 * removed(smallSide))
        let lastChange = try XCTUnwrap(changeTicks.last)
        XCTAssertTrue((lastChange...lastChange + 10).contains(scenario.durationTicks),
                      "durationTicks \(scenario.durationTicks), last material change at tick \(lastChange)")
    }

    func testPaintedBlastInputIsValidatedFailClosed() {
        func rejection(center: CellPosition, radius: Int) -> SandboxError? {
            let scenario = SandboxScenario(
                id: "blast-input", title: "Blast input", summary: "One blast.",
                durationTicks: 10, durationRationale: "validation only",
                worldWidth: 32, worldHeight: 32, seed: 1,
                layout: SandboxLayout(shapes: [], player: CellPosition(x: 4, y: 4)),
                inputs: [SandboxInput(tick: 3, action: .paintedBlast(center: center, radius: radius))],
                camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
            do {
                try scenario.validate()
                return nil
            } catch {
                return error as? SandboxError
            }
        }
        let inside = CellPosition(x: 31, y: 31)
        XCTAssertNil(rejection(center: inside, radius: 1))
        XCTAssertNil(rejection(center: inside, radius: BrushShape.maxRadius))
        XCTAssertEqual(rejection(center: CellPosition(x: 32, y: 5), radius: 6), .paintedBlastOutsideWorld(tick: 3))
        for radius in [0, BrushShape.maxRadius + 1] {
            XCTAssertEqual(rejection(center: inside, radius: radius), .invalidBlastRadius(tick: 3, radius: radius))
        }
    }

    private func cells(x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition] {
        y.flatMap { cellY in x.map { CellPosition(x: $0, y: cellY) } }
    }
}
