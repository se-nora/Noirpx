import XCTest
@testable import SimulationCore

/// `BodySplash.materialThrows` as a pure function of two character states and
/// the cells around them.
final class BodySplashTests: XCTestCase {
    /// A body that covers x 0...6 and, from `y` up, sixteen rows.
    private func body(y: Int = 0, velocity: Int = 0, landing: (impact: Int, fall: Int)? = nil) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: 0, y: y), grounded: landing != nil, verticalVelocity: velocity,
                         verticalRemainder: 0, lastLandingImpactVelocity: landing?.impact ?? 0,
                         landedThisTick: landing != nil, lastLandingFallDistance: landing?.fall ?? 0)
    }

    /// The throws of a move that ends in `after` from three cells higher.
    private func materialThrows(to after: FixtureCharacter, previous: [MaterialThrow] = [],
                                _ materialAt: (CellPosition) -> Material) -> [MaterialThrow] {
        BodySplash.materialThrows(before: body(y: 3), after: after, previous: previous, materialAt: materialAt)
    }

    private func liquid(minX: Int, maxX: Int, limit: Int, impulseX: Int32, rise: Int32) -> MaterialThrow {
        MaterialThrow(cells: CellRect(minX: minX, minY: 0, maxX: maxX, maxY: 15),
                      impulse: FixedPoint(x: impulseX, y: rise), cellLimit: limit, matter: .liquid)
    }

    private func sand(minX: Int, maxX: Int, impulseX: Int32, rise: Int32) -> MaterialThrow {
        MaterialThrow(cells: CellRect(minX: minX, minY: -3, maxX: maxX, maxY: 2),
                      impulse: FixedPoint(x: impulseX, y: rise), cellLimit: maxX - minX + 1, matter: .sand)
    }

    func testLiquidThrowsGrowWithEntrySpeed() {
        let table: [(speed: Int, margin: Int, rise: Int32)] = [
            (5, 2, 512), (6, 2, 552), (7, 2, 592), (8, 3, 632), (9, 3, 672), (10, 3, 712), (11, 4, 752), (12, 4, 792),
        ]
        for (speed, margin, rise) in table {
            let expected = [liquid(minX: -margin, maxX: 2, limit: margin + 2, impulseX: -64, rise: rise),
                            liquid(minX: 4, maxX: 6 + margin, limit: margin + 2, impulseX: 64, rise: rise)]
            for material in [Material.water, .oil] {
                XCTAssertEqual(materialThrows(to: body(velocity: -speed)) { $0.y <= 0 ? material : .empty }, expected,
                               "\(material) at speed \(speed)")
            }
            let puddle = materialThrows(to: body(landing: (impact: speed, fall: 0))) { cell in
                if cell.y > 0 { return .empty }
                return cell.y == 0 ? .water : .solid
            }
            XCTAssertEqual(puddle, expected, "landing in a puddle at speed \(speed)")
        }
    }

    /// One sand cell under the body is enough, whichever it is, and the throws
    /// lie beside the body: never over a cell of the row it rests on.
    func testSandThrowsExcludeSupportCells() {
        let table: [(fall: Int, margin: Int, rise: Int32)] = [
            (25, 4, 518), (35, 4, 578), (36, 5, 584), (48, 6, 656), (60, 7, 728), (71, 7, 794), (72, 8, 800),
            (1_215, 8, 800),
        ]
        for (fall, margin, rise) in table {
            for sandColumn in 0...6 {
                let thrown = materialThrows(to: body(landing: (impact: 12, fall: fall))) { cell in
                    if cell.y >= 0 { return .empty }
                    return cell.x == sandColumn ? .sand : .solid
                }
                XCTAssertEqual(thrown, [sand(minX: -margin, maxX: -1, impulseX: -64, rise: rise),
                                        sand(minX: 7, maxX: 6 + margin, impulseX: 64, rise: rise)],
                               "fall \(fall), sand in column \(sandColumn)")
                for x in 0...6 {
                    XCTAssertFalse(thrown.contains { $0.cells.contains(CellPosition(x: x, y: -1)) }, "fall \(fall)")
                }
            }
        }
    }

    func testNoThrowAtOrBelowThresholds() {
        let water: (CellPosition) -> Material = { $0.y <= 0 ? .water : .empty }
        let sandBed: (CellPosition) -> Material = { $0.y < 0 ? .sand : .empty }
        let safeSpeed = FixtureCharacter.safeLandingSpeed
        let safeFall = PlayerVitals.safeFallCells
        func thrown(_ after: FixtureCharacter, _ materialAt: (CellPosition) -> Material) -> Int {
            materialThrows(to: after, materialAt).count
        }

        XCTAssertEqual(thrown(body(velocity: -safeSpeed - 1), water), 2)
        for velocity in -safeSpeed...12 {
            XCTAssertEqual(thrown(body(velocity: velocity), water), 0, "velocity \(velocity)")
        }
        XCTAssertEqual(thrown(body(landing: (impact: safeSpeed, fall: 0)), water), 0, "slow landing in a puddle")

        XCTAssertEqual(thrown(body(velocity: -12)) { cell in
            if cell.y != 0 { return .empty }
            return cell.x < 2 ? .oil : .water
        }, 2, "water and oil count together")
        XCTAssertEqual(thrown(body(velocity: -12)) { $0.y <= 3 ? .water : .empty }, 0, "in the liquid already")
        for material in [Material.lava, .acid, .sand] {
            XCTAssertEqual(thrown(body(velocity: -12)) { $0.y <= 0 ? material : .empty }, 0, "into \(material)")
        }

        XCTAssertEqual(thrown(body(landing: (impact: 12, fall: safeFall + 1)), sandBed), 2)
        for fall in 0...safeFall {
            XCTAssertEqual(thrown(body(landing: (impact: 12, fall: fall)), sandBed), 0, "fall \(fall)")
        }
        XCTAssertEqual(thrown(body(landing: (impact: 12, fall: 100))) { $0.y < 0 ? .solid : .empty }, 0, "on rock")
        XCTAssertEqual(thrown(body(landing: (impact: 12, fall: 100))) { cell in
            if cell.y >= 0 { return .empty }
            return (0...6).contains(cell.x) ? .solid : .sand
        }, 0, "sand only beside the body")
        let standing = FixtureCharacter(position: CellPosition(x: 0, y: 0), grounded: true, verticalVelocity: 0,
                                        verticalRemainder: 0, lastLandingImpactVelocity: 12,
                                        lastLandingFallDistance: 100)
        XCTAssertEqual(thrown(standing, sandBed), 0, "a landing of an earlier tick")
    }

    /// One row of the body is what counts as immersed; no liquid is thrown from
    /// under her middle column.
    func testSplashNeedsOneBodyRow() {
        XCTAssertEqual(materialThrows(to: body(velocity: -12)) { $0.y == 0 && $0.x < 6 ? .water : .empty }, [])
        let thrown = materialThrows(to: body(velocity: -12)) { $0.y == 0 ? .water : .empty }
        XCTAssertEqual(thrown.count, 2)
        for y in 0...15 {
            XCTAssertFalse(thrown.contains { $0.cells.contains(CellPosition(x: 3, y: y)) }, "row \(y)")
        }
    }

    /// The throw of an entry can empty the row the body is in, which is no
    /// reason to enter again. Sand thrown on the move before does not count.
    func testEntryDoesNotThrowOnTwoMovesInARow() {
        let water: (CellPosition) -> Material = { $0.y <= 0 ? .water : .empty }
        let entry = materialThrows(to: body(velocity: -12), water)
        XCTAssertEqual(entry.count, 2)
        XCTAssertEqual(materialThrows(to: body(velocity: -12), previous: entry, water), [])
        let sandThrow = sand(minX: -4, maxX: -1, impulseX: -64, rise: 518)
        XCTAssertEqual(materialThrows(to: body(velocity: -12), previous: [sandThrow], water), entry)
    }

    /// A save can hold any 32-bit velocity, and the queue traps on a throw out
    /// of range.
    func testExtremeVelocityThrowsAsTerminalSpeed() {
        let water: (CellPosition) -> Material = { $0.y <= 0 ? .water : .empty }
        let terminal = materialThrows(to: body(velocity: -12), water)
        XCTAssertEqual(terminal.count, 2)
        for velocity in [-13, Int(Int32.min), Int.min] {
            XCTAssertEqual(materialThrows(to: body(velocity: velocity), water), terminal, "velocity \(velocity)")
        }
        for impact in [13, Int(Int32.max), Int.max] {
            XCTAssertEqual(materialThrows(to: body(landing: (impact: impact, fall: 0)), water), terminal,
                           "impact \(impact)")
        }
    }

    /// The queue refuses throws out of range, so the weakest and the strongest
    /// must be in it. A puddle over sand fires all four.
    func testAllThrowsAreWithinLimits() {
        for speed in 5...12 {
            for fall in [25, 60, 100_000] {
                let thrown = materialThrows(to: body(landing: (impact: speed, fall: fall))) { cell in
                    if cell.y > 0 { return .empty }
                    return cell.y == 0 ? .water : .sand
                }
                XCTAssertEqual(thrown.map(\.matter), [.liquid, .liquid, .sand, .sand])
                XCTAssertLessThanOrEqual(thrown.count, maxQueuedMaterialThrows)
                XCTAssertTrue(thrown.allSatisfy(\.isWithinLimits), "speed \(speed), fall \(fall)")
            }
        }
    }
}
