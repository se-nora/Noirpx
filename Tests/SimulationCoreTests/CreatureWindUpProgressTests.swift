@testable import SimulationCore
import XCTest

/// `Creature.windUpProgress` through the ticks the simulation gives a wind-up.
final class CreatureWindUpProgressTests: XCTestCase {
    private static let windUpKinds = Creature.Kind.allCases.filter { species(for: $0).windUpTicks > 0 }

    private enum Failure: Error {
        case neverWindsUp(Creature.Kind)
    }

    /// A creature on a flat floor and a player to its right, near enough for its attack.
    private struct Stage {
        var creature: Creature
        let player: CellPosition
        var wallColumn: Int?

        init(_ kind: Creature.Kind) {
            creature = Creature(id: 1, kind: kind, position: CellPosition(x: 0, y: 0), direction: 1)
            player = CellPosition(x: species(for: kind).attackMode == .suicideBlast ? 3 : 10, y: 0)
        }

        @discardableResult
        mutating func tick(targetMode: CreatureTargetMode = .player) -> Creature.TickResult {
            let body = BodyShape.box(CellRect(minX: player.x, minY: player.y,
                                              maxX: player.x + 1, maxY: player.y + 1))
            return creature.advance(bounds: Simulation.coordinateBounds, materialAt: { [wallColumn] cell in
                cell.y == -1 || cell.x == wallColumn ? .solid : .empty
            }, aim: CreatureAim(characterPosition: player), characterBody: body, territory: nil, targetMode: targetMode)
        }

        /// Ticks up to and including the first one of the wind-up.
        mutating func startWindUp() throws {
            for _ in 0..<60 {
                tick()
                if creature.state == .windingUp { return }
                XCTAssertEqual(creature.windUpProgress, 0, "\(creature.kind) before its wind-up")
            }
            throw Failure.neverWindsUp(creature.kind)
        }
    }

    func testProgressBuildsOverEveryTickAndEndsWithTheStrike() throws {
        let expected = [3: [85, 170, 256], 4: [64, 128, 192, 256], 8: [32, 64, 96, 128, 160, 192, 224, 256]]
        XCTAssertFalse(Self.windUpKinds.isEmpty)
        for kind in Self.windUpKinds {
            var stage = Stage(kind)
            try stage.startWindUp()
            XCTAssertEqual(stage.creature.windUpRemaining, stage.creature.windUpLength, "\(kind)")
            var values: [Int] = []
            while stage.creature.state == .windingUp, values.count < 20 {
                values.append(stage.creature.windUpProgress)
                stage.tick()
            }
            XCTAssertEqual(values, expected[species(for: kind).windUpTicks], "\(kind)")
            XCTAssertEqual(stage.creature.windUpProgress, 0, "\(kind) on the tick it strikes")
        }
    }

    func testAnInterruptedCasterHasNoProgressOnThatTick() throws {
        var stage = Stage(.hexmage)
        try stage.startWindUp()
        stage.tick()
        XCTAssertEqual(stage.creature.windUpProgress, 64)
        stage.wallColumn = 7
        XCTAssertTrue(stage.tick().projectileSpawns.isEmpty)
        XCTAssertNotEqual(stage.creature.state, .windingUp)
        XCTAssertEqual(stage.creature.windUpProgress, 0)
    }

    func testACreatureThatDiesHasNoProgress() throws {
        var stage = Stage(.spitling)
        try stage.startWindUp()
        stage.creature.remove()
        XCTAssertGreaterThan(stage.creature.windUpRemaining, 0)
        XCTAssertEqual(stage.creature.windUpProgress, 0)
    }

    func testAFrozenCreatureHoldsItsProgressAndGoesOnAfterTheThaw() throws {
        var stage = Stage(.spitling)
        try stage.startWindUp()
        stage.tick()
        stage.creature.statuses[.frozen] = StatusEffect(status: .frozen, remainingTicks: 5, source: .materialIce,
                                                        potency: 1)
        var values: [Int] = []
        var shots: [Int] = []
        for tick in 0..<10 {
            let result = stage.tick()
            if stage.creature.statuses[.frozen] != nil {
                XCTAssertEqual(stage.creature.windUpProgress, 170, "tick \(tick)")
            }
            values.append(stage.creature.windUpProgress)
            if !result.projectileSpawns.isEmpty { shots.append(tick) }
        }
        let held = values.prefix { $0 == 170 }.count
        XCTAssertGreaterThanOrEqual(held, 4)
        XCTAssertEqual(Array(values.dropFirst(held).prefix(2)), [256, 0])
        XCTAssertEqual(shots, [held + 1], "it strikes after the thaw")
    }

    func testProgressHoldsWhileThereIsNoTarget() throws {
        var stage = Stage(.spitling)
        try stage.startWindUp()
        for _ in 0..<5 {
            stage.tick(targetMode: .none)
            XCTAssertEqual(stage.creature.windUpProgress, 85)
        }
        stage.tick()
        XCTAssertEqual(stage.creature.windUpProgress, 170)
    }
}
