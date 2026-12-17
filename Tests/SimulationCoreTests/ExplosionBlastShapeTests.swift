import XCTest
@testable import SimulationCore

/// The blast shape of `Simulation.applyExplosion`: a round disk around the
/// blast origin, power falling off toward the rim, shadowing by terrain on the
/// line from the origin, and rock that crumbles to sand at the rim.
final class ExplosionBlastShapeTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    /// A simulation with `material` in the square `-extent...extent`.
    private func filledSimulation(_ material: Material, extent: Int) -> Simulation {
        var sim = Simulation(seed: 1)
        fill(&sim, material, x: -extent...extent, y: -extent...extent)
        return sim
    }

    private func fill(_ sim: inout Simulation, _ material: Material, x: ClosedRange<Int>, y: ClosedRange<Int>) {
        for cellY in y {
            for cellX in x {
                sim.set(material, at: p(cellX, cellY), thermal: .zero)
            }
        }
    }

    /// Applies one explosion with the given per-tick bookkeeping.
    private func explode(_ sim: inout Simulation, center: CellPosition = CellPosition(x: 0, y: 0),
                         radius: Int, power: Int, tick: UInt64 = 1,
                         explodedCells: inout Set<CellPosition>,
                         blastCellCount: inout Int) -> ExplosionResult {
        sim.applyExplosion(input: ExplosionInput(center: center, radius: radius, power: power),
                           tick: tick, explodedCells: &explodedCells, blastCellCount: &blastCellCount)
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

    /// Integer square root.
    private func isqrt(_ value: Int) -> Int {
        var root = 0
        while (root + 1) * (root + 1) <= value { root += 1 }
        return root
    }

    // MARK: - Shape

    /// Power 400 reaches every disk cell of radius 6 with at least 200, so
    /// rock (hardness 90) is destroyed with certainty inside the disk and the
    /// destroyed set is the disk itself, symmetric under every mirror.
    func testBlastIsAMirrorSymmetricDiskInOpenRock() {
        var sim = filledSimulation(.solid, extent: 8)
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = explode(&sim, radius: 6, power: 400, explodedCells: &explodedCells, blastCellCount: &blastCellCount)

        let expected = disk(radius: 6)
        XCTAssertEqual(expected.count, 113)
        XCTAssertEqual(Set(result.destroyed), expected)
        XCTAssertEqual(result.destroyed.count, 113, "each cell destroyed once")
        XCTAssertEqual(explodedCells, expected)
        for y in -8...8 {
            for x in -8...8 where x * x + y * y > 36 {
                XCTAssertEqual(sim.material(at: p(x, y)), .solid, "(\(x), \(y)) is outside the disk")
            }
        }
        XCTAssertEqual(sim.material(at: p(6, 1)), .solid)
        XCTAssertEqual(sim.material(at: p(5, 5)), .solid)

        let transforms: [(String, (CellPosition) -> CellPosition)] = [
            ("x mirror", { CellPosition(x: -$0.x, y: $0.y) }),
            ("y mirror", { CellPosition(x: $0.x, y: -$0.y) }),
            ("point mirror", { CellPosition(x: -$0.x, y: -$0.y) }),
            ("transpose", { CellPosition(x: $0.y, y: $0.x) }),
        ]
        let destroyed = Set(result.destroyed)
        for (name, transform) in transforms {
            XCTAssertEqual(Set(destroyed.map(transform)), destroyed, "destroyed set under \(name)")
            XCTAssertEqual(Set(explodedCells.map(transform)), explodedCells, "exploded cells under \(name)")
        }
    }

    /// Radius 6, power 190 in rock over forty ticks: the center is always
    /// destroyed and the destroyed fraction per distance ring never rises
    /// toward the rim, where fewer than half the cells are destroyed.
    func testDestroyedFractionDoesNotRiseWithDistance() {
        var destroyedPerRing = [Int](repeating: 0, count: 7)
        var cellsPerRing = [Int](repeating: 0, count: 7)
        for tick in UInt64(1)...40 {
            var sim = filledSimulation(.solid, extent: 8)
            var explodedCells: Set<CellPosition> = []
            var blastCellCount = 0
            let destroyed = Set(explode(&sim, radius: 6, power: 190, tick: tick,
                                        explodedCells: &explodedCells, blastCellCount: &blastCellCount).destroyed)
            for cell in disk(radius: 6) {
                let ring = isqrt(cell.x * cell.x + cell.y * cell.y)
                cellsPerRing[ring] += 1
                if destroyed.contains(cell) { destroyedPerRing[ring] += 1 }
            }
        }
        let fractions = (0...6).map { Double(destroyedPerRing[$0]) / Double(cellsPerRing[$0]) }
        XCTAssertEqual(fractions[0], 1, "the center is always destroyed")
        for ring in 1...6 {
            XCTAssertLessThanOrEqual(fractions[ring], fractions[ring - 1], "ring \(ring) of \(fractions)")
        }
        XCTAssertLessThan(fractions[6], 0.5, "rim of \(fractions)")
    }

    // MARK: - Shadowing

    /// A sanctuary-wall column at x = 2 between the origin and sand at x >= 3
    /// stops the blast: that sand is neither changed nor claimed, while the
    /// sand on the open side at the same distance is destroyed.
    func testSanctuaryColumnShadowsTheFarSide() {
        var sim = Simulation(seed: 1)
        fill(&sim, .sand, x: -8...(-3), y: -8...8)
        fill(&sim, .sand, x: 3...8, y: -8...8)
        fill(&sim, .sanctuaryWall, x: 2...2, y: -8...8)
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = explode(&sim, radius: 6, power: 200, explodedCells: &explodedCells, blastCellCount: &blastCellCount)

        for y in -8...8 {
            for x in 3...8 {
                XCTAssertEqual(sim.material(at: p(x, y)), .sand, "(\(x), \(y)) is behind the wall")
                XCTAssertFalse(explodedCells.contains(p(x, y)), "(\(x), \(y)) is behind the wall")
            }
        }
        let destroyed = Set(result.destroyed)
        XCTAssertTrue(destroyed.contains(p(-3, 0)), "(-3, 0) receives 175")
        XCTAssertTrue(destroyed.contains { $0.x <= -3 && $0 != p(-3, 0) }, "the open side is cratered")
    }

    /// A crystal slab (hardness 255) receives 189, survives and absorbs 127:
    /// sand behind it receives 156 - 127 = 29, below its hardness 30, and
    /// survives unclaimed, while the mirrored sand in the open is destroyed.
    func testSurvivingSlabAbsorbsAndShadowsTarget() {
        var sim = Simulation(seed: 1)
        fill(&sim, .crystal, x: 2...2, y: -1...1)
        sim.set(.sand, at: p(4, 0), thermal: .zero)
        sim.set(.sand, at: p(-4, 0), thermal: .zero)
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = explode(&sim, radius: 6, power: 200, explodedCells: &explodedCells, blastCellCount: &blastCellCount)

        XCTAssertEqual(blastFalloffPower(power: 200, radiusSquared: 36, distanceSquared: 4), 189)
        XCTAssertEqual(blastFalloffPower(power: 200, radiusSquared: 36, distanceSquared: 16), 156)
        for y in -1...1 {
            XCTAssertEqual(sim.material(at: p(2, y)), .crystal, "slab cell (2, \(y)) survives")
        }
        XCTAssertEqual(sim.material(at: p(4, 0)), .sand, "shadowed target survives")
        XCTAssertFalse(explodedCells.contains(p(4, 0)), "the spared shadowed target is not claimed")
        XCTAssertTrue(result.destroyed.contains(p(-4, 0)), "open target is destroyed")
    }

    /// An indestructible cell shadows only within the blast it stands in front
    /// of: a later blast in the same tick from another side reaches the cell
    /// the first one could not.
    func testLaterBlastHitsCellShadowedFromEarlierBlast() {
        func build() -> Simulation {
            var sim = Simulation(seed: 1)
            fill(&sim, .sanctuaryWall, x: 2...2, y: -3...3)
            sim.set(.sand, at: p(4, 0), thermal: .zero)
            return sim
        }
        let target = p(4, 0)
        let first = ExplosionInput(center: p(0, 0), radius: 6, power: 200)

        var control = build()
        var controlExploded: Set<CellPosition> = []
        var controlCount = 0
        _ = control.applyExplosion(input: first, tick: 1, explodedCells: &controlExploded, blastCellCount: &controlCount)
        XCTAssertEqual(control.material(at: target), .sand)
        XCTAssertFalse(controlExploded.contains(target))

        var chain = build()
        chain.pendingExplosions = [first, ExplosionInput(center: p(4, 4), radius: 6, power: 200)]
        var chainExploded: Set<CellPosition> = []
        var chainCount = 0
        _ = chain.processPendingExplosions(tick: 1, explodedCells: &chainExploded, blastCellCount: &chainCount)
        XCTAssertTrue([Material.empty, .fire].contains(chain.material(at: target)),
                      "second blast destroys the target, found \(chain.material(at: target))")
    }

    /// A blast that reaches a cell but spares it does not claim it: a later,
    /// stronger blast in the same pass still destroys it, and the cell ends the
    /// same whichever blast is queued first. The weak blast (power 60, radius 6)
    /// gives the rock at distance 5 a received power of 40: no destroy chance
    /// against hardness 90 and below the crumble threshold of 45. The strong
    /// blast (power 400) gives it 350, a certain destroy.
    func testSparedCellStaysOpenToLaterStrongerBlast() {
        let target = p(5, 0)
        let weak = ExplosionInput(center: p(0, 0), radius: 6, power: 60)
        let strong = ExplosionInput(center: p(5, 3), radius: 6, power: 400)
        func run(_ queue: [ExplosionInput]) -> (Material, Set<CellPosition>) {
            var sim = Simulation(seed: 1)
            sim.set(.solid, at: target, thermal: .zero)
            sim.pendingExplosions = queue
            var exploded: Set<CellPosition> = []
            var count = 0
            _ = sim.processPendingExplosions(tick: 1, explodedCells: &exploded, blastCellCount: &count)
            return (sim.material(at: target), exploded)
        }

        var weakOnly = Simulation(seed: 1)
        weakOnly.set(.solid, at: target, thermal: .zero)
        var weakExploded: Set<CellPosition> = []
        var weakCount = 0
        let weakResult = weakOnly.applyExplosion(input: weak, tick: 1, explodedCells: &weakExploded, blastCellCount: &weakCount)
        XCTAssertEqual(weakOnly.material(at: target), .solid, "the weak blast alone spares the rock")
        XCTAssertFalse(weakResult.destroyed.contains(target))
        XCTAssertFalse(weakExploded.contains(target), "a spared cell is not claimed")

        let (weakFirst, weakFirstExploded) = run([weak, strong])
        let (strongFirst, _) = run([strong, weak])
        XCTAssertTrue([Material.empty, .fire].contains(weakFirst),
                      "the stronger later blast destroys the spared rock, found \(weakFirst)")
        XCTAssertTrue(weakFirstExploded.contains(target), "the destroyed cell is claimed")
        XCTAssertEqual(weakFirst, strongFirst, "the outcome does not depend on queue order")
    }

    /// A blast whose origin is an indestructible cell reaches only that cell.
    func testIndestructibleOriginReachesOnlyItself() {
        var sim = filledSimulation(.solid, extent: 6)
        sim.set(.sanctuaryWall, at: p(0, 0), thermal: .zero)
        let before = materials(sim, x: -6...6, y: -6...6)
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = explode(&sim, radius: 3, power: 200, explodedCells: &explodedCells, blastCellCount: &blastCellCount)

        XCTAssertEqual(changedCells(before, sim), [])
        XCTAssertEqual(explodedCells, [], "the spared origin is not claimed")
        XCTAssertEqual(result.destroyed, [])
        XCTAssertEqual(blastCellCount, 0)
    }

    /// Rock segments at the same distance on both sides of the origin crumble
    /// alike and shadow the rock behind them alike (50 - 45 = 5 reaches it).
    func testMirroredWallSegmentsShadowSymmetrically() {
        var sim = Simulation(seed: 1)
        let center = p(16, 16)
        fill(&sim, .solid, x: 14...14, y: 15...17)
        fill(&sim, .solid, x: 18...18, y: 15...17)
        sim.set(.solid, at: p(13, 16), thermal: .zero)
        sim.set(.solid, at: p(19, 16), thermal: .zero)
        let before = materials(sim, x: 10...22, y: 10...22)
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        _ = explode(&sim, center: center, radius: 3, power: 100,
                    explodedCells: &explodedCells, blastCellCount: &blastCellCount)

        for x in [14, 18] {
            for y in 15...17 {
                XCTAssertEqual(sim.material(at: p(x, y)), .sand, "segment cell (\(x), \(y)) crumbles")
            }
        }
        XCTAssertEqual(sim.material(at: p(13, 16)), .solid, "target behind the left segment")
        XCTAssertEqual(sim.material(at: p(19, 16)), .solid, "target behind the right segment")
        let changed = changedCells(before, sim)
        XCTAssertEqual(Set(changed.map { p(2 * center.x - $0.x, $0.y) }), changed)
    }

    // MARK: - Rim

    /// Radius 3, power 100 in rock: some rock inside the disk crumbles to sand,
    /// nothing outside it changes, and crumbled cells are neither destroyed
    /// nor flashed (the center always flashes).
    func testRimCrumblesSolidToSandOnlyInsideRadius() {
        var sim = filledSimulation(.solid, extent: 6)
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        let result = explode(&sim, radius: 3, power: 100, explodedCells: &explodedCells, blastCellCount: &blastCellCount)

        var crumbled: Set<CellPosition> = []
        for y in -6...6 {
            for x in -6...6 {
                let material = sim.material(at: p(x, y))
                if x * x + y * y > 9 {
                    XCTAssertEqual(material, .solid, "(\(x), \(y)) is outside the disk")
                } else if material == .sand {
                    crumbled.insert(p(x, y))
                }
            }
        }
        XCTAssertFalse(crumbled.isEmpty, "some rock in the disk crumbles")
        XCTAssertTrue(crumbled.isDisjoint(with: result.destroyed))
        let flash = Set(result.blastFlash)
        for cell in crumbled where cell != p(0, 0) {
            XCTAssertFalse(flash.contains(cell), "crumbled \(cell) is not flashed")
        }
    }

    /// Radius 4, power 150 in rock: the 13 cells within distance 2 receive at
    /// least 87, so each is destroyed or crumbles; none stays rock.
    func testCrumbleLeavesNoReachedSolidNearCenter() {
        var destroyedTotal = 0
        var sandTotal = 0
        for tick in UInt64(1)...20 {
            var sim = filledSimulation(.solid, extent: 6)
            var explodedCells: Set<CellPosition> = []
            var blastCellCount = 0
            let result = explode(&sim, radius: 4, power: 150, tick: tick,
                                 explodedCells: &explodedCells, blastCellCount: &blastCellCount)
            let near = disk(radius: 2)
            XCTAssertEqual(near.count, 13)
            for cell in near {
                XCTAssertNotEqual(sim.material(at: cell), .solid, "tick \(tick): \(cell) stays rock")
                if sim.material(at: cell) == .sand { sandTotal += 1 }
            }
            destroyedTotal += result.destroyed.count
            XCTAssertEqual(blastCellCount, result.destroyed.count, "tick \(tick): only destroyed cells count")
        }
        XCTAssertGreaterThanOrEqual(destroyedTotal, 1)
        XCTAssertGreaterThanOrEqual(sandTotal, 1)
    }

    /// Radius 4, power 150 in rock: every disk cell ends as its received power
    /// allows (falloff less 45 per surviving cell on its line). Rock stays only
    /// below half its hardness 90, sand means at least half, and a destroyed
    /// cell received more than the hardness.
    func testCrumbleInvariantHoldsForEveryReachedCell() {
        let falloff = [0, 1, 2, 4, 5, 8, 9, 10, 13, 16].map {
            blastFalloffPower(power: 150, radiusSquared: 16, distanceSquared: $0)
        }
        XCTAssertEqual(falloff, [150, 146, 141, 132, 127, 113, 108, 104, 90, 75])

        var outerSand = 0
        var reachedSolid = 0
        for tick in UInt64(1)...20 {
            var sim = filledSimulation(.solid, extent: 6)
            var explodedCells: Set<CellPosition> = []
            var blastCellCount = 0
            _ = explode(&sim, radius: 4, power: 150, tick: tick,
                        explodedCells: &explodedCells, blastCellCount: &blastCellCount)
            let cells = disk(radius: 4)
            XCTAssertEqual(cells.count, 49)
            for cell in cells {
                let distanceSquared = cell.x * cell.x + cell.y * cell.y
                let survivors = lineIntermediates(cell.x, cell.y).filter {
                    let between = sim.material(at: $0)
                    return between == .solid || between == .sand
                }.count
                let received = max(0, blastFalloffPower(power: 150, radiusSquared: 16,
                                                        distanceSquared: distanceSquared) - 45 * survivors)
                let material = sim.material(at: cell)
                let context = "tick \(tick): \(cell) received \(received)"
                switch material {
                case .solid:
                    XCTAssertLessThan(2 * received, 90, context)
                    if received > 0 { reachedSolid += 1 }
                case .sand:
                    XCTAssertGreaterThanOrEqual(2 * received, 90, context)
                    if distanceSquared > 4 { outerSand += 1 }
                case .empty, .fire:
                    XCTAssertGreaterThan(received, 90, context)
                default:
                    XCTFail("\(context): unexpected \(material)")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(outerSand, 1, "sand beyond distance 2")
        XCTAssertGreaterThanOrEqual(reachedSolid, 1, "rock reached below the crumble threshold")
    }

    // MARK: - Projectile into a wall

    /// A bomb that hits a one-cell-thick sanctuary-wall floor explodes from
    /// the cell in front of it: rock beyond the wall is untouched, rock beside
    /// the impact crumbles (distance squared 16 receives 70), and the explosion
    /// is still reported at the wall cell it hit.
    func testBombIntoOneThickWallCratersNearSideOnly() throws {
        var sim = Simulation(seed: 1)
        fill(&sim, .solid, x: 0...31, y: 0...9)
        fill(&sim, .sanctuaryWall, x: 0...31, y: 10...10)
        sim.set(.solid, at: p(12, 11), thermal: .zero)
        sim.set(.solid, at: p(20, 11), thermal: .zero)
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        XCTAssertEqual(bomb.explosionRadius, 4)
        XCTAssertEqual(bomb.explosionPower, 140)
        let before = materials(sim, x: 0...31, y: 0...9)

        XCTAssertNotEqual(sim.spawnProjectile(blueprint: bomb, origin: p(16, 14), target: p(16, 10)), 0)
        var ticks = 0
        repeat {
            try sim.advance()
            ticks += 1
        } while !sim.snapshot.projectiles.isEmpty && ticks < 60
        XCTAssertTrue(sim.snapshot.projectiles.isEmpty, "the bomb lands within 60 ticks")

        XCTAssertEqual(changedCells(before, sim), [], "nothing beyond the wall changes")
        XCTAssertEqual(sim.material(at: p(12, 11)), .sand)
        XCTAssertEqual(sim.material(at: p(20, 11)), .sand)
        XCTAssertEqual(sim.explosionDamageEvents.last?.center, p(16, 10))
    }

    // MARK: - Helpers

    /// Cells strictly between the origin and the offset `(dx, dy)` on the
    /// blast line, in step order.
    private func lineIntermediates(_ dx: Int, _ dy: Int) -> [CellPosition] {
        let ax = abs(dx), ay = abs(dy)
        let sx = dx < 0 ? -1 : 1, sy = dy < 0 ? -1 : 1
        let major = max(ax, ay), minor = min(ax, ay)
        return stride(from: 1, to: major, by: 1).map { step in
            let offset = blastLineMinor(step: step, major: major, minor: minor)
            return ax >= ay ? p(sx * step, sy * offset) : p(sx * offset, sy * step)
        }
    }

    func testHelpersPinFalloffAndLine() {
        let falloff = [0, 1, 2, 4, 5, 8, 9].map { blastFalloffPower(power: 100, radiusSquared: 9, distanceSquared: $0) }
        XCTAssertEqual(falloff, [100, 95, 89, 78, 73, 56, 50])
        XCTAssertEqual(blastFalloffPower(power: 100, radiusSquared: 0, distanceSquared: 0), 100)
        XCTAssertEqual(blastLineMinor(step: 1, major: 2, minor: 1), 1)

        for dy in -6...6 {
            for dx in -6...6 {
                let line = lineIntermediates(dx, dy)
                XCTAssertEqual(lineIntermediates(dy, dx), line.map { p($0.y, $0.x) }, "transpose of (\(dx), \(dy))")
                XCTAssertEqual(lineIntermediates(-dx, dy), line.map { p(-$0.x, $0.y) }, "x mirror of (\(dx), \(dy))")
                XCTAssertEqual(lineIntermediates(dx, -dy), line.map { p($0.x, -$0.y) }, "y mirror of (\(dx), \(dy))")
                // 8-connected from origin to target; each step precedes the
                // target in the plan's (|dy|, |dx|) order.
                var previous = p(0, 0)
                for cell in line + [p(dx, dy)] {
                    XCTAssertLessThanOrEqual(max(abs(cell.x - previous.x), abs(cell.y - previous.y)), 1,
                                             "gap before \(cell) on (\(dx), \(dy))")
                    previous = cell
                }
                for cell in line {
                    XCTAssertTrue((abs(cell.y), abs(cell.x)) < (abs(dy), abs(dx)), "\(cell) precedes (\(dx), \(dy))")
                }
            }
        }
    }

    // MARK: - Evidence

    /// Prints destroyed and crumbled counts of a blast of radius 3, power 100
    /// (gunpowder chain size) in uniform sand and uniform rock over twenty ticks.
    func testReportsBombCounts() {
        for material in [Material.sand, .solid] {
            var destroyedTotal = 0
            var crumbledTotal = 0
            for tick in UInt64(1)...20 {
                var sim = filledSimulation(material, extent: 6)
                var explodedCells: Set<CellPosition> = []
                var blastCellCount = 0
                let result = explode(&sim, radius: 3, power: 100, tick: tick,
                                     explodedCells: &explodedCells, blastCellCount: &blastCellCount)
                destroyedTotal += result.destroyed.count
                if material == .solid {
                    for y in -6...6 {
                        for x in -6...6 where sim.material(at: p(x, y)) == .sand {
                            crumbledTotal += 1
                        }
                    }
                }
            }
            print("BOMB_COUNTS material=\(material) destroyed=\(destroyedTotal) crumbled=\(crumbledTotal)")
            XCTAssertGreaterThan(destroyedTotal, 0, "the blast destroys some \(material)")
            if material == .solid {
                XCTAssertGreaterThan(crumbledTotal, 0, "the blast crumbles some rock")
            }
        }
    }
}
