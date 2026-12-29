@testable import SandboxScenarios
import SimulationCore
import XCTest

/// The `witch-death-collapse` showcase: lava kills the standing witch and her
/// body falls over and comes to rest within the time box.
final class WitchDeathCollapseTests: XCTestCase {
    /// Completed ticks at which the advertised events happen.
    private struct Events: Equatable {
        var death = 0
        /// The last tick on which a joint moved.
        var lastMotion = 0
        /// The first tick with a finished collapse.
        var finish = 0
    }

    /// The events the duration rationale names.
    private static let measured = Events(death: 122, lastMotion: 207, finish: 208)
    private let scenario = SandboxScenario.witchDeathCollapse

    /// Plays the scenario and calls `body` with the run after every tick.
    private func play(_ body: (Int, CaveRun) throws -> Void) throws -> Events {
        var runner = try SandboxRunner(scenario: scenario)
        var events = Events()
        var positions = runner.run.witchBody.positions
        while !runner.isFinished {
            try runner.step()
            let run = runner.run
            if events.death == 0, run.outcome == .died { events.death = runner.tick }
            if events.finish == 0, run.isCollapseFinished { events.finish = runner.tick }
            if run.witchBody.positions != positions { events.lastMotion = runner.tick }
            positions = run.witchBody.positions
            try body(runner.tick, run)
        }
        return events
    }

    /// Her head's height above her lower foot, Q8.
    private func headHeight(_ body: WitchBody) -> Int32 {
        func y(_ joint: WitchRig.Joint) -> Int32 { body.positions[joint.rawValue].y }
        return y(.head) - min(y(.footNear), y(.footFar))
    }

    func testSheDiesInTheLavaAndComesToRestInsideTheTimeBox() throws {
        var beforeDeath: WitchBody?
        var last: CaveRun?
        let events = try play { tick, run in
            if run.outcome == .playing { beforeDeath = run.witchBody }
            for position in run.witchBody.positions {
                let cell = CellPosition(x: Int(position.x) >> 8, y: Int(position.y) >> 8)
                XCTAssertFalse(run.simulation.materialForGameplay(at: cell).blocksCharacter, "tick \(tick): \(cell)")
            }
            last = run
        }
        let run = try XCTUnwrap(last)

        XCTAssertEqual(events, Self.measured)
        XCTAssertEqual(run.causeOfDeath, .lava)
        XCTAssertGreaterThan(headHeight(try XCTUnwrap(beforeDeath)), 4 * 256, "she stands until she dies")
        XCTAssertLessThanOrEqual(abs(headHeight(run.witchBody)), 3 * 256, "she lies")
        XCTAssertEqual(run.witchBody.collapseSteps, events.finish - events.death)
        XCTAssertLessThan(run.witchBody.collapseSteps, WitchBody.maximumCollapseSteps, "at rest, not cut off")
        XCTAssertNil(run.witchBody.lastError)
    }

    func testTheTimeBoxHasNoIdleTail() throws {
        let events = try play { _, _ in }
        XCTAssertEqual(scenario.durationTicks, events.finish + 8)
        for tick in [events.death, events.finish] {
            XCTAssertTrue(scenario.durationRationale.contains(" \(tick)"), "\(tick)")
        }
    }
}
