@testable import SandboxScenarios
@testable import SimulationCore
import XCTest

/// The `generated-shaft-descent` showcase: in a generated cave the character falls
/// down the shaft and walks through a carved tunnel within the time box.
final class GeneratedShaftDescentTests: XCTestCase {
    /// Completed ticks at which the body first and last touches the shaft and then
    /// a tunnel.
    private struct Events: Equatable {
        var entersShaft = 0
        var entersTunnel = 0
        var leavesTunnel = 0
    }

    private func covered(by character: FixtureCharacter, width: Int) -> [Int] {
        (0..<FixtureCharacter.height).flatMap { row in
            (0..<FixtureCharacter.width).map { (character.position.y + row) * width + character.position.x + $0 }
        }
    }

    func testDescendsTheShaftAndWalksThroughATunnel() throws {
        let scenario = SandboxScenario.generatedShaftDescent
        let size = SandboxScenario.generatedShaftWorld.size
        let generator = CaveWorldGenerator(seed: scenario.seed, width: size.width, height: size.height)
        let caverns = generator.cavernLayout()
        let tunnel = caverns.connectorCells.subtracting(caverns.ledgeCells)
        let template = try XCTUnwrap(CaveSpawnTemplate.layout(width: size.width, height: size.height))
        let termination = CaveSpawnTemplate.termination(layout: template) { gx, gy in
            caverns.open[gy * size.width + gx]
        }
        var shaft = caverns.shaftCells
        for gy in termination.carveBottomRow..<template.padFloorRow {
            for gx in template.shaftLeftCol...template.shaftRightCol { shaft.insert(gy * size.width + gx) }
        }

        var runner = try SandboxRunner(scenario: scenario)
        var events = Events()
        while !runner.isFinished {
            try runner.step()
            XCTAssertEqual(runner.run.outcome, .playing, "tick \(runner.tick)")
            let cells = covered(by: runner.run.character, width: size.width)
            if events.entersShaft == 0, cells.contains(where: shaft.contains) { events.entersShaft = runner.tick }
            if events.entersShaft > 0, cells.contains(where: tunnel.contains) {
                if events.entersTunnel == 0 { events.entersTunnel = runner.tick }
                events.leavesTunnel = runner.tick + 1
            }
        }
        XCTAssertEqual(events, Events(entersShaft: 12, entersTunnel: 133, leavesTunnel: 148))
        XCTAssertEqual(scenario.durationTicks, events.leavesTunnel + 30)
        XCTAssertGreaterThan(runner.run.health, 0)
    }
}
