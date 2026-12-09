import XCTest
@testable import SimulationCore

final class BiomeHazardTests: XCTestCase {

    /// advanceBiomeHazards is deterministic: same inputs => same outputs.
    func testAdvanceBiomeHazardsDeterministic() {
        let hazards = [
            BiomeHazard(id: 1, kind: .fallingIce, position: CellPosition(x: 10, y: 50), size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1),
            BiomeHazard(id: 2, kind: .fallingIce, position: CellPosition(x: 20, y: 48), size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)
        ]

        var h1 = hazards
        var h2 = hazards

        let materialAt: (CellPosition) -> Material = { pos in
            // Floor at y = 0
            return pos.y <= 0 ? .solid : .empty
        }
        let characterBody: Set<CellPosition> = []
        let bounds = -100...100

        let r1 = advanceBiomeHazards(hazards: &h1, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)
        let r2 = advanceBiomeHazards(hazards: &h2, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)

        XCTAssertEqual(r1.landedRemovalIDs, r2.landedRemovalIDs)
        XCTAssertEqual(r1.playerDamage.map { $0.hazardID }, r2.playerDamage.map { $0.hazardID })
        XCTAssertEqual(r1.playerDamage.map { $0.damage }, r2.playerDamage.map { $0.damage })
        for (a, b) in zip(h1, h2) {
            XCTAssertEqual(a.position, b.position)
            XCTAssertEqual(a.landed, b.landed)
        }
    }

    /// Hazard landing on character body deals damage.
    func testFallingIceDamageOnCharacterCollision() {
        var hazards = [
            BiomeHazard(id: 1, kind: .fallingIce, position: CellPosition(x: 10, y: 2), size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)
        ]

        let materialAt: (CellPosition) -> Material = { pos in
            pos.y <= 0 ? .solid : .empty
        }
        let characterBody: Set<CellPosition> = [CellPosition(x: 10, y: 1)]
        let bounds = -100...100

        let result = advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)

        XCTAssertEqual(result.playerDamage.count, 1)
        XCTAssertEqual(result.playerDamage[0].damage, 1)
        XCTAssertTrue(hazards[0].landed)
    }

    /// Hazard stops at floor without damaging character.
    func testFallingIceStopsAtFloor() {
        var hazards = [
            BiomeHazard(id: 1, kind: .fallingIce, position: CellPosition(x: 10, y: 5), size: CellPosition(x: 1, y: 1), fallSpeed: 1, damage: 1)
        ]

        let materialAt: (CellPosition) -> Material = { pos in
            pos.y <= 0 ? .solid : .empty
        }
        let characterBody: Set<CellPosition> = [CellPosition(x: 50, y: 1)]
        let bounds = -100...100

        // Advance 5 ticks: starts at y=5, falls to y=0 (floor at y=0, checks floor at y=-1)
        for _ in 0..<6 {
            let result = advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)
            XCTAssertTrue(result.playerDamage.isEmpty, "Character is far away")
            if hazards[0].landed { break }
        }

        XCTAssertTrue(hazards[0].landed)
        XCTAssertEqual(hazards[0].position.y, 1) // Stops just above floor
        // No player damage since character is far away
        XCTAssertEqual(advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds).playerDamage.count, 0)
    }

    /// Hazards that fall below world bounds are removed.
    func testHazardsRemovedBelowWorldBounds() {
        var hazards = [
            BiomeHazard(id: 1, kind: .fallingIce, position: CellPosition(x: 10, y: -90), size: CellPosition(x: 1, y: 1), fallSpeed: 10, damage: 1)
        ]

        let materialAt: (CellPosition) -> Material = { _ in .empty }
        let characterBody: Set<CellPosition> = []
        let bounds = -100...100

        let result = advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)

        XCTAssertTrue(hazards[0].landed)
        XCTAssertEqual(result.landedRemovalIDs, [1])
    }

    /// FallSpeed > 1: hazard moves multiple cells per tick.
    func testFallingIceFallSpeedGreaterThanOne() {
        var hazards = [
            BiomeHazard(id: 1, kind: .fallingIce, position: CellPosition(x: 10, y: 10), size: CellPosition(x: 1, y: 1), fallSpeed: 3, damage: 1)
        ]

        let materialAt: (CellPosition) -> Material = { pos in
            pos.y <= 0 ? .solid : .empty
        }
        let characterBody: Set<CellPosition> = []
        let bounds = -100...100

        // First tick: 10 -> 7
        _ = advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)
        XCTAssertEqual(hazards[0].position.y, 7)
        XCTAssertFalse(hazards[0].landed)

        // Second tick: 7 -> 4
        _ = advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)
        XCTAssertEqual(hazards[0].position.y, 4)
        XCTAssertFalse(hazards[0].landed)

        // Third tick: 4 -> 1, floor at y=0 checked at y=0 -> landed
        _ = advanceBiomeHazards(hazards: &hazards, materialAt: materialAt, characterBody: characterBody, worldBounds: bounds)
        XCTAssertTrue(hazards[0].landed)
    }
}