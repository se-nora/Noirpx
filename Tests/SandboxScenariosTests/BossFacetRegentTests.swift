@testable import SandboxScenarios
import SimulationCore
import XCTest

final class BossFacetRegentTests: XCTestCase {
    func testShowsEveryPhaseAnAddAndTheRewardedDefeatWithinTheTimeBox() throws {
        var runner = try SandboxRunner(scenario: .bossFacetRegent)
        var windups: [Int: Set<BossEncounter.AttackKind>] = [:]
        var strikes: [Int: Set<BossEncounter.AttackKind>] = [:]
        var showedAdd = false
        while !runner.isFinished {
            try runner.step()
            let boss = try XCTUnwrap(runner.run.boss)
            switch boss.stage {
            case .windup(let kind): windups[boss.phase, default: []].insert(kind)
            case .strike(let kind): strikes[boss.phase, default: []].insert(kind)
            case .recover: break
            }
            showedAdd = showedAdd || !boss.addIds.isEmpty
        }

        for (phase, kind) in [(1, BossEncounter.AttackKind.shardBurst), (2, .prismBeam), (3, .floorEruption)] {
            XCTAssertEqual(windups[phase]?.contains(kind), true, "phase \(phase) windup")
            XCTAssertEqual(strikes[phase]?.contains(kind), true, "phase \(phase) strike")
        }
        XCTAssertTrue(showedAdd)
        let boss = try XCTUnwrap(runner.run.boss)
        XCTAssertEqual(boss.status, .defeated)
        XCTAssertEqual(runner.run.pickups.filter { boss.rewardPickupIds.contains($0.id) }.count, 2)
        XCTAssertNotNil(runner.run.exitBoundaryRow)
        XCTAssertGreaterThan(runner.run.health, 0)
    }
}
