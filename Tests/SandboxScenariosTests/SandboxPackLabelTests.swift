/// Scenario pack labels become the id of the first creature added with them.
@testable import SandboxScenarios
import SimulationCore
import XCTest

final class SandboxPackLabelTests: XCTestCase {
    func testPackLabelsMapToTheFirstCreatureWithTheLabel() throws {
        let scenario = SandboxFixture.scenario(creatures: [
            SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 6), direction: 1),
            SandboxCreature(kind: .crawler, position: CellPosition(x: 8, y: 6), direction: 1, pack: 2),
            SandboxCreature(kind: .broodmite, position: CellPosition(x: 14, y: 6), direction: 1, pack: 1),
            SandboxCreature(kind: .crawler, position: CellPosition(x: 20, y: 6), direction: -1, pack: 2),
            SandboxCreature(kind: .broodmite, position: CellPosition(x: 26, y: 6), direction: -1, pack: 1),
        ])
        let runner = try SandboxRunner(scenario: scenario)
        XCTAssertEqual(runner.run.creatures.map(\.id), [1, 2, 3, 4, 5])
        XCTAssertEqual(runner.run.creatures.map(\.packId), [nil, 2, 3, 2, 3])
    }

    func testCreaturesWithoutALabelStayOutOfEveryPack() throws {
        let scenario = SandboxFixture.scenario(creatures: [
            SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 6), direction: 1),
            SandboxCreature(kind: .crawler, position: CellPosition(x: 8, y: 6), direction: 1),
        ])
        let runner = try SandboxRunner(scenario: scenario)
        XCTAssertEqual(runner.run.creatures.map(\.packId), [nil, nil])
    }
}
