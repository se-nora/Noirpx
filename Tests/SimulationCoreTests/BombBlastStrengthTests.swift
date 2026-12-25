import XCTest
@testable import SimulationCore

/// How hard the bomb, its gunpowder twin and the suicidegrub dig. Counts are
/// totals over twenty single blasts (tick keys 1...20), each in a fresh uniform
/// block of one material.
final class BombBlastStrengthTests: XCTestCase {
    private let origin = CellPosition(x: 0, y: 0)

    private func filledSimulation(_ material: Material) -> Simulation {
        var sim = Simulation(seed: 1)
        for y in -6...6 {
            for x in -6...6 {
                sim.set(material, at: CellPosition(x: x, y: y), thermal: .zero)
            }
        }
        return sim
    }

    private func blast(_ sim: inout Simulation, radius: Int, power: Int, tick: UInt64) -> ExplosionResult {
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        return sim.applyExplosion(input: ExplosionInput(center: origin, radius: radius, power: power),
                                  tick: tick, explodedCells: &explodedCells, blastCellCount: &blastCellCount)
    }

    private func count(_ material: Material, in sim: Simulation) -> Int {
        sim.snapshot.fullChunks.reduce(0) { sum, chunk in
            sum + chunk.cells.filter { $0 == material }.count
        }
    }

    /// `debrisLost` is what was thrown less what has settled 150 ticks later
    /// (past the 120-tick lifetime). It must be 0.
    private func totals(_ material: Material, radius: Int, power: Int) throws -> BlastTotals {
        var totals = BlastTotals()
        for tick in UInt64(1)...20 {
            var sim = filledSimulation(material)
            totals.destroyed += blast(&sim, radius: radius, power: power, tick: tick).destroyed.count
            if material == .solid {
                totals.crumbled += count(.sand, in: sim)
            }
            let spawned = sim.snapshot.debris.count
            let standing = count(material, in: sim)
            for _ in 0..<150 {
                try sim.advance()
            }
            XCTAssertTrue(sim.snapshot.debris.isEmpty, "all debris has landed, tick key \(tick)")
            totals.debrisSpawned += spawned
            totals.debrisLost += spawned - (count(material, in: sim) - standing)
        }
        return totals
    }

    private func report(_ tag: String, radius: Int, power: Int, _ material: Material, _ totals: BlastTotals) {
        print("BOMB_STRENGTH \(tag) radius=\(radius) power=\(power) material=\(material) "
            + "destroyed=\(totals.destroyed) crumbled=\(totals.crumbled) "
            + "debrisSpawned=\(totals.debrisSpawned) debrisLost=\(totals.debrisLost)")
    }

    func testBombRecipeMeetsDiggingTargets() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        XCTAssertEqual(bomb.explosionRadius, 4)
        XCTAssertEqual(bomb.explosionPower, 140)

        for material in [Material.sand, .solid] {
            report("baseline", radius: 3, power: 100, material, try totals(material, radius: 3, power: 100))
        }
        let sand = try totals(.sand, radius: bomb.explosionRadius, power: bomb.explosionPower)
        let rock = try totals(.solid, radius: bomb.explosionRadius, power: bomb.explosionPower)
        report("recipe", radius: bomb.explosionRadius, power: bomb.explosionPower, .sand, sand)
        report("recipe", radius: bomb.explosionRadius, power: bomb.explosionPower, .solid, rock)

        // Within 25% of the 693 sand cells the square rule dug, and at least its
        // 88 rock cells.
        XCTAssertTrue((520...866).contains(sand.destroyed), "sand destroyed \(sand.destroyed)")
        XCTAssertGreaterThanOrEqual(rock.destroyed, 88)

        XCTAssertEqual(sand.debrisSpawned, 202, "sand debris spawned")
        XCTAssertEqual(sand.debrisLost, 0, "sand debris lost")
        XCTAssertEqual(rock.debrisSpawned, 54, "rock debris spawned")
        XCTAssertEqual(rock.debrisLost, 0, "rock debris lost")
    }

    func testCastBombDestroysSandAndRock() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        for material in [Material.sand, .solid] {
            var sim = Simulation(seed: 12345)
            for x in -8...8 {
                sim.set(.sanctuaryWall, at: CellPosition(x: x, y: -9))
                for y in -8...0 {
                    sim.set(material, at: CellPosition(x: x, y: y))
                }
            }
            // Side walls keep the sand from spilling out of the block on its own.
            for y in -9...0 {
                sim.set(.sanctuaryWall, at: CellPosition(x: -9, y: y))
                sim.set(.sanctuaryWall, at: CellPosition(x: 9, y: y))
            }
            XCTAssertNotEqual(sim.spawnProjectile(blueprint: bomb, origin: CellPosition(x: 0, y: 8),
                                                  target: origin), 0)
            var ticks = 0
            repeat {
                try sim.advance()
                ticks += 1
            } while !sim.snapshot.projectiles.isEmpty && ticks < 30
            XCTAssertTrue(sim.snapshot.projectiles.isEmpty, "the bomb lands within 30 ticks")
            XCTAssertEqual(sim.explosionDamageEvents.last?.center, origin, "the bomb blows up at the \(material) surface")

            var destroyed = 0
            for y in -8...0 {
                for x in -8...8 where sim.material(at: CellPosition(x: x, y: y)) == .empty {
                    destroyed += 1
                }
            }
            XCTAssertGreaterThan(destroyed, 0, "the cast bomb destroys some \(material)")
        }
    }

    func testGunpowderBlastSharesBombRadiusAndPower() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        let gunpowderBlast = try XCTUnwrap(RecipeRegistry.blueprintById["gunpowder_blast"])
        XCTAssertEqual(gunpowderBlast.explosionRadius, bomb.explosionRadius)
        XCTAssertEqual(gunpowderBlast.explosionPower, bomb.explosionPower)
    }

    /// Debris walled in on every side waits; none of it vanishes and none
    /// replaces the rock around it.
    func testBombDebrisWithEveryNeighbourFullWaitsInsteadOfVanishing() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        var sim = filledSimulation(.sand)
        _ = blast(&sim, radius: bomb.explosionRadius, power: bomb.explosionPower, tick: 1)
        XCTAssertGreaterThan(sim.snapshot.debris.count, 0)
        for y in -16...16 {
            for x in -16...16 where sim.material(at: CellPosition(x: x, y: y)) != .solid {
                sim.set(.solid, at: CellPosition(x: x, y: y), thermal: .zero)
            }
        }
        let solid = count(.solid, in: sim)
        let sand = count(.sand, in: sim) + sim.snapshot.debris.count

        for _ in 0..<150 {
            try sim.advance()
        }

        XCTAssertFalse(sim.snapshot.debris.isEmpty)
        XCTAssertTrue(sim.snapshot.debris.allSatisfy { $0.lifetimeTicks == 0 && $0.material == .sand })
        XCTAssertEqual(count(.solid, in: sim), solid)
        XCTAssertEqual(count(.sand, in: sim) + sim.snapshot.debris.count, sand)
    }

    /// The square rule dug the 81 cells within Chebyshev 4 with chance
    /// 80 power - 30 sand hardness = 50%: 81 * 50% * 20 = 810 sand cells over
    /// twenty blasts. 608 is 75% of that.
    func testSuicidegrubBlastDigsNearOldSquareRule() throws {
        let grub = try XCTUnwrap(speciesCatalog.first { $0.id == "suicidegrub" })
        let sand = try totals(.sand, radius: grub.explosionRadius, power: grub.explosionPower)
        let rock = try totals(.solid, radius: grub.explosionRadius, power: grub.explosionPower)
        report("suicidegrub", radius: grub.explosionRadius, power: grub.explosionPower, .sand, sand)
        report("suicidegrub", radius: grub.explosionRadius, power: grub.explosionPower, .solid, rock)

        XCTAssertGreaterThanOrEqual(sand.destroyed, 608)
    }
}
