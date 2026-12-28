@testable import SandboxScenarios
import SimulationCore
import XCTest

final class SummonerCallsMinionsTests: XCTestCase {
    func testTwoMinionsAppearInTheTimeBox() throws {
        let scenario = SandboxScenario.summonerCallsMinions
        var runner = try SandboxRunner(scenario: scenario)
        var known: Set<UInt64> = []
        var calls: [(tick: Int, gap: Int)] = []

        while !runner.isFinished {
            try runner.step()
            for minion in runner.run.creatures where minion.kind == .minion && known.insert(minion.id).inserted {
                let summoner = try XCTUnwrap(runner.run.creatures.first { $0.kind == .summoner })
                calls.append((runner.tick, abs(minion.center.x - summoner.center.x)))
            }
        }

        XCTAssertEqual(calls.map(\.tick), [180, 360])
        XCTAssertTrue(calls.allSatisfy { $0.gap <= 5 }, "each minion appears beside the summoner: \(calls)")
        XCTAssertEqual(runner.run.creatures.filter { $0.kind == .minion && $0.alive }.count, 2)
        let last = try XCTUnwrap(calls.last)
        XCTAssertLessThanOrEqual(last.tick, scenario.durationTicks - 15, "time box shows the second minion")
        XCTAssertLessThanOrEqual(scenario.durationTicks - last.tick, 30, "no idle tail")
        XCTAssertEqual(runner.run.health, 100, "the player stays outside the fight")
        XCTAssertEqual(runner.run.outcome, .playing)
    }
}
