import XCTest
@testable import SimulationCore

/// How far from a blast a creature takes its power: its center within Chebyshev
/// 4 of the blast center, or inside the disk of radius
/// `explosionDamageReach(radius:)`.
final class ExplosionDamageReachTests: XCTestCase {
    private let blast = CellPosition(x: 200, y: 11)
    private let floorTop = 9

    /// A run over an indestructible floor, with one idle crawler at `position`
    /// (standing on its own ledge when `ledge` is set) and the player far from
    /// every blast.
    private func reachRun(creatureAt position: CellPosition, ledge: Bool = false) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in 0...floorTop {
            for x in 0..<1024 {
                cells[CellPosition(x: x, y: y)] = .sanctuaryWall
            }
        }
        if ledge {
            for x in (position.x - 1)...(position.x + 4) {
                cells[CellPosition(x: x, y: position.y - 1)] = .sanctuaryWall
            }
        }
        var run = try CaveRun.authored(seed: 1, width: 1024, height: 128, cells: cells,
                                       playerPosition: CellPosition(x: 900, y: 10))
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: position))
        return run
    }

    private func assertCreature(at position: CellPosition, radius: Int, isHit: Bool, ledge: Bool = false,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        var run = try reachRun(creatureAt: position, ledge: ledge)
        XCTAssertTrue(try run.enqueuePaintedBlast(center: blast, radius: radius), file: file, line: line)
        try run.advance(horizontal: 0, jump: false)

        let creature = try XCTUnwrap(run.creatures.first, file: file, line: line)
        let label = "radius \(radius), creature at \(position)"
        XCTAssertEqual(creature.position, position, label, file: file, line: line)
        if isHit {
            XCTAssertFalse(creature.alive, label, file: file, line: line)
            XCTAssertEqual(creature.lastDamageSource, .explosion, label, file: file, line: line)
        } else {
            XCTAssertTrue(creature.alive, label, file: file, line: line)
            XCTAssertEqual(creature.health, creature.maxHealth, label, file: file, line: line)
            XCTAssertNil(creature.lastDamageSource, label, file: file, line: line)
        }
    }

    /// The crawler position whose center is `(dx, dy)` from the blast center.
    private func crawlerPosition(dx: Int, dy: Int) -> CellPosition {
        CellPosition(x: blast.x + dx - 2, y: blast.y + dy - 1)
    }

    func testPaintedBlastReachesCreaturesOutToItsReachAlongTheAxis() throws {
        for (radius, expected) in [(1, 4), (32, 32), (128, 128)] {
            let reach = explosionDamageReach(radius: radius)
            XCTAssertEqual(reach, expected)
            for side in [1, -1] {
                try assertCreature(at: crawlerPosition(dx: side * reach, dy: 0), radius: radius, isHit: true)
                try assertCreature(at: crawlerPosition(dx: side * (reach + 1), dy: 0), radius: radius, isHit: false)
            }
        }
    }

    func testLargeBlastReachIsRound() throws {
        try assertCreature(at: crawlerPosition(dx: 40, dy: 0), radius: 64, isHit: true, ledge: true)
        try assertCreature(at: crawlerPosition(dx: 45, dy: 45), radius: 64, isHit: true, ledge: true)
        try assertCreature(at: crawlerPosition(dx: 46, dy: 46), radius: 64, isHit: false, ledge: true)
    }

    func testSmallBlastKeepsTheNearSquare() throws {
        try assertCreature(at: crawlerPosition(dx: 5, dy: 0), radius: 3, isHit: false, ledge: true)
        try assertCreature(at: crawlerPosition(dx: 4, dy: 4), radius: 3, isHit: true, ledge: true)
    }

    func testPredicateIsTheUnionOfTheNearSquareAndTheDisk() {
        XCTAssertTrue(explosionReachesCreature(dx: 2_000_000, dy: 2_000_000, radius: Int.max))
        XCTAssertFalse(explosionReachesCreature(dx: Int.min, dy: 0, radius: 128))
        XCTAssertTrue(explosionReachesCreature(dx: 0, dy: 0, radius: 0))
        XCTAssertTrue(explosionReachesCreature(dx: 3, dy: 4, radius: 0))
        // Outside the disk of radius 5 (d2 = 32), inside the near square.
        XCTAssertTrue(explosionReachesCreature(dx: 4, dy: 4, radius: 5))
        // Outside both (d2 = 26).
        XCTAssertFalse(explosionReachesCreature(dx: 5, dy: 1, radius: 5))
        XCTAssertTrue(explosionReachesCreature(dx: 0, dy: 40, radius: 64))
        XCTAssertFalse(explosionReachesCreature(dx: 0, dy: -65, radius: 64))
    }
}
