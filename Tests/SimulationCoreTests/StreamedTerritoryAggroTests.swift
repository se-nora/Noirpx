@testable import SimulationCore
import XCTest

/// A territory member chases while the player's center cell is inside its
/// territory; outside, the species' radii apply.
final class StreamedTerritoryAggroTests: XCTestCase {
    /// Cells x -192...-1, y -64...127.
    private let territory = TerritoryComponent(center: ChunkPosition(x: -2, y: 0), waypoints: [])

    // MARK: - Helpers

    private func flatFloor(_ cell: CellPosition) -> Material {
        cell.y == -1 ? .solid : .empty
    }

    private func creature(_ kind: Creature.Kind = .crawler, x: Int = 100) -> Creature {
        Creature(id: 1, kind: kind, position: CellPosition(x: x, y: 0))
    }

    /// One creature tick with the character's center at (`centerX`, `centerY`),
    /// or at the creature's height when `centerY` is nil.
    @discardableResult
    private func step(_ creature: inout Creature, centerX: Int, centerY: Int? = nil) -> Creature.TickResult {
        let y = centerY ?? creature.center.y
        return creature.advance(bounds: -512...511, materialAt: flatFloor,
                                characterPosition: CellPosition(x: centerX - FixtureCharacter.width / 2,
                                                                y: y - FixtureCharacter.height / 2),
                                characterBody: .empty, territory: territory)
    }

    private func distance(_ creature: Creature, toCenterX centerX: Int) -> Int {
        abs(creature.center.x - centerX)
    }

    // MARK: - Starting a chase

    func testIdleMemberChasesPlayerInsideTerritoryBeyondDetection() {
        var member = creature()
        XCTAssertEqual(member.state, .idle)
        XCTAssertGreaterThan(distance(member, toCenterX: -1), member.detectionRadius)
        step(&member, centerX: -1)
        XCTAssertEqual(member.state, .chase)
    }

    func testWanderingMemberChasesPlayerInsideTerritory() {
        var member = creature()
        for _ in 0..<120 {
            step(&member, centerX: -400)
        }
        XCTAssertEqual(member.state, .wander)
        XCTAssertGreaterThan(distance(member, toCenterX: -1), member.detectionRadius)
        step(&member, centerX: -1)
        XCTAssertEqual(member.state, .chase)
    }

    // MARK: - Keeping and giving up a chase

    func testChasingMemberDoesNotGiveUpWhileInsideTerritory() {
        var member = creature()
        for tick in 1...120 {
            XCTAssertGreaterThan(distance(member, toCenterX: -190), member.loseInterestRadius, "tick \(tick)")
            step(&member, centerX: -190)
            XCTAssertEqual(member.state, .chase, "tick \(tick)")
        }
    }

    func testOutsideTerritoryKeepsRadiusGiveUp() {
        var member = creature()
        step(&member, centerX: -190)
        XCTAssertEqual(member.state, .chase)
        for tick in 1...60 {
            XCTAssertGreaterThan(distance(member, toCenterX: -193), member.loseInterestRadius, "tick \(tick)")
            step(&member, centerX: -193)
            XCTAssertEqual(member.state, tick < 60 ? .chase : .wander, "tick \(tick)")
        }
        for tick in 1...300 {
            step(&member, centerX: -600)
            XCTAssertEqual(member.state, tick < 300 ? .wander : .idle, "wander tick \(tick)")
        }
    }

    // MARK: - Edges

    func testEdgeCellsAndOneOutside() {
        var onEdge = creature()
        step(&onEdge, centerX: -1)
        XCTAssertEqual(onEdge.state, .chase, "x = -1 is inside")

        var outside = creature()
        for tick in 1...10 {
            step(&outside, centerX: 0)
            XCTAssertEqual(outside.state, .idle, "tick \(tick)")
        }

        var detecting = creature(x: 20)
        XCTAssertLessThanOrEqual(distance(detecting, toCenterX: 0), detecting.detectionRadius)
        step(&detecting, centerX: 0)
        XCTAssertEqual(detecting.state, .chase, "detection still applies outside")

        var topEdge = creature()
        step(&topEdge, centerX: -1, centerY: 127)
        XCTAssertEqual(topEdge.state, .chase, "y = 127 is inside")

        var aboveTop = creature()
        step(&aboveTop, centerX: -1, centerY: 128)
        XCTAssertEqual(aboveTop.state, .idle, "y = 128 is outside")
    }

    // MARK: - Attack modes

    func testTurretMemberStaysIdle() {
        var turret = creature(.turretmoth, x: -100)
        XCTAssertTrue(territory.cells.contains(turret.center))
        for tick in 1...200 {
            step(&turret, centerX: -190)
            XCTAssertEqual(turret.state, .idle, "tick \(tick)")
        }
    }

    func testRangedMemberChasingBeyondDetectionDoesNotWindUp() {
        var member = creature(.spitling)
        var spawned = 0
        var beyondTicks = 0
        for tick in 1...200 where distance(member, toCenterX: -190) > member.detectionRadius {
            let result = step(&member, centerX: -190)
            beyondTicks += 1
            spawned += result.projectileSpawns.count
            XCTAssertEqual(member.state, .chase, "tick \(tick)")
            XCTAssertEqual(member.windUpRemaining, 0, "tick \(tick)")
        }
        XCTAssertGreaterThan(beyondTicks, 60)
        XCTAssertEqual(spawned, 0)
    }
}
