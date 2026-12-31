@testable import CaptureComparison
import GamePresentation
@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

final class StreamedStartFloorTests: XCTestCase {
    private let scenario = SandboxScenario.streamedStartFloor

    /// The world's own terrain leaves a gap under the start, and the character
    /// stands on the pad over it through the last tick.
    func testStandsAtTheStartThroughTheLastTick() throws {
        XCTAssertEqual(scenario.runKind, .streamed)
        XCTAssertEqual(try XCTUnwrap(scenario.streamed).start, .spawnPad)
        XCTAssertTrue(scenario.inputs.isEmpty)

        let planned = StreamedWorldGenerator(seed: scenario.seed)
        let terrain = StreamedWorldGenerator(seed: scenario.seed, sanctuaries: planned.sanctuaries,
                                             plannedSpawnPad: nil)
        XCTAssertTrue(terrain.materials(in: planned.spawnPad).contains { !$0.blocksCharacter },
                      "the terrain alone does not carry her")

        var runner = try StreamedSandboxRunner(scenario: scenario, residency: StreamedRunCamera())
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.character.position, runner.run.spawn, "tick \(runner.tick)")
            XCTAssertTrue(runner.run.character.grounded, "tick \(runner.tick)")
        }
        XCTAssertEqual(runner.tick, scenario.durationTicks)
    }
}
