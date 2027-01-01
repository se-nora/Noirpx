/// Unit tests for levitation energy mechanics (drain, recharge, determinism, ceiling).
@testable import SimulationCore
import XCTest

final class LevitationTests: XCTestCase {
    private func emptySnapshot() throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 42)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        return simulation.snapshot
    }

    // MARK: - Drain

    func testEnergyDrainsWhileHeldJumpAirborne() throws {
        let snapshot = try emptySnapshot()
        // Start airborne at y=1 (floor at y=-2, so below is empty at y=0)
        var character = FixtureCharacter(position: CellPosition(x: 0, y: 1))
        XCTAssertFalse(character.grounded, "Character at y=1 should be airborne above floor at y=-2")

        // Full energy, hold jump
        for (index, velocity) in [2, 4, 6, 6, 6].enumerated() {
            let tick = index + 1
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            XCTAssertEqual(character.levitationEnergy, FixtureCharacter.maxLevitationEnergy - tick, "Tick \(tick): energy should drain 1/tick")
            // -1 gravity, +3 impulse, capped at 6.
            XCTAssertEqual(character.verticalVelocity, velocity, "Tick \(tick): verticalVelocity should be \(velocity)")
        }
    }

    func testEnergyDrainsToZeroThenFalls() throws {
        let snapshot = try emptySnapshot()
        var character = FixtureCharacter(position: CellPosition(x: 0, y: 1))
        // Drain to zero
        for _ in 1...FixtureCharacter.maxLevitationEnergy {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        }
        XCTAssertEqual(character.levitationEnergy, 0)
        XCTAssertEqual(character.verticalVelocity, FixtureCharacter.levitationClimbCap)
        // Next tick: no levitation (energy=0), gravity applies.
        // From climb cap 6, gravity alone takes one quarter-cell/tick off:
        // 5, 4, 3, 2, 1, 0, then -1 (falling).
        for velocity in [5, 4, 3, 2, 1, 0, -1] {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            XCTAssertEqual(character.verticalVelocity, velocity, "After depletion, velocity decelerates to \(velocity)")
        }
    }

    // MARK: - Recharge

    func testEnergyRechargesWhileGrounded() throws {
        let snapshot = try emptySnapshot()
        var character = try landed(in: snapshot)
        character.levitationEnergy = 0

        for tick in 1...10 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: false)
            let expected = min(tick * 2, FixtureCharacter.maxLevitationEnergy)
            XCTAssertEqual(character.levitationEnergy, expected, "Tick \(tick): recharge 2/tick, capped at max")
        }
    }

    func testEnergyRechargeCapsAtMax() throws {
        let snapshot = try emptySnapshot()
        var character = try landed(in: snapshot)
        character.levitationEnergy = FixtureCharacter.maxLevitationEnergy - 1

        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: false)
        XCTAssertEqual(character.levitationEnergy, FixtureCharacter.maxLevitationEnergy, "Recharge should cap at max")

        // Another tick should stay at max
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: false)
        XCTAssertEqual(character.levitationEnergy, FixtureCharacter.maxLevitationEnergy)
    }

    // MARK: - Zero energy

    func testZeroEnergyProducesNoForce() throws {
        let snapshot = try emptySnapshot()
        // Airborne, energy = 0, heldJump = true
        var withHeld = FixtureCharacter(position: CellPosition(x: 0, y: 1))
        withHeld.levitationEnergy = 0
        try withHeld.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)

        // Airborne, energy = 0, heldJump = false (control)
        var withoutHeld = FixtureCharacter(position: CellPosition(x: 0, y: 1))
        withoutHeld.levitationEnergy = 0
        try withoutHeld.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: false)

        XCTAssertEqual(withHeld.verticalVelocity, withoutHeld.verticalVelocity, "Zero energy + heldJump produces no upward force")
        XCTAssertEqual(withHeld.position, withoutHeld.position)
    }

    // MARK: - Ceiling

    func testCeilingCollisionClampsVelocity() throws {
        let ceilingY = FixtureCharacter.height + 3
        let ceiling = (0..<FixtureCharacter.width).map { (CellPosition(x: $0 - 2, y: ceilingY), Material.solid) }
        var simulation = Simulation(seed: 42)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        for (pos, mat) in ceiling {
            try simulation.enqueue(.init(tick: 1, position: pos, material: mat))
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        let snapshot = simulation.snapshot

        // Landed, then jump + heldJump to rise into ceiling
        var character = try landed(in: snapshot)
        try character.advance(snapshot: snapshot, horizontal: 0, jump: true, heldJump: true) // initial jump impulse
        // Rise with heldJump
        while character.position.y < 10 && character.verticalVelocity > 0 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        }
        // Now at or near ceiling. The tick that hit ceiling clamped verticalVelocity to 0.
        // Her top row stops one below the ceiling, at body row 3.
        // When vertical integration tries to move into the ceiling, blocked(dx:0,dy:+1) clamps verticalVelocity ≤ 0.
        XCTAssertLessThanOrEqual(character.verticalVelocity, 0, "Ceiling collision clamps verticalVelocity ≤ 0")
        // After hitting the ceiling, heldJump keeps levitation engaged at velocity ≤ climbCap:
        // gravity pushes velocity to -1 (≤ cap), levitation re-engages and drains energy.
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        // Energy continues draining while heldJump && !grounded (ceiling-hug drain).
        XCTAssertLessThan(character.levitationEnergy, FixtureCharacter.maxLevitationEnergy)
    }

    // MARK: - Determinism

    func testDeterministicReplaySameSeed() throws {
        let snapshot = try emptySnapshot()
        var c1 = FixtureCharacter(position: CellPosition(x: 0, y: 1))
        var c2 = FixtureCharacter(position: CellPosition(x: 0, y: 1))

        // Same heldJump sequence
        let sequence: [Bool] = [true, true, false, true, true, true, false, false, true, true]
        for held in sequence {
            try c1.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: held)
            try c2.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: held)
            XCTAssertEqual(c1.position, c2.position, "Position diverged")
            XCTAssertEqual(c1.levitationEnergy, c2.levitationEnergy, "Energy diverged")
            XCTAssertEqual(c1.verticalVelocity, c2.verticalVelocity, "Velocity diverged")
        }
    }

    // MARK: - Jump press then hold

    func testJumpPressThenHoldTransitions() throws {
        let snapshot = try emptySnapshot()
        var character = try landed(in: snapshot)

        // Grounded: jump press (one-shot)
        try character.advance(snapshot: snapshot, horizontal: 0, jump: true, heldJump: false)
        XCTAssertEqual(character.verticalVelocity, 12, "Jump press gives impulse 12")
        XCTAssertFalse(character.grounded)

        let energyAfterJump = character.levitationEnergy

        // Ticks 2-6: heldJump = true, velocity > climbCap (6), so no levitation.
        // Gravity reduces velocity from 12 → 11 → 10 → 9 → 8 → 7.
        // Energy should NOT drain during these ticks (velocity > climbCap).
        for tick in 2...6 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            let expectedVelocity = 13 - tick  // tick 2→11, tick 3→10, ..., tick 6→7
            XCTAssertEqual(character.verticalVelocity, expectedVelocity,
                           "Tick \(tick): gravity reduces velocity to \(expectedVelocity), no levitation")
            XCTAssertEqual(character.levitationEnergy, energyAfterJump,
                           "Tick \(tick): no energy drain while velocity > climbCap")
        }

        // Tick 7: gravity max(7-1, -12) = 6. Velocity == climbCap → levitation engages.
        // Drain 1 energy, cap velocity at 6.
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        XCTAssertEqual(character.verticalVelocity, FixtureCharacter.levitationClimbCap,
                       "Tick 7: velocity == climbCap, levitation engages, capped at 6")
        XCTAssertEqual(character.levitationEnergy, energyAfterJump - 1,
                       "Tick 7: energy drained 1 (first levitation tick)")

        // Tick 8: gravity max(6-1, -12) = 5. Velocity < climbCap → levitation continues.
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        XCTAssertEqual(character.verticalVelocity, FixtureCharacter.levitationClimbCap,
                       "Tick 8: velocity capped at climbCap (6)")
        XCTAssertEqual(character.levitationEnergy, energyAfterJump - 2,
                       "Tick 8: energy drained 1 again")
    }

    // MARK: - Velocity above climb cap boundary

    func testVelocityAboveClimbCapNoDrain() throws {
        let snapshot = try emptySnapshot()
        var character = try landed(in: snapshot)

        // Jump to get airborne with velocity 12
        try character.advance(snapshot: snapshot, horizontal: 0, jump: true, heldJump: false)
        let energyAfterJump = character.levitationEnergy

        // Tick 2: velocity = 11 (after gravity), heldJump = true
        // Since 11 > climbCap (6), no levitation should engage.
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        XCTAssertEqual(character.verticalVelocity, 11, "Velocity 11 > climbCap, gravity applies")
        XCTAssertEqual(character.levitationEnergy, energyAfterJump,
                       "No drain when velocity > climbCap")

        // Ticks 3-6: gravity reduces velocity 10 → 7, still > climbCap
        for _ in 3...6 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        }
        XCTAssertEqual(character.verticalVelocity, 7, "Velocity 7 > climbCap, no levitation")
        XCTAssertEqual(character.levitationEnergy, energyAfterJump,
                       "No drain when velocity == cap+1")

        // Tick 7: velocity = 6 (after gravity), == climbCap → levitation engages
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        XCTAssertEqual(character.verticalVelocity, FixtureCharacter.levitationClimbCap,
                       "Velocity == climbCap, levitation engages, capped at 6")
        XCTAssertEqual(character.levitationEnergy, energyAfterJump - 1,
                       "Energy drains 1 when velocity <= climbCap")
    }

    // MARK: - Altitude budget

    func testAltitudeBudgetFromGround() throws {
        let snapshot = try emptySnapshot()
        var character = try landed(in: snapshot)
        let startY = character.position.y

        // Tick 1: jump press (impulse 12, rises ~3 cells) while holding.
        try character.advance(snapshot: snapshot, horizontal: 0, jump: true, heldJump: true)
        // Ticks 2-6: gravity-only, velocity 11 → 7 (5 ticks, velocity > climbCap, no levitation drain).
        for _ in 2...6 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        }
        // Ticks 7..max: post-gravity velocity ≤ climbCap → levitation engages, drains 1/tick.
        for _ in 7...FixtureCharacter.maxLevitationEnergy {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
        }

        let risen = character.position.y - startY
        // 180 - 7 + 1 = 174 levitating ticks drain 174 energy → 180 - 174 = 6 left.
        XCTAssertEqual(character.levitationEnergy, 6, "174 levitating ticks drain 174 energy")
        // Jump arc 12 + 45 quarter-cells (ticks 1-6) + 174 ticks at 6 = 1101 → 275 cells.
        XCTAssertEqual(risen, 275, "Expected 275 cells of climb, got \(risen)")
    }

    // MARK: - Climb speed

    func testSustainedClimbIsOneAndAHalfCellsPerTick() throws {
        let snapshot = try emptySnapshot()
        var character = airborne(y: 1, velocity: FixtureCharacter.levitationClimbCap)
        let startY = character.position.y

        var rises: [Int] = []
        for _ in 1...8 {
            let before = character.position.y
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            XCTAssertEqual(character.verticalVelocity, 6)
            rises.append(character.position.y - before)
        }
        XCTAssertEqual(character.position.y - startY, 12, "12 cells in 8 ticks = 1.5 cells/tick")
        XCTAssertEqual(rises, [1, 2, 1, 2, 1, 2, 1, 2])
    }

    func testHoverReachesFullClimbSpeedWithinTenTicks() throws {
        let snapshot = try emptySnapshot()
        var character = airborne(y: 1, velocity: 0)

        var reached: Int?
        for tick in 1...10 where reached == nil {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            if character.verticalVelocity == FixtureCharacter.levitationClimbCap { reached = tick }
        }
        XCTAssertEqual(reached, 3)
    }

    func testFullTankClimbsAtLeast225Cells() throws {
        let snapshot = try emptySnapshot()
        var character = airborne(y: 1, velocity: 0)
        let startY = character.position.y

        var ticks = 0
        while character.levitationEnergy > 0 && ticks < 2 * FixtureCharacter.maxLevitationEnergy {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            ticks += 1
        }
        XCTAssertEqual(ticks, 180, "energy hits 0 on tick 180")
        XCTAssertGreaterThanOrEqual(character.position.y - startY, 225)
        XCTAssertEqual(character.position.y - startY, 268)
    }

    func testBrakingFromTerminalReachesSafeSpeedInUnderSevenTicksThenClimbs() throws {
        let snapshot = try emptySnapshot()
        var character = airborne(y: 300, velocity: -12)

        var brakingTicks = 0
        while character.verticalVelocity < -FixtureCharacter.safeLandingSpeed && brakingTicks < 7 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            brakingTicks += 1
        }
        XCTAssertLessThan(brakingTicks, 7)
        XCTAssertEqual(brakingTicks, 4)

        var heights = [character.position.y]
        for _ in 1...6 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
            heights.append(character.position.y)
        }
        XCTAssertGreaterThan(character.verticalVelocity, 0)
        let lastThree = Array(heights.suffix(3))
        XCTAssertLessThan(lastThree[0], lastThree[1])
        XCTAssertLessThan(lastThree[1], lastThree[2])
    }

    func testFullSpeedClimbStopsDirectlyBelowOneCellCeiling() throws {
        // From a hover, six ticks rise 0, 1, 2, 1, 2, 1 cells and the seventh
        // moves 2: a gap of 7 blocks its first cell, a gap of 8 its second.
        for gap in [7, 8] {
            let startY = 1
            let ceilingY = startY + FixtureCharacter.height + gap
            var simulation = Simulation(seed: 42)
            for x in -30...30 {
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: ceilingY), material: .solid))
            }
            try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
            let snapshot = simulation.snapshot
            var character = airborne(y: startY, velocity: 0)

            for tick in 1...20 {
                try character.advance(snapshot: snapshot, horizontal: 0, jump: false, heldJump: true)
                let top = character.position.y + FixtureCharacter.height - 1
                XCTAssertLessThan(top, ceilingY, "gap \(gap), tick \(tick)")
                if tick == 6 {
                    XCTAssertEqual(character.verticalVelocity, FixtureCharacter.levitationClimbCap, "gap \(gap)")
                }
                if tick == 7 {
                    XCTAssertEqual(top, ceilingY - 1, "gap \(gap)")
                    XCTAssertEqual(character.verticalVelocity, 0, "gap \(gap)")
                }
            }
        }
    }

    func testHoldingJumpAtFullClimbSpeedPastLedgeTopDoesNotLand() throws {
        // A ledge filling x >= 5, flush with the body's right side. From x = 0
        // the climb reaches y = ledgeTop + 1 after seven ticks, so the eighth
        // tick's sideways move puts the body exactly on the ledge.
        let ledgeTop = 10
        var simulation = Simulation(seed: 42)
        for x in FixtureCharacter.width...30 {
            for y in -2...ledgeTop {
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: y), material: .solid))
            }
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        let snapshot = simulation.snapshot
        var character = airborne(y: 1, velocity: FixtureCharacter.levitationClimbCap)

        var movedOntoSurface = false
        for tick in 1...20 {
            let before = character.position
            try character.advance(snapshot: snapshot, horizontal: 1, jump: false, heldJump: true)
            if before.y == ledgeTop + 1 && character.position.x > before.x { movedOntoSurface = true }
            XCTAssertFalse(character.grounded, "tick \(tick)")
            XCTAssertFalse(character.landedThisTick, "tick \(tick)")
            XCTAssertGreaterThan(character.position.y, before.y, "tick \(tick)")
        }
        XCTAssertTrue(movedOntoSurface, "the sideways move reached the ledge exactly at its surface")
        XCTAssertGreaterThanOrEqual(character.position.x, FixtureCharacter.width, "the whole body is over the ledge")
        XCTAssertGreaterThan(character.position.y, ledgeTop + 1)
    }

    func testJumpPressTickWithHeldJumpGivesNormalJumpAndKeepsEnergy() throws {
        let snapshot = try emptySnapshot()
        var character = try landed(in: snapshot)
        character.levitationEnergy = 100

        try character.advance(snapshot: snapshot, horizontal: 0, jump: true, heldJump: true)
        XCTAssertEqual(character.verticalVelocity, 12)
        XCTAssertEqual(character.levitationEnergy, 100)
        XCTAssertFalse(character.grounded)
    }

    // MARK: - Helper

    private func airborne(y: Int, velocity: Int) -> FixtureCharacter {
        FixtureCharacter(position: CellPosition(x: 0, y: y), grounded: false,
                         verticalVelocity: velocity, verticalRemainder: 0)
    }

    private func landed(in snapshot: SimulationSnapshot) throws -> FixtureCharacter {
        var character = FixtureCharacter()
        for _ in 0..<40 {
            try character.advance(snapshot: snapshot, horizontal: 0, jump: false)
        }
        XCTAssertEqual(character.position.y, -1)
        XCTAssertTrue(character.grounded)
        return character
    }
}