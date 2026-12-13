import Foundation
@testable import SandboxScenarios
import SimulationCore
import XCTest

final class SandboxRunnerTests: XCTestCase {
    private func material(_ runner: SandboxRunner, _ x: Int, _ y: Int) throws -> Material {
        try runner.run.simulation.snapshot.material(at: CellPosition(x: x, y: y))
    }

    func testInitStampsShapesInOrderInsideAWallRing() throws {
        let scenario = SandboxFixture.scenario(shapes: [
            SandboxShape(.solid, SandboxRect(x: 0, y: 0, width: 32, height: 5)),
            SandboxShape(.empty, SandboxRect(x: 10, y: 3, width: 2, height: 2)),
            SandboxShape(.solid, SandboxRect(x: 20, y: 20, width: 3, height: 1)),
            SandboxShape(.pitch, SandboxRect(x: 21, y: 20, width: 1, height: 1)),
        ])
        let runner = try SandboxRunner(scenario: scenario)
        XCTAssertEqual(runner.tick, 0)
        XCTAssertFalse(runner.isFinished)
        XCTAssertEqual(runner.run.currentTick, 1)
        XCTAssertEqual(SandboxRunner.borderMaterial, .sanctuaryWall)
        // The fixture world is 32x32, so this visits every cell of all four edges.
        for i in 0..<32 {
            XCTAssertEqual(try material(runner, i, 0), .sanctuaryWall)
            XCTAssertEqual(try material(runner, i, 31), .sanctuaryWall)
            XCTAssertEqual(try material(runner, 0, i), .sanctuaryWall)
            XCTAssertEqual(try material(runner, 31, i), .sanctuaryWall)
        }
        XCTAssertEqual(try material(runner, 5, 2), .solid)
        XCTAssertEqual(try material(runner, 10, 3), .empty)
        XCTAssertEqual(try material(runner, 11, 4), .empty)
        XCTAssertEqual(try material(runner, 20, 20), .solid)
        XCTAssertEqual(try material(runner, 21, 20), .pitch)
        XCTAssertEqual(try material(runner, 22, 20), .solid)
        XCTAssertEqual(try material(runner, 5, 10), .empty)
        XCTAssertEqual(try material(runner, 32, 5), .empty, "nothing is stamped outside the world")
    }

    func testPaintCannotOpenTheBorderRing() throws {
        var runner = try SandboxRunner(scenario: SandboxFixture.scenario(durationTicks: 1, inputs: [
            SandboxInput(tick: 0, action: .paint(.empty, SandboxRect(x: 0, y: 0, width: 32, height: 2))),
        ]))
        XCTAssertEqual(try material(runner, 5, 1), .solid)
        try runner.step()
        for x in 0..<32 {
            XCTAssertEqual(try material(runner, x, 0), .sanctuaryWall, "x \(x)")
        }
        XCTAssertEqual(try material(runner, 5, 1), .empty, "the paint did apply inside the ring")
    }

    func testInitLoadsSpellsAndCreaturesInDeclarationOrder() throws {
        let scenario = SandboxFixture.scenario(
            creatures: [SandboxCreature(kind: .crawler, position: CellPosition(x: 2, y: 6), direction: 1),
                        SandboxCreature(kind: .scuttler, position: CellPosition(x: 22, y: 6), direction: -1)],
            spells: ["firebolt", "waterjet"])
        let runner = try SandboxRunner(scenario: scenario)
        XCTAssertEqual(runner.run.wands.count, 1)
        XCTAssertEqual(runner.run.wands[0].capacity, 2)
        XCTAssertEqual(runner.run.wands[0].slots.map { $0?.blueprint.id }, ["firebolt", "waterjet"])
        XCTAssertEqual(runner.run.creatures.map(\.id), [1, 2])
        XCTAssertEqual(runner.run.creatures.map(\.kind), [.crawler, .scuttler])
        XCTAssertEqual(runner.run.creatures.map(\.position), [CellPosition(x: 2, y: 6), CellPosition(x: 22, y: 6)])
        XCTAssertEqual(runner.run.creatures.map(\.direction), [1, -1])

        let empty = try SandboxRunner(scenario: SandboxFixture.scenario())
        XCTAssertEqual(empty.run.wands[0].capacity, 1)
        XCTAssertEqual(empty.run.wands[0].slots.count, 1)
        XCTAssertNil(empty.run.wands[0].slots[0])
    }

    func testInitSelectsLayoutPerksAndGivesTheWandTheirValues() throws {
        let perks: [PerkType] = [.spellEfficiency, .quickHands]
        let runner = try SandboxRunner(scenario: SandboxFixture.scenario(perks: perks))
        XCTAssertEqual(runner.run.activePerks, Set(perks))
        XCTAssertNotEqual(runner.run.wandPerkValues, .none)
        XCTAssertEqual(runner.wandController.perkValues, runner.run.wandPerkValues)

        let plain = try SandboxRunner(scenario: SandboxFixture.scenario())
        XCTAssertTrue(plain.run.activePerks.isEmpty)
        XCTAssertEqual(plain.wandController.perkValues, .none)
    }

    func testStepRunsExactlyTheTimeBoxThenRefuses() throws {
        var runner = try SandboxRunner(scenario: SandboxFixture.scenario(durationTicks: 3))
        for expected in 1...3 {
            try runner.step()
            XCTAssertEqual(runner.tick, expected)
            XCTAssertEqual(runner.run.currentTick, UInt64(expected + 1))
        }
        XCTAssertTrue(runner.isFinished)
        XCTAssertThrowsError(try runner.step()) { error in
            XCTAssertEqual(error as? SandboxError, .alreadyFinished)
        }
        XCTAssertEqual(runner.tick, 3)
    }

    func testDurationOneRunsOneTick() throws {
        var runner = try SandboxRunner(scenario: SandboxFixture.scenario(durationTicks: 1))
        try runner.step()
        XCTAssertTrue(runner.isFinished)
    }

    func testMoveIsHeldUntilTheNextMove() throws {
        let scenario = SandboxFixture.scenario(durationTicks: 40, inputs: [
            SandboxInput(tick: 5, action: .move(1)),
            SandboxInput(tick: 25, action: .move(0)),
        ])
        var runner = try SandboxRunner(scenario: scenario)
        while runner.tick < 5 { try runner.step() }
        let start = runner.run.character.position.x
        while runner.tick < 25 { try runner.step() }
        let moved = runner.run.character.position.x
        XCTAssertGreaterThan(moved, start)
        while !runner.isFinished { try runner.step() }
        XCTAssertEqual(runner.run.character.position.x, moved, "move(0) releases the held direction")
    }

    func testPaintAppliesOnTheNextMaterialTick() throws {
        let rect = SandboxRect(x: 20, y: 6, width: 2, height: 2)
        var runner = try SandboxRunner(scenario: SandboxFixture.scenario(inputs: [SandboxInput(tick: 2, action: .paint(.solid, rect))]))
        try runner.step()
        try runner.step()
        XCTAssertEqual(try material(runner, 20, 6), .empty)
        try runner.step()
        for cell in rect.cells {
            XCTAssertEqual(try material(runner, cell.x, cell.y), .solid)
        }
    }

    func testCastSpawnsProjectileAndZeroDistanceCastFails() throws {
        let aim = CellPosition(x: 28, y: 20)
        var runner = try SandboxRunner(scenario: SandboxFixture.scenario(
            spells: ["firebolt"], inputs: [SandboxInput(tick: 1, action: .cast(spell: "firebolt", aim: aim))]))
        try runner.step()
        XCTAssertTrue(runner.run.simulation.snapshot.projectiles.isEmpty)
        try runner.step()
        XCTAssertEqual(runner.run.simulation.snapshot.projectiles.map(\.blueprintId), ["firebolt"])

        let center = CellPosition(x: 10 + FixtureCharacter.width / 2, y: 6 + FixtureCharacter.height / 2)
        var failing = try SandboxRunner(scenario: SandboxFixture.scenario(
            spells: ["firebolt"], inputs: [SandboxInput(tick: 0, action: .cast(spell: "firebolt", aim: center))]))
        XCTAssertThrowsError(try failing.step()) { error in
            XCTAssertEqual(error as? SandboxError, .castFailed(tick: 0, spell: "firebolt"))
        }
    }

    /// Ids of the projectiles in flight, by blueprint, in the order they first appeared.
    private func castOrder(_ scenario: SandboxScenario, ticks: Int) throws -> [String] {
        var runner = try SandboxRunner(scenario: scenario)
        var seen: Set<UInt64> = []
        var order: [String] = []
        for _ in 0..<ticks {
            try runner.step()
            for projectile in runner.run.simulation.snapshot.projectiles.sorted(by: { $0.id < $1.id }) where seen.insert(projectile.id).inserted {
                order.append(projectile.blueprintId)
            }
        }
        return order
    }

    func testCastWandFiresTheLoadoutInSlotOrderWithPayload() throws {
        let castWand = [SandboxInput(tick: 1, action: .castWand(aim: CellPosition(x: 28, y: 20)))]
        let slotOrder = try castOrder(SandboxFixture.scenario(durationTicks: 80, spells: ["firebolt", "bomb"], inputs: castWand),
                                      ticks: 80)
        XCTAssertEqual(slotOrder, ["firebolt", "bomb"], "each slot fires in order after the cast starts")

        // A timer makes the firebolt carry the bomb: the bomb is not cast with it.
        let wide = SandboxFixture.scenario(durationTicks: 50, worldWidth: 128,
                                           spells: ["timer", "firebolt", "bomb"], inputs: castWand)
        XCTAssertEqual(try castOrder(wide, ticks: 50), ["firebolt"], "the payload waits for the timer")
    }

    func testCastWandThatCannotStartThrows() throws {
        let aim = CellPosition(x: 28, y: 20)
        var empty = try SandboxRunner(scenario: SandboxFixture.scenario(inputs: [SandboxInput(tick: 0, action: .castWand(aim: aim))]))
        XCTAssertThrowsError(try empty.step()) { error in
            XCTAssertEqual(error as? SandboxError, .wandCastFailed(tick: 0, result: .noActiveSpell))
        }

        var busy = try SandboxRunner(scenario: SandboxFixture.scenario(
            spells: ["firebolt"], inputs: [SandboxInput(tick: 0, action: .castWand(aim: aim)),
                                           SandboxInput(tick: 1, action: .castWand(aim: aim))]))
        try busy.step()
        XCTAssertThrowsError(try busy.step()) { error in
            guard case .wandCastFailed(let tick, .onCooldown)? = error as? SandboxError else {
                return XCTFail("expected wandCastFailed(onCooldown), got \(error)")
            }
            XCTAssertEqual(tick, 1)
        }
    }

    // MARK: - Determinism

    private struct CreatureState: Equatable {
        let id: UInt64
        let kind: Creature.Kind
        let alive: Bool
        let position: CellPosition
        let health: Int
        let state: Creature.State
    }

    private struct FinalState: Equatable {
        let sessionDigest: UInt64
        let character: FixtureCharacter
        let health: Int
        let outcome: CaveRun.Outcome
        let creatures: [CreatureState]
    }

    private func finalState(_ scenario: SandboxScenario, ticks: Int? = nil) throws -> FinalState {
        var runner = try SandboxRunner(scenario: scenario)
        let limit = min(ticks ?? scenario.durationTicks, scenario.durationTicks)
        while runner.tick < limit { try runner.step() }
        let run = runner.run
        return FinalState(sessionDigest: run.sessionDigest, character: run.character, health: run.health,
                          outcome: run.outcome,
                          creatures: run.creatures.map {
                              CreatureState(id: $0.id, kind: $0.kind, alive: $0.alive, position: $0.position,
                                            health: $0.health, state: $0.state)
                          })
    }

    /// Every Cave Run catalog scenario, run twice on fresh runners for its
    /// whole time box, ends in the same world digest, player, and creature state.
    func testEveryCatalogScenarioReplaysIdentically() throws {
        for scenario in SandboxCatalog.appPlayable {
            let first = try finalState(scenario)
            let second = try finalState(scenario)
            XCTAssertEqual(first, second, scenario.id)
            XCTAssertNotEqual(first.sessionDigest, try finalState(scenario, ticks: 0).sessionDigest,
                              "\(scenario.id): the run changes the world")
        }
    }
}
