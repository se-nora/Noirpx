/// Tests for `CharacterInput`: the horizontal clamp, and that
/// `CaveRun.advance(input:)` and the `advance(horizontal:jump:heldJump:)`
/// forwarder produce the same run tick for tick.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CharacterInputTests: XCTestCase {
    func testInit_clampsHorizontalAndKeepsJumpFields() {
        let horizontals = [Int.min, -9, -1, 0, 1, 5, Int.max]
        let expected = [-1, -1, -1, 0, 1, 1, 1]
        for (horizontal, clamped) in zip(horizontals, expected) {
            for jump in [false, true] {
                for heldJump in [false, true] {
                    let input = CharacterInput(horizontal: horizontal, jump: jump, heldJump: heldJump)
                    XCTAssertEqual(input.horizontal, clamped, "horizontal \(horizontal)")
                    XCTAssertEqual(input.jump, jump)
                    XCTAssertEqual(input.heldJump, heldJump)
                }
            }
        }
        XCTAssertEqual(CharacterInput(), CharacterInput(horizontal: 0, jump: false, heldJump: false))
    }

    private struct TickRecord: Equatable {
        let snapshotDigest: UInt64
        let sessionDigest: UInt64
        let character: FixtureCharacter
        let outcome: CaveRun.Outcome

        init(_ run: CaveRun) {
            snapshotDigest = run.simulation.snapshot.digest
            sessionDigest = run.sessionDigest
            character = run.character
            outcome = run.outcome
        }
    }

    func testCaveRunAdvance_inputAndLegacyOverloadMatchTickForTick() throws {
        var runA = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        var runB = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        var recordsA: [TickRecord] = []
        var recordsB: [TickRecord] = []

        func step(_ horizontal: Int, _ jump: Bool, _ heldJump: Bool) throws {
            try runA.advance(horizontal: horizontal, jump: jump, heldJump: heldJump)
            try runB.advance(input: CharacterInput(horizontal: horizontal, jump: jump, heldJump: heldJump))
            recordsA.append(TickRecord(runA))
            recordsB.append(TickRecord(runB))
        }

        // Settle: the spawn is airborne and falls to the ground.
        var settleTicks = 0
        while !runA.character.grounded && settleTicks < 200 {
            try step(0, false, false)
            settleTicks += 1
        }
        XCTAssertLessThan(settleTicks, 200, "settle cap hit")
        XCTAssertTrue(runA.character.grounded)

        // Scripted phase, k counted from 1 after settle.
        let sweep = [-1, 0, 1, 5, -9, Int.max, Int.min]
        var sawEnergyDrop = false
        var sawHorizontalMove = false
        for k in 1...78 {
            let previous = runA.character
            switch k {
            case 1:
                try step(0, true, true)
                XCTAssertFalse(runA.character.grounded, "airborne after the jump press")
            case 2...22:
                try step(0, k == 4, true)
                if runA.character.levitationEnergy < previous.levitationEnergy { sawEnergyDrop = true }
            case 23...38:
                try step(0, false, false)
            default:
                try step(sweep[(k - 39) % sweep.count], k == 48 || k == 63, (49...56).contains(k))
                if runA.character.position.x != previous.position.x { sawHorizontalMove = true }
            }
        }

        XCTAssertTrue(sawEnergyDrop, "held jump drains levitation energy")
        XCTAssertTrue(sawHorizontalMove, "horizontal sweep moves the character")
        XCTAssertEqual(recordsA.count, settleTicks + 78)
        XCTAssertEqual(recordsA, recordsB)
    }
}
