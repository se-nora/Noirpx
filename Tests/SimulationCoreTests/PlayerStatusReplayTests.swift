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
    /// Static acid cells refresh poisoned to 239 each tick (applied at 240, counted down in same tick).
    func testAcidPoisonedDeterministic() throws {
        var runA = try makeSlot([.acid, .acid])
        var runB = try makeSlot([.acid, .acid])

        for tick in 0..<100 {
            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Tick \(tick): position diverged")

            // Static acid at feet refreshes poisoned to 239 each tick
            let expectedPoisoned = effect(.poisoned, 239, 3, .materialAcid)
            XCTAssertEqual(runA.playerStatuses[.poisoned], expectedPoisoned, "Tick \(tick): runA poisoned")
            XCTAssertEqual(runB.playerStatuses[.poisoned], expectedPoisoned, "Tick \(tick): runB poisoned")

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

        // At start: stun = 60 (potency 0), then each advance counts down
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

        let center = CellPosition(x: bodyCell.x, y: bodyCell.y)
        let acidCell = CellPosition(x: bodyCell.x, y: spawn.y)

        // Phase 1: 30 ticks of fire at body cell
        for tick in 0..<30 {
            try runA.paint(.fire, at: bodyCell)
            try runB.paint(.fire, at: bodyCell)
            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Fire phase tick \(tick): position diverged")
            XCTAssertEqual(runA.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Fire phase tick \(tick): burning")
            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Fire phase tick \(tick): burning slots differ")
            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Fire phase tick \(tick): sessionDigest mismatch")
        }
        // After fire phase: burning = 179 (refreshed each tick)

        // Phase 2: 30 ticks of acid at feet (no fire refresh)
        for tick in 0..<30 {
            try runA.paint(.acid, at: acidCell)
            try runB.paint(.acid, at: acidCell)
            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Acid phase tick \(tick): position diverged")
            // Burning holds at 179 (no fire paint), poisoned refreshed to 239 each tick
            XCTAssertEqual(runA.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Acid phase tick \(tick): burning")
            XCTAssertEqual(runA.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid), "Acid phase tick \(tick): poisoned")
            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Acid phase tick \(tick): burning slots differ")
            XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Acid phase tick \(tick): poisoned slots differ")
            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Acid phase tick \(tick): sessionDigest mismatch")
        }
        // After acid phase: burning = 179, poisoned = 239

        // Phase 3: explosion - inject then advanceCreatures to apply stun
        let blastEvent = blast(at: center, radius: 3)
        runA.testInjectDamage(projectilePaths: [], explosions: [blastEvent])
        runB.testInjectDamage(projectilePaths: [], explosions: [blastEvent])
        runA.advanceCreatures()
        runB.advanceCreatures()

        // Clear acid cell so Phase 4 poisoned counts down without further refresh
        // Note: character feet remain on this cell for one more advance() call,
        // so poisoned refreshes once more on the first tail tick, then counts down.
        try runA.paint(.blood, at: acidCell)
        try runB.paint(.blood, at: acidCell)

        XCTAssertEqual(runA.character.position, runB.character.position, "Explosion tick 0: position diverged")
        // advanceCreatures applies stun but does NOT count down other statuses
        // burning: 179 (unchanged), poisoned: 239 (unchanged), stunned: 60 (potency 0)
        XCTAssertEqual(runA.playerStatuses[.burning], effect(.burning, 179, 5, .materialFire), "Explosion tick 0: burning")
        XCTAssertEqual(runA.playerStatuses[.poisoned], effect(.poisoned, 239, 3, .materialAcid), "Explosion tick 0: poisoned")
        XCTAssertEqual(runA.playerStatuses[.stunned], effect(.stunned, 60, 0, .explosion), "Explosion tick 0: stunned")
        XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Explosion tick 0: burning slots differ")
        XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Explosion tick 0: poisoned slots differ")
        XCTAssertEqual(runA.playerStatuses[.stunned], runB.playerStatuses[.stunned], "Explosion tick 0: stunned slots differ")
        XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Explosion tick 0: sessionDigest mismatch")

        // Phase 4: 60 ticks with no input — verify exact status values and cross-run equality
        // At start of Phase 4: burning=179, poisoned=239, stunned=60
        // Tick 1: character still on acid cell (now blood) → poisoned refreshes to 239, burning→178, stunned→59
        // Tick 2-60: all three count down by 1 each tick
        for tick in 1..<61 {
            try advance(&runA)
            try advance(&runB)

            XCTAssertEqual(runA.character.position, runB.character.position, "Mixed tail tick \(tick): position diverged")

            // After `tick` advances from start of Phase 4:
            // burning: 179 - tick
            // poisoned: 239 on tick 1 (refreshed), then 239 - (tick - 1) for tick >= 2
            // stunned: 60 - tick
            let expectedBurning = effect(.burning, 179 - tick, 5, .materialFire)
            let expectedPoisoned: StatusEffect
            if tick == 1 {
                expectedPoisoned = effect(.poisoned, 239, 3, .materialAcid) // refreshed on first tail tick
            } else {
                expectedPoisoned = effect(.poisoned, 239 - (tick - 1), 3, .materialAcid)
            }
            let expectedStunned: StatusEffect?
            if 60 - tick > 0 {
                expectedStunned = effect(.stunned, 60 - tick, 0, .explosion)
            } else {
                expectedStunned = nil
            }

            XCTAssertEqual(runA.playerStatuses[.burning], expectedBurning, "Mixed tail tick \(tick): burning")
            XCTAssertEqual(runA.playerStatuses[.poisoned], expectedPoisoned, "Mixed tail tick \(tick): poisoned")
            XCTAssertEqual(runA.playerStatuses[.stunned], expectedStunned, "Mixed tail tick \(tick): stunned")

            XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Mixed tail tick \(tick): burning slots differ")
            XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Mixed tail tick \(tick): poisoned slots differ")
            XCTAssertEqual(runA.playerStatuses[.stunned], runB.playerStatuses[.stunned], "Mixed tail tick \(tick): stunned slots differ")
            XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Mixed tail tick \(tick): sessionDigest mismatch")
        }

        // Final: verify all statuses at expected values, and sessionDigest matches
        // After 60 tail advances: burning=119, poisoned=180 (239 - 59), stunned=0 (nil)
        XCTAssertEqual(runA.character.position, runB.character.position, "Final: position diverged")
        XCTAssertEqual(runA.playerStatuses[.burning], effect(.burning, 119, 5, .materialFire), "Final: burning")
        XCTAssertEqual(runA.playerStatuses[.poisoned], effect(.poisoned, 180, 3, .materialAcid), "Final: poisoned")
        XCTAssertNil(runA.playerStatuses[.stunned], "Final: stun should expire")
        XCTAssertNil(runB.playerStatuses[.stunned], "Final: stun should expire")
        XCTAssertEqual(runA.playerStatuses[.burning], runB.playerStatuses[.burning], "Final: burning slots differ")
        XCTAssertEqual(runA.playerStatuses[.poisoned], runB.playerStatuses[.poisoned], "Final: poisoned slots differ")
        XCTAssertEqual(runA.sessionDigest, runB.sessionDigest, "Final: sessionDigest mismatch")
    }
}
