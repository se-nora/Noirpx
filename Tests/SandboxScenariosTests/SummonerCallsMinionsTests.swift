@testable import SandboxScenarios
import SimulationCore
import XCTest

final class SummonerCallsMinionsTests: XCTestCase {
    func testFirstMinionExpiresInTheTimeBox() throws {
        let scenario = SandboxScenario.summonerCallsMinions
        var runner = try SandboxRunner(scenario: scenario)
        var first: (tick: Int, id: UInt64, gap: Int)? = nil
        var expiredTick: Int? = nil

        while !runner.isFinished {
            try runner.step()
            let summoner = try XCTUnwrap(runner.run.creatures.first { $0.kind == .summoner })
            for minion in runner.run.creatures where minion.kind == .minion {
                if first == nil {
                    first = (runner.tick, minion.id, abs(minion.center.x - summoner.center.x))
                }
                if minion.id == first?.id, !minion.alive, expiredTick == nil {
                    expiredTick = runner.tick
                    XCTAssertTrue(summoner.alive, "the minion dies while its summoner lives")
                }
            }
        }

        let call = try XCTUnwrap(first)
        XCTAssertEqual(call.tick, 180)
        XCTAssertLessThanOrEqual(call.gap, 5, "the minion appears beside the summoner")
        XCTAssertEqual(expiredTick, 780, "alive after tick 779, dead after tick 780")
        XCTAssertTrue((15...45).contains(scenario.durationTicks - 780), "shows the death, with no idle tail")
        XCTAssertEqual(runner.run.health, 100, "the player stays outside the fight")
        XCTAssertEqual(runner.run.outcome, .playing)
    }
}
