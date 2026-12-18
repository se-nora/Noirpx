import Foundation
@testable import SandboxScenarios
import SimulationCore
import XCTest

/// A frozen player's scripted casts are skipped; a stunned player still casts.
final class SandboxRunnerStatusGateTests: XCTestCase {
    private let aim = CellPosition(x: 28, y: 20)
    private let ticks = 8

    private func runner(inputs: [SandboxInput], status: CreatureStatus) throws -> SandboxRunner {
        var runner = try SandboxRunner(scenario: SandboxFixture.scenario(durationTicks: ticks, spells: ["firebolt"],
                                                                         inputs: inputs))
        XCTAssertTrue(runner.run.applyPlayerStatus(
            StatusEffect(status: status, remainingTicks: 600, source: .spell, potency: 0)))
        return runner
    }

    /// Steps to the end, returning every projectile id seen.
    private func play(_ runner: inout SandboxRunner) throws -> Set<UInt64> {
        var seen: Set<UInt64> = []
        for _ in 0..<ticks {
            try runner.step()
            seen.formUnion(runner.run.simulation.snapshot.projectiles.map(\.id))
        }
        return seen
    }

    func testFrozenPlayerCastWandSkipsWithoutSpendingManaOrCooldown() throws {
        var blocked = try runner(inputs: [SandboxInput(tick: 2, action: .castWand(aim: aim))], status: .frozen)
        var control = try runner(inputs: [], status: .frozen)
        XCTAssertTrue(blocked.run.playerAttackBlocked)
        XCTAssertTrue(try play(&blocked).isEmpty, "no projectile")
        XCTAssertTrue(try play(&control).isEmpty)
        XCTAssertTrue(blocked.wandController.isIdle)
        XCTAssertEqual(blocked.wandController, control.wandController,
                       "mana, cooldown, cast state and rng match a run that never cast")
        XCTAssertEqual(blocked.tick, ticks)
    }

    func testFrozenPlayerDirectCastSkips() throws {
        var blocked = try runner(inputs: [SandboxInput(tick: 2, action: .cast(spell: "firebolt", aim: aim))],
                                 status: .frozen)
        var control = try runner(inputs: [], status: .frozen)
        XCTAssertTrue(try play(&blocked).isEmpty, "no projectile")
        XCTAssertTrue(try play(&control).isEmpty)
        XCTAssertEqual(blocked.wandController, control.wandController)
        XCTAssertEqual(blocked.run.character, control.run.character)
        XCTAssertEqual(blocked.tick, ticks)
    }

    func testStunnedPlayerCanCastWand() throws {
        var stunned = try runner(inputs: [SandboxInput(tick: 2, action: .castWand(aim: aim))], status: .stunned)
        var control = try runner(inputs: [], status: .stunned)
        XCTAssertFalse(stunned.run.playerAttackBlocked)
        XCTAssertTrue(stunned.run.playerMovementBlocked)
        XCTAssertFalse(try play(&stunned).isEmpty, "the projectile is cast")
        _ = try play(&control)
        XCTAssertLessThan(stunned.wandController.manaPool.current, control.wandController.manaPool.current,
                          "the cast spent mana")
    }
}
