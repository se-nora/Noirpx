/// Deterministic replay tests for player status effects: fire, acid, explosion.
/// Two runs with identical seed and inputs must stay in lockstep — position,
/// status slot values, and sessionDigest — at every tick.
@testable import SimulationCore
import XCTest

final class PlayerStatusReplayTests: XCTestCase {

    // MARK: - Fixtures

    private let spawn = CellPosition(x: 20, y: 10)
    private var bodyCell: CellPosition { CellPosition(x: spawn.x + 2, y: spawn.y + 1) }
    private var bodyRows: Range<Int> { spawn.y..<(spawn.y + FixtureCharacter.height) }

    /// Authored world with indestructible floor (y 0...9) plus `cells`.
    private func makeRun(_ cells: [CellPosition: Material] = [:], seed: UInt64 = 12345) throws -> CaveRun {
        var all: [CellPosition: Material] = [:]
        for x in 0..<128 {
            for y in 0...9 { all[CellPosition(x: x, y: y)] = .sanctuaryWall }
        }
        all.merge(cells) { _, new in new }
        return try CaveRun.authored(seed: seed, width: 128, height: 64, cells: all, playerPosition: spawn)
    }

    /// Slot helper: walls around the body, blood inside, `materials` along the bottom row.
    private func makeSlot(_ materials: [Material]) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for y in bodyRows {
            cells[CellPosition(x: spawn.x - 1, y: y)] = .sanctuaryWall
            cells[CellPosition(x: spawn.x + FixtureCharacter.width, y: y)] = .sanctuaryWall
            for x in spawn.x..<(spawn.x + FixtureCharacter.width) {
                cells[CellPosition(x: x, y: y)] = .blood
            }
        }
        for (offset, material) in materials.enumerated() {
            cells[CellPosition(x: spawn.x + 2 + offset, y: spawn.y)] = material
        }
        return try makeRun(cells)
    }

    /// Lockstep advance with no horizontal input, no jump.
    private func advance(_ run: inout CaveRun, ticks: Int = 1) throws {
        for _ in 0..<ticks { try run.advance(horizontal: 0, jump: false) }
    }

    private func effect(_ status: CreatureStatus, _ ticks: Int, _ potency: Int, _ source: StatusSource) -> StatusEffect {
        StatusEffect(status: status, remainingTicks: ticks, source: source, potency: potency)
    }

    private func blast(at center: CellPosition, radius: Int) -> ExplosionDamageEvent {
        ExplosionDamageEvent(center: center, power: 1, radius: radius, tick: 1)
    }

    // MARK: - Tests

    /// Fire at body cell every tick → burning status and sessionDigest stay identical.
    func testFireBurningDeterministic() throws {
        var runA = try makeRun()
        var runB = try makeRun()

        for tick in 0..<100 {
            try runA.paint(.fire, at: bodyCell)
            try runB.paint(.fire, at: bodyCell)

            try advance(&runA)
            try advance(&runB)

            // 1. Position
            XCTAssertEqual(runA.character.position, runB.character.position, "Tick \(tick): position diverged")

            // 2. Burning slot value (180 initial, one counted down in same tick = 179)
            XCTAssertEqual(runA.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Tick \(tick): runA burning")
            XCTAssertEqual(runB.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Tick \(tick): runB burning")

            // 3. Status equality between runs
            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Tick \(tick): burning slots differ")

            // 4. Session digest equality
            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Tick \(tick): sessionDigest mismatch")
        }
    }

    /// Two acid cells at body row → poisoned status and sessionDigest stay identical.
    func testAcidPoisonedDeterministic() throws {
        var runA = try makeSlot([.acid, .acid])
        var runB = try makeSlot([.acid, .acid])

        for tick in 0..<100 {
            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Tick \(tick): position diverged")

            // 240 initial, one counted down in same tick = 239
            XCTAssertEqual(runA.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid), "Tick \(tick): runA poisoned")
            XCTAssertEqual(runB.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid), "Tick \(tick): runB poisoned")

            XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Tick \(tick): poisoned slots differ")

            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Tick \(tick): sessionDigest mismatch")
        }
    }

    /// Explosion reaching body → stunned status and sessionDigest stay identical.
    func testExplosionStunnedDeterministic() throws {
        var runA = try makeRun()
        var runB = try makeRun()

        let blastEvent = blast(at: bodyCell, radius: 3)

        runA.testInjectDamage(projectilePaths: [], explosions: [blastEvent])
        runB.testInjectDamage(projectilePaths: [], explosions: [blastEvent])

        runA.advanceCreatures()
        runB.advanceCreatures()

        // At start: stun = 60, then each advance counts down
        for tick in 0..<60 {
            let expectedStunned = effect(.stunned, 60 - tick, 0, .explosion)

            XCTAssertEqual(runA.character.position, runB.character.position, "Tick \(tick): position diverged")
            XCTAssertEqual(runA.playerStatuses[.stunned], expectedStunned, "Tick \(tick): runA stunned")
            XCTAssertEqual(runB.playerStatuses[.stunned], expectedStunned, "Tick \(tick): runB stunned")
            XCTAssertEqual(runA.playerStatuses[.stunned], runB.playerStatuses[.stunned], "Tick \(tick): stunned slots differ")
            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Tick \(tick): sessionDigest mismatch")

            if tick < 59 {
                try advance(&runA)
                try advance(&runB)
            }
        }

        // Final advance to verify expiry
        try advance(&runA)
        try advance(&runB)
        XCTAssertEqual(runA.character.position, runB.character.position, "Final tick 60: position diverged")
        XCTAssertNil(runA.playerStatuses[.stunned], "Final tick 60: stun should expire")
        XCTAssertNil(runB.playerStatuses[.stunned], "Final tick 60: stun should expire")
        XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Final tick 60: burning slots differ")
        XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Final tick 60: poisoned slots differ")
        XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Final tick 60: sessionDigest mismatch")
    }

    /// Mixed exposure: fire 30 ticks → acid 30 ticks → explosion → sessionDigest identical throughout.
    /// Verifies all three statuses interact deterministically across phase boundaries.
    func testMixedExposureSessionDigest() throws {
        var runA = try makeRun()
        var runB = try makeRun()

        let acidCell = CellPosition(x: bodyCell.x, y: spawn.y)

        // Phase 1: Fire for 30 ticks (ticks 0-29)
        for tick in 0..<30 {
            try runA.paint(.fire, at: bodyCell)
            try runB.paint(.fire, at: bodyCell)

            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Fire tick \(tick): position diverged")
            // Burning refreshed to 180 each tick, then counted to 179
            XCTAssertEqual(runA.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Fire tick \(tick): runA burning")
            XCTAssertEqual(runB.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Fire tick \(tick): runB burning")
            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Fire tick \(tick): burning slots differ")
            XCTAssertNil(runA.playerStatuses[.poisoned], "Fire tick \(tick): no poisoned yet")
            XCTAssertNil(runA.playerStatuses[.stunned], "Fire tick \(tick): no stunned yet")
            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Fire tick \(tick): sessionDigest mismatch")
        }

        // Phase 2: Acid for 30 ticks (ticks 30-59) — no more fire
        for tick in 0..<30 {
            try runA.paint(.acid, at: acidCell)
            try runB.paint(.acid, at: acidCell)

            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Acid tick \(tick): position diverged")

            // Burning counts down (no refresh), poisoned refreshed to 240 then counted to 239
            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Acid tick \(tick): burning slots differ")
            XCTAssertEqual(runA.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid), "Acid tick \(tick): runA poisoned")
            XCTAssertEqual(runB.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid), "Acid tick \(tick): runB poisoned")
            XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Acid tick \(tick): poisoned slots differ")
            XCTAssertNil(runA.playerStatuses[.stunned], "Acid tick \(tick): no stunned yet")

            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Acid tick \(tick): sessionDigest mismatch")
        }

        // Phase 3: Explosion (at tick 60)
        let blastEvent = blast(at: bodyCell, radius: 3)
        runA.testInjectDamage(projectilePaths: [], explosions: [blastEvent])
        runB.testInjectDamage(projectilePaths: [], explosions: [blastEvent])

        runA.advanceCreatures()
        runB.advanceCreatures()

        // Check state immediately after explosion processing (before first advance of phase 3)
        XCTAssertEqual(runA.character.position, runB.character.position, "Explosion tick 0: position diverged")
        XCTAssertEqual(runA.playerStatuses[.stunned], effect(.stunned, 60, 0, .explosion), "Explosion tick 0: runA stunned")
        XCTAssertEqual(runB.playerStatuses[.stunned], effect(.stunned, 60, 0, .explosion), "Explosion tick 0: runB stunned")
        XCTAssertEqual(runA.playerStatuses[.stunned], runB.playerStatuses[.stunned], "Explosion tick 0: stunned slots differ")
        XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Explosion tick 0: burning slots differ")
        XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Explosion tick 0: poisoned slots differ")
        XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Explosion tick 0: sessionDigest mismatch")

        // Continue for remaining 60 ticks (ticks 61-120, total 120)
        for tick in 1..<61 {
            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Mixed tail tick \(tick): position diverged")

            // All three statuses count down independently; verify exact values and runs match
            let expectedBurning = runA.playerStatuses[.burning]
            let expectedPoisoned = runA.playerStatuses[.poisoned]
            let expectedStunned = runA.playerStatuses[.stunned]
            XCTAssertEqual(runA.playerStatuses[.burning], expectedBurning, "Mixed tail tick \(tick): runA burning")
            XCTAssertEqual(runB.playerStatuses[.burning], expectedBurning, "Mixed tail tick \(tick): runB burning")
            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Mixed tail tick \(tick): burning slots differ")
            XCTAssertEqual(runA.playerStatuses[.poisoned], expectedPoisoned, "Mixed tail tick \(tick): runA poisoned")
            XCTAssertEqual(runB.playerStatuses[.poisoned], expectedPoisoned, "Mixed tail tick \(tick): runB poisoned")
            XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Mixed tail tick \(tick): poisoned slots differ")
            XCTAssertEqual(runA.playerStatuses[.stunned], expectedStunned, "Mixed tail tick \(tick): runA stunned")
            XCTAssertEqual(runB.playerStatuses[.stunned], expectedStunned, "Mixed tail tick \(tick): runB stunned")
            XCTAssertEqual(runA.playerStatuses[.stunned], runB.playerStatuses[.stunned], "Mixed tail tick \(tick): stunned slots differ")

            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Mixed tail tick \(tick): sessionDigest mismatch")
        }

        // Final tick 120: stun should expire, all statuses verified
        try advance(&runA)
        try advance(&runB)

        XCTAssertEqual(runA.character.position, runB.character.position, "Final tick 120: position diverged")
        XCTAssertNil(runA.playerStatuses[.stunned], "Final tick 120: stun should expire")
        XCTAssertNil(runB.playerStatuses[.stunned], "Final tick 120: stun should expire")
        XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Final tick 120: burning slots differ")
        XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Final tick 120: poisoned slots differ")
        XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Final tick 120: sessionDigest mismatch")
    }
}