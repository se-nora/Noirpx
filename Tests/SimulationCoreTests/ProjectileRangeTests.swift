import XCTest
@testable import SimulationCore

/// Projectiles have no range unless their blueprint sets one: they fly until
/// they impact. A range is opt-in for spells designed around it.
final class ProjectileRangeTests: XCTestCase {

    /// The farthest a spell flew under the former range clamp (18 cells),
    /// which left casts expiring beside the 5×9 character in a 509-cell view.
    private let formerRangeCap = 18

    private func chebyshev(_ a: CellPosition, _ b: CellPosition) -> Int {
        max(abs(a.x - b.x), abs(a.y - b.y))
    }

    func testRegistrySpellsHaveNoRangeByDefault() {
        for blueprint in RecipeRegistry.standard.recipes.map(\.output) {
            XCTAssertNil(blueprint.maxRange, "\(blueprint.id) must not have a range by default")
        }
        let defaulted = ProjectileBlueprint(id: "plain", name: "Plain", primaryMaterial: .fire,
                                            footprint: SpellFootprint(id: "plain", cells: []), speed: 256)
        XCTAssertNil(defaulted.maxRange)
        XCTAssertEqual(defaulted.lifetimeTicks, ProjectileBlueprint.unrangedLifetimeTicks)
    }

    /// Every castable straight-flying spell crosses open air far past the
    /// former cap and is still in flight.
    func testUnrangedProjectileFliesUntilImpact() throws {
        let castable = RecipeRegistry.standard.recipes.map(\.output)
            .filter { $0.speed > 0 && $0.gravityFactor == 0 && !$0.flags.contains(.isModifier) }
        XCTAssertFalse(castable.isEmpty)
        for blueprint in castable {
            var sim = Simulation(seed: 7)
            let origin = CellPosition(x: -300, y: 0)
            XCTAssertNotEqual(sim.spawnProjectile(blueprint: blueprint, origin: origin,
                                                  target: CellPosition(x: 300, y: 0), owner: .player), 0)
            let ticksFor200Cells = (200 * 256 + Int(blueprint.speed) - 1) / Int(blueprint.speed)
            for _ in 0..<ticksFor200Cells { try sim.advance() }
            let projectile = try XCTUnwrap(sim.snapshot.projectiles.first, "\(blueprint.id) expired in open air")
            XCTAssertGreaterThanOrEqual(chebyshev(projectile.cell, origin), 200, blueprint.id)
        }
    }

    func testRangedProjectileExpiresAtItsRange() throws {
        var blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        blueprint.maxRange = 30
        XCTAssertEqual(blueprint.lifetimeTicks, 31) // 30 cells at 1 cell per tick, plus the clamp tick
        var sim = Simulation(seed: 7)
        let origin = CellPosition(x: 0, y: 0)
        _ = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: CellPosition(x: 100, y: 0))
        var farthest = 0
        for _ in 0..<60 {
            try sim.advance()
            guard let projectile = sim.snapshot.projectiles.first else { break }
            farthest = max(farthest, chebyshev(projectile.cell, origin))
        }
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty, "a ranged projectile expires")
        XCTAssertGreaterThan(farthest, formerRangeCap)
        XCTAssertLessThanOrEqual(farthest, 30)
    }

    func testDoesNotSpawnProjectileFromSpeedlessBlueprint() throws {
        let modifier = try XCTUnwrap(RecipeRegistry.blueprintById["speed_up"])
        XCTAssertEqual(modifier.speed, 0)
        var sim = Simulation(seed: 7)
        XCTAssertEqual(sim.spawnProjectile(blueprint: modifier, origin: CellPosition(x: 0, y: 0),
                                           target: CellPosition(x: 10, y: 0)), 0)
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty)
    }
}
