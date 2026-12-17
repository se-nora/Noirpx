import XCTest
@testable import SimulationCore

/// Edges of `Simulation.applyExplosion` and of the projectile blast origin:
/// the frozen chunks outside the active region, the world edge, the destroyed
/// cell cap, impacts into destructible and indestructible walls, and the
/// diagonal staircase wall the blast line steps through.
final class ExplosionBlastEdgeTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY), thermal: .zero)
            }
        }
    }

    /// Cells with `dx*dx + dy*dy <= radius*radius` around `center`.
    private func disk(center: CellPosition = CellPosition(x: 0, y: 0), radius: Int) -> Set<CellPosition> {
        var cells: Set<CellPosition> = []
        for dy in -radius...radius {
            for dx in -radius...radius where dx * dx + dy * dy <= radius * radius {
                cells.insert(p(center.x + dx, center.y + dy))
            }
        }
        return cells
    }

    /// Materials of the cells in `x` by `y`, recorded by value (a copied
    /// `Simulation` shares its chunk storage).
    private func materials(_ sim: Simulation, x: ClosedRange<Int>, y: ClosedRange<Int>) -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for cellY in y {
            for cellX in x {
                cells[p(cellX, cellY)] = sim.material(at: p(cellX, cellY))
            }
        }
        return cells
    }

    /// Cells of `before` whose material in `sim` differs.
    private func changedCells(_ before: [CellPosition: Material], _ sim: Simulation) -> Set<CellPosition> {
        Set(before.filter { sim.material(at: $0.key) != $0.value }.keys)
    }

    /// One explosion at `origin` on tick 1 with the default cell budget, its
    /// own cell count and the cells `claimed` earlier in the pass.
    private func blast(_ sim: inout Simulation, origin: CellPosition, radius: Int, power: Int,
                       activeChunks: ChunkRegion? = nil, claimed: Set<CellPosition> = [])
        -> (result: ExplosionResult, exploded: Set<CellPosition>, count: Int) {
        var exploded = claimed
        var count = 0
        let result = sim.applyExplosion(input: ExplosionInput(center: origin, radius: radius, power: power),
                                        tick: 1, explodedCells: &exploded, blastCellCount: &count,
                                        activeChunks: activeChunks)
        return (result, exploded, count)
    }

    /// Advances until no projectile is left. Returns the ticks taken and the
    /// path of the last tick the projectile moved on.
    private func flyUntilGone(_ sim: inout Simulation) throws -> (ticks: Int, impactPath: [CellPosition]) {
        var ticks = 0
        var impactPath: [CellPosition] = []
        repeat {
            try sim.advance()
            ticks += 1
            if let cells = sim.lastProjectilePaths.first?.cells {
                impactPath = cells
            }
        } while !sim.snapshot.projectiles.isEmpty && ticks < 60
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty, "the projectile lands within 60 ticks")
        return (ticks, impactPath)
    }

    private func isDestroyed(_ material: Material) -> Bool { material == .empty || material == .fire }

    // MARK: - Frozen chunks

    /// Rock in a frozen chunk is spared and so absorbs 45 per cell: the sand
    /// behind it inside the active region receives 164 - 135 = 29, below its
    /// hardness 30. Without a region the same rock is destroyed and the sand
    /// receives the full 164.
    func testFrozenCellsShadowTargetInsideActiveRegion() {
        func build() -> Simulation {
            var sim = Simulation(seed: 1)
            fill(&sim, .solid, x: -3...(-1), y: 10...10)
            sim.set(.sand, at: p(1, 10), thermal: .zero)
            return sim
        }
        let origin = p(-4, 10)
        let target = p(1, 10)
        let falloff = [1, 4, 9, 16, 25].map { blastFalloffPower(power: 250, radiusSquared: 36, distanceSquared: $0) }
        XCTAssertEqual(falloff, [247, 237, 219, 195, 164])

        var frozen = build()
        let spared = blast(&frozen, origin: origin, radius: 6, power: 250,
                           activeChunks: ChunkRegion(x: 0...0, y: 0...0))
        for x in -3...(-1) {
            XCTAssertEqual(frozen.material(at: p(x, 10)), .solid, "frozen cell (\(x), 10) is unchanged")
        }
        XCTAssertEqual(frozen.material(at: target), .sand, "the shadowed target survives")
        XCTAssertEqual(spared.exploded, [], "neither frozen nor shadowed cells are claimed")
        XCTAssertEqual(spared.result.destroyed, [])
        XCTAssertEqual(spared.count, 0)

        var open = build()
        let destroying = blast(&open, origin: origin, radius: 6, power: 250)
        XCTAssertTrue(isDestroyed(open.material(at: target)),
                      "without a region the target is destroyed, found \(open.material(at: target))")
        XCTAssertTrue(destroying.result.destroyed.contains(target))
    }

    // MARK: - World edge

    /// A blast centered on the world edge or corner destroys exactly the part
    /// of its disk inside `coordinateBounds`, though cells beyond hold rock.
    func testBlastAtWorldEdgeDestroysOnlyInBoundsDisk() {
        let upper = Simulation.coordinateBounds.upperBound
        let lower = Simulation.coordinateBounds.lowerBound
        let cases: [(name: String, origin: CellPosition, expectedCount: Int)] = [
            ("edge", p(upper, 0), 29),
            ("corner", p(lower, lower), 17),
        ]
        XCTAssertEqual(blastFalloffPower(power: 400, radiusSquared: 16, distanceSquared: 16), 200)

        for (name, origin, expectedCount) in cases {
            let filledX = (origin.x - 6)...(origin.x + 6)
            let filledY = (origin.y - 6)...(origin.y + 6)
            var sim = Simulation(seed: 1)
            fill(&sim, .solid, x: filledX, y: filledY)
            let outcome = blast(&sim, origin: origin, radius: 4, power: 400)

            let expected = disk(center: origin, radius: 4).filter {
                Simulation.coordinateBounds.contains($0.x) && Simulation.coordinateBounds.contains($0.y)
            }
            XCTAssertEqual(expected.count, expectedCount, name)
            XCTAssertEqual(Set(outcome.result.destroyed), expected, name)
            XCTAssertEqual(outcome.result.destroyed.count, expected.count, name)
            XCTAssertEqual(outcome.exploded, expected, name)
            XCTAssertEqual(outcome.count, expected.count, name)
            for cell in outcome.result.blastFlash {
                XCTAssertTrue(Simulation.coordinateBounds.contains(cell.x)
                                && Simulation.coordinateBounds.contains(cell.y),
                              "\(name): flash outside the world at \(cell)")
            }
            for y in filledY {
                for x in filledX where !expected.contains(p(x, y)) {
                    XCTAssertEqual(sim.material(at: p(x, y)), .solid, "\(name): (\(x), \(y)) is untouched")
                }
            }
            for cell in expected {
                XCTAssertTrue(isDestroyed(sim.material(at: cell)), "\(name): \(cell) is destroyed")
            }
        }
    }

    // MARK: - Cell cap

    /// A radius-13 blast at power 400 in rock plans all 529 disk cells for
    /// certain destruction. `ordered` lists them in global y-then-x order.
    private func capBlast() -> (sim: Simulation, result: ExplosionResult, exploded: Set<CellPosition>,
                                count: Int, ordered: [CellPosition], kept: Set<CellPosition>) {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: -15...15, y: -15...15)
        let outcome = blast(&sim, origin: p(0, 0), radius: 13, power: 400)
        var ordered: [CellPosition] = []
        for dy in -13...13 {
            for dx in -13...13 where dx * dx + dy * dy <= 169 {
                ordered.append(p(dx, dy))
            }
        }
        var kept: Set<CellPosition> = [p(0, 13)]
        for x in -5...5 { kept.insert(p(x, 12)) }
        for x in 2...6 { kept.insert(p(x, 11)) }
        return (sim, outcome.result, outcome.exploded, outcome.count, ordered, kept)
    }

    /// The cap destroys the first `maxBlastCellsPerTick` disk cells in y-then-x
    /// order and leaves the last 17 as they were.
    func testCapTruncatesDiskInYThenXOrder() {
        XCTAssertEqual(blastFalloffPower(power: 400, radiusSquared: 169, distanceSquared: 169), 200)
        let (sim, result, _, count, ordered, kept) = capBlast()

        XCTAssertEqual(ordered.count, 529)
        XCTAssertEqual(Set(ordered.suffix(17)), kept)
        XCTAssertEqual(result.destroyed, Array(ordered.prefix(maxBlastCellsPerTick)))
        XCTAssertEqual(count, maxBlastCellsPerTick)
        for cell in kept {
            XCTAssertEqual(sim.material(at: cell), .solid, "\(cell) is past the cap")
        }
        let planned = Set(ordered)
        for y in -15...15 {
            for x in -15...15 where !planned.contains(p(x, y)) {
                XCTAssertEqual(sim.material(at: p(x, y)), .solid, "(\(x), \(y)) is outside the disk")
            }
        }
    }

    /// The cap claims only the cells it changes: the 17 cells past it stay
    /// unclaimed, so a later blast in the same pass with budget left (its own
    /// cell count, as the painted blast has) destroys them and changes no
    /// claimed cell again.
    func testCapLeavesTruncatedCellsUnclaimed() {
        let first = capBlast()
        XCTAssertEqual(first.exploded, Set(first.ordered.prefix(maxBlastCellsPerTick)))
        XCTAssertEqual(first.exploded.count, maxBlastCellsPerTick)
        XCTAssertEqual(first.kept.count, 17)
        XCTAssertTrue(first.exploded.isDisjoint(with: first.kept), "cells past the cap are not claimed")
        for cell in first.kept {
            XCTAssertEqual(first.sim.material(at: cell), .solid, "\(cell) is past the cap")
        }

        var sim = first.sim
        let before = materials(sim, x: -15...15, y: -15...15)
        let second = blast(&sim, origin: p(0, 0), radius: 13, power: 400, claimed: first.exploded)
        XCTAssertEqual(second.result.destroyed, Array(first.ordered.suffix(17)))
        XCTAssertEqual(second.count, 17)
        XCTAssertEqual(second.exploded, Set(first.ordered))
        for cell in first.kept {
            XCTAssertTrue(isDestroyed(sim.material(at: cell)), "\(cell) is destroyed, found \(sim.material(at: cell))")
        }
        XCTAssertEqual(changedCells(before, sim), first.kept, "no claimed or outside cell changes again")
    }

    // MARK: - Projectile blast origin

    /// A bomb falling onto a rock slab blasts from the slab cell it hit: the
    /// floor four cells below receives 70 and crumbles, which it could not
    /// from the cell above the slab (out of the disk).
    func testBombIntoDestructibleWallBlastsFromImpactCell() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...31, y: 0...6)
        fill(&sim, .solid, x: 0...31, y: 10...10)
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        XCTAssertEqual(bomb.explosionRadius, 4)
        XCTAssertEqual(bomb.explosionPower, 140)
        XCTAssertEqual(blastFalloffPower(power: 140, radiusSquared: 16, distanceSquared: 16), 70)

        XCTAssertNotEqual(sim.spawnProjectile(blueprint: bomb, origin: p(16, 14), target: p(16, 10)), 0)
        let flight = try flyUntilGone(&sim)

        XCTAssertEqual(flight.ticks, 3)
        XCTAssertEqual(flight.impactPath.last, p(16, 10))
        XCTAssertEqual(flight.impactPath.last(where: { $0 != p(16, 10) }), p(16, 11))
        XCTAssertEqual(sim.explosionDamageEvents.last?.center, p(16, 10))
        XCTAssertEqual(sim.material(at: p(16, 6)), .sand)
        for y in 0...6 {
            for x in 0...31 where p(x, y) != p(16, 6) {
                XCTAssertEqual(sim.material(at: p(x, y)), .solid, "floor cell (\(x), \(y))")
            }
        }
    }

    /// A bomb entering a sanctuary wall on a diagonal step blasts from the last
    /// free cell: the two targets at distance 4 from it crumble and nothing
    /// beyond the wall changes.
    func testDiagonalShotIntoIndestructibleWallBlastsFromLastFreeCell() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .sanctuaryWall, x: 15...15, y: 0...24)
        fill(&sim, .solid, x: 16...20, y: 4...14)
        sim.set(.solid, at: p(10, 9), thermal: .zero)
        sim.set(.solid, at: p(14, 5), thermal: .zero)
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        XCTAssertEqual(blastFalloffPower(power: 140, radiusSquared: 16, distanceSquared: 16), 70)
        let before = materials(sim, x: 8...20, y: 3...16)

        XCTAssertNotEqual(sim.spawnProjectile(blueprint: bomb, origin: p(10, 20), target: p(14, 16)), 0)
        let flight = try flyUntilGone(&sim)

        XCTAssertEqual(flight.ticks, 5)
        let impact = try XCTUnwrap(flight.impactPath.last)
        let approach = try XCTUnwrap(flight.impactPath.last(where: { $0 != impact }))
        XCTAssertEqual(impact, p(15, 8))
        XCTAssertEqual(approach, p(14, 9))
        XCTAssertNotEqual(approach.x, impact.x, "the impact step is diagonal")
        XCTAssertNotEqual(approach.y, impact.y, "the impact step is diagonal")
        XCTAssertEqual(sim.explosionDamageEvents.last?.center, impact)
        XCTAssertEqual(changedCells(before, sim), [p(10, 9), p(14, 5)])
        XCTAssertEqual(sim.material(at: p(10, 9)), .sand)
        XCTAssertEqual(sim.material(at: p(14, 5)), .sand)
    }

    // MARK: - Diagonal staircase walls

    /// A box `-8...8` of rock where `x + y >= 4`, behind a sanctuary-wall
    /// staircase on `x + y == 3`; `innerLayer` fills `x + y == 2`.
    private func staircase(innerLayer: Material) -> Simulation {
        var sim = Simulation(seed: 1)
        for y in -8...8 {
            for x in -8...8 {
                let sum = x + y
                if sum == 3 {
                    sim.set(.sanctuaryWall, at: p(x, y), thermal: .zero)
                } else if sum == 2 {
                    sim.set(innerLayer, at: p(x, y), thermal: .zero)
                } else if sum >= 4 {
                    sim.set(.solid, at: p(x, y), thermal: .zero)
                }
            }
        }
        return sim
    }

    /// Accepted limit: a one-cell diagonal wall touches only at corners, so the
    /// blast line steps through it and destroys rock behind it.
    func testDiagonalStaircaseWallLeaksAsAcceptedLimit() {
        var sim = staircase(innerLayer: .empty)
        let before = materials(sim, x: -8...8, y: -8...8)
        XCTAssertEqual(blastFalloffPower(power: 400, radiusSquared: 36, distanceSquared: 8), 356)
        XCTAssertEqual(blastFalloffPower(power: 400, radiusSquared: 36, distanceSquared: 18), 300)

        let outcome = blast(&sim, origin: p(0, 0), radius: 6, power: 400)

        for cell in [p(2, 2), p(3, 3)] {
            XCTAssertTrue(isDestroyed(sim.material(at: cell)), "\(cell) behind the wall is destroyed")
            XCTAssertTrue(outcome.result.destroyed.contains(cell))
        }
        XCTAssertEqual(sim.material(at: p(4, 0)), .solid, "the line to (4, 0) crosses a wall cell")
        XCTAssertFalse(outcome.exploded.contains(p(4, 0)))
        for cell in changedCells(before, sim) {
            XCTAssertGreaterThanOrEqual(cell.x + cell.y, 4, "\(cell) changed")
        }
        for (cell, material) in before where material == .sanctuaryWall {
            XCTAssertEqual(sim.material(at: cell), .sanctuaryWall, "wall cell \(cell)")
        }
    }

    /// Control for the leak: a staircase two layers thick is 4-connected, and
    /// everything behind it is untouched.
    func testFourConnectedStaircaseShadowsEverythingBehind() {
        var sim = staircase(innerLayer: .sanctuaryWall)
        let before = materials(sim, x: -8...8, y: -8...8)

        let outcome = blast(&sim, origin: p(0, 0), radius: 6, power: 400)

        XCTAssertEqual(changedCells(before, sim), [])
        XCTAssertEqual(outcome.exploded, [])
        XCTAssertEqual(outcome.result.destroyed, [])
    }
}
