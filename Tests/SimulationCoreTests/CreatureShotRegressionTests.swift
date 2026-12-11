/// Regression tests for creature projectiles in Cave Run: a shot must damage the
/// player and must not damage the creature that fired it.
@testable import SimulationCore
import XCTest

/// A flat firing lane: a turretmoth sunk in a pit so its center is level with
/// the player's bottom row, and a wall far behind the player.
enum CreatureShotScene {
    static let player = CellPosition(x: 40, y: 11)
    static let turret = CellPosition(x: 20, y: 9)

    static func make(seed: UInt64 = 1) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0...95 {
            for y in 0...10 where !((20...23).contains(x) && (9...10).contains(y)) {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        for x in 92...95 {
            for y in 11...39 {
                cells[CellPosition(x: x, y: y)] = .solid
            }
        }
        var run = try CaveRun.authored(seed: seed, width: 96, height: 40, cells: cells, playerPosition: player)
        _ = run.addCreature(kind: .turretmoth, at: turret, direction: 1)
        return run
    }

    /// Advances with no input until the player's health changes. Returns the
    /// tick of that change, or `nil` if health is unchanged after `limit` ticks.
    static func advanceUntilHealthDrops(_ run: inout CaveRun, limit: Int) throws -> UInt64? {
        let startHealth = run.health
        for _ in 0..<limit {
            try run.advance(horizontal: 0, jump: false)
            if run.health != startHealth {
                return run.simulation.snapshot.tick
            }
        }
        return nil
    }
}

final class CreatureShotRegressionTests: XCTestCase {
    func testTurretmothShotDamagesPlayer() throws {
        var run = try CreatureShotScene.make()
        XCTAssertEqual(run.creatures.map(\.id), [1])
        let startHealth = run.health
        let bolt = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        let expectedDrop = (species(for: .turretmoth).projectileDamage + bolt.damageBonus)
            * CaveRun.playerHitPointsPerDamageUnit

        let hitTick = try CreatureShotScene.advanceUntilHealthDrops(&run, limit: 200)

        XCTAssertNotNil(hitTick, "health never dropped within 200 ticks")
        guard hitTick != nil else { return }
        XCTAssertEqual(startHealth - run.health, expectedDrop)
    }

    func testTurretmothTakesNoDamageFromItsOwnShot() throws {
        var run = try CreatureShotScene.make()
        var ticks = 0
        while run.simulation.snapshot.projectiles.isEmpty && ticks < 200 {
            try run.advance(horizontal: 0, jump: false)
            ticks += 1
        }
        XCTAssertFalse(run.simulation.snapshot.projectiles.isEmpty, "turret never fired within 200 ticks")

        for ticksSinceShot in 0...10 {
            let turret = try XCTUnwrap(run.creatures.first { $0.id == 1 })
            XCTAssertEqual(turret.health, turret.maxHealth,
                           "turret damaged \(ticksSinceShot) ticks after its shot appeared")
            guard turret.health == turret.maxHealth else { return }
            try run.advance(horizontal: 0, jump: false)
        }
    }
}
