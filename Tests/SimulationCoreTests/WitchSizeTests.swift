@testable import SimulationCore
import XCTest

/// The witch's body, 7 x 16 cells, against the world: the gaps, steps and
/// ceilings that stop her, and how close a bomber comes before it winds up.
final class WitchSizeTests: XCTestCase {
    private static let floorTop = 20
    private static let standing = floorTop + 1

    func testBodyMeasuresSevenBySixteen() {
        for position in [CellPosition(x: 0, y: 0), CellPosition(x: -40, y: 33)] {
            let character = FixtureCharacter(position: position)
            XCTAssertEqual(character.bodyCells.count, 112)
            XCTAssertEqual(character.bodyRect, CellRect(minX: position.x, minY: position.y,
                                                        maxX: position.x + 6, maxY: position.y + 15))
        }
    }

    // MARK: - Terrain

    func testGapsStopOrPassHer() throws {
        for (gapWidth, falls) in [(6, false), (7, true)] {
            var cells = Self.floor()
            for x in 30..<(30 + gapWidth) {
                for y in 5...Self.floorTop { cells[CellPosition(x: x, y: y)] = nil }
            }
            var run = try Self.run(cells, x: 30)
            for _ in 0..<60 { try run.advance(horizontal: 0, jump: false) }
            XCTAssertEqual(run.character.position, CellPosition(x: 30, y: falls ? 5 : Self.standing),
                           "floor gap \(gapWidth) wide")
        }
        for (tunnelHeight, passes) in [(15, false), (16, true)] {
            var cells = Self.floor()
            for x in 40..<60 {
                for y in (Self.standing + tunnelHeight)..<70 { cells[CellPosition(x: x, y: y)] = .solid }
            }
            var run = try Self.run(cells, x: 20)
            for _ in 0..<50 { try run.advance(horizontal: 1, jump: false) }
            XCTAssertEqual(run.character.position, CellPosition(x: passes ? 70 : 33, y: Self.standing),
                           "tunnel \(tunnelHeight) tall")
        }
    }

    func testThreeCellStepAndLowCeiling() throws {
        for (stepHeight, climbs) in [(3, true), (4, false)] {
            var cells = Self.floor()
            for x in 40..<96 {
                for y in Self.standing..<(Self.standing + stepHeight) { cells[CellPosition(x: x, y: y)] = .solid }
            }
            var run = try Self.run(cells, x: 20)
            for _ in 0..<50 { try run.advance(horizontal: 1, jump: false) }
            XCTAssertEqual(run.character.position,
                           climbs ? CellPosition(x: 70, y: Self.standing + 3) : CellPosition(x: 33, y: Self.standing),
                           "step \(stepHeight) high")
        }

        var cells = Self.floor()
        for x in 0..<96 { cells[CellPosition(x: x, y: Self.standing + 18)] = .solid }
        var run = try Self.run(cells, x: 40)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertTrue(run.character.grounded)
        var peak = run.character.position.y
        for tick in 0..<40 {
            try run.advance(horizontal: 0, jump: tick == 0)
            peak = max(peak, run.character.position.y)
            let blocked = run.character.bodyCells.filter { run.simulation.material(at: $0).blocksCharacter }
            XCTAssertTrue(blocked.isEmpty, "tick \(tick): \(blocked.count) blocked cells")
        }
        XCTAssertEqual(peak, Self.standing + 2)
        XCTAssertEqual(run.character.position.y, Self.standing)
        XCTAssertTrue(run.character.grounded)
    }

    // MARK: - Bomber

    func testBomberTriggersOnLevelGround() {
        let character = FixtureCharacter(position: CellPosition(x: 0, y: 0))
        for side in [-1, 1] {
            for (distance, triggers) in [(5, true), (6, false)] {
                XCTAssertEqual(windsUp(bomberCenterX: character.cameraCenter.x + side * distance,
                                       aim: CreatureAim(characterPosition: character.position),
                                       body: .box(character.bodyRect), targetMode: .player), triggers,
                               "side \(side), centres \(distance) apart")
            }
        }
    }

    func testBomberTriggersAtACreatureOnTheSameFloor() {
        let target = Creature(id: 2, kind: .broodmite, position: CellPosition(x: 0, y: 0))
        for side in [-1, 1] {
            for (distance, triggers) in [(3, true), (4, false)] {
                XCTAssertEqual(windsUp(bomberCenterX: target.center.x + side * distance,
                                       aim: CreatureAim(creature: target), body: target.bodyShape,
                                       targetMode: .creature), triggers, "side \(side), centres \(distance) apart")
            }
        }
    }

    /// One tick of a suicidegrub on the floor of its target.
    private func windsUp(bomberCenterX: Int, aim: CreatureAim, body: BodyShape,
                         targetMode: CreatureTargetMode) -> Bool {
        var bomber = Creature(id: 1, kind: .suicidegrub, position: CellPosition(x: bomberCenterX - 1, y: 0))
        XCTAssertEqual(bomber.center.x, bomberCenterX)
        _ = bomber.advance(bounds: Simulation.coordinateBounds, materialAt: { $0.y < 0 ? .solid : .empty },
                           aim: aim, characterBody: body, territory: nil, targetMode: targetMode)
        return bomber.state == .windingUp
    }

    // MARK: - Worlds

    private static func floor() -> [CellPosition: Material] {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<96 {
            for y in 0...floorTop { cells[CellPosition(x: x, y: y)] = .solid }
        }
        return cells
    }

    private static func run(_ cells: [CellPosition: Material], x: Int) throws -> CaveRun {
        try CaveRun.authored(seed: 7, width: 96, height: 80, cells: cells,
                             playerPosition: CellPosition(x: x, y: standing))
    }
}
