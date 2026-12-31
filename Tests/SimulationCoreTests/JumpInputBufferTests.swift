import XCTest
@testable import SimulationCore

final class JumpInputBufferTests: XCTestCase {
    // MARK: - JumpInputBuffer

    func testPressStaysAvailableForWindowTicksThenExpires() {
        var buffer = JumpInputBuffer()
        XCTAssertTrue(buffer.isEmpty)
        buffer.record(true)
        XCTAssertFalse(buffer.isEmpty)
        for _ in 1..<JumpInputBuffer.windowTicks {
            buffer.record(false)
            XCTAssertFalse(buffer.isEmpty)
        }
        buffer.record(false)
        XCTAssertTrue(buffer.isEmpty)
        XCTAssertFalse(buffer.consumeOldest())
    }

    func testConsumeOldestUsesOldestPressAndEmptyBufferReturnsFalse() {
        var buffer = JumpInputBuffer()
        XCTAssertFalse(buffer.consumeOldest())
        buffer.record(true)
        buffer.record(false)
        buffer.record(true)
        XCTAssertTrue(buffer.consumeOldest())
        // The first press would now be five ticks old and gone; the second one
        // is three ticks old. Only the oldest press was consumed.
        for _ in 0..<3 { buffer.record(false) }
        XCTAssertFalse(buffer.isEmpty)
        XCTAssertTrue(buffer.consumeOldest())
        XCTAssertFalse(buffer.consumeOldest())
        XCTAssertTrue(buffer.isEmpty)
    }

    func testClearDropsEveryPress() {
        var buffer = JumpInputBuffer()
        buffer.record(true)
        buffer.record(true)
        XCTAssertFalse(buffer.isEmpty)
        buffer.clear()
        XCTAssertTrue(buffer.isEmpty)
        XCTAssertFalse(buffer.consumeOldest())
    }

    // MARK: - FixtureCharacter

    private func world(ceilingY: Int? = nil) throws -> SimulationSnapshot {
        var simulation = Simulation(seed: 42)
        for x in -30...30 {
            try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: -2), material: .solid))
        }
        if let ceilingY {
            for x in -3...(FixtureCharacter.width - 2) {
                try simulation.enqueue(.init(tick: 1, position: .init(x: x, y: ceilingY), material: .solid))
            }
        }
        try simulation.advance(activeChunks: ChunkRegion(x: 100...100, y: 100...100))
        return simulation.snapshot
    }

    /// What a run of one character showed, tick by tick.
    private struct Trace {
        /// Ticks on which the character left the ground upward: it ended the tick before
        /// grounded, and y rose during this tick.
        var jumpTicks: [Int] = []
        /// Ticks on which `landedThisTick` was set.
        var landTicks: [Int] = []
        var bufferWasEmpty: [Bool] = []
        var positions: [CellPosition] = []
        var character = FixtureCharacter()
    }

    private func run(
        _ snapshot: SimulationSnapshot, presses: Set<Int> = [], ticks: Int, heldJump: Bool = false,
        energy: Int? = nil
    ) throws -> Trace {
        var trace = Trace()
        if let energy { trace.character.levitationEnergy = energy }
        var wasGrounded = false
        for tick in 0..<ticks {
            let before = trace.character.position.y
            try trace.character.advance(
                snapshot: snapshot, horizontal: 0, jump: presses.contains(tick), heldJump: heldJump)
            let rose = trace.character.position.y > before
            if rose && wasGrounded { trace.jumpTicks.append(tick) }
            if trace.character.landedThisTick { trace.landTicks.append(tick) }
            trace.bufferWasEmpty.append(trace.character.jumpBuffer.isEmpty)
            trace.positions.append(trace.character.position)
            wasGrounded = trace.character.grounded
        }
        return trace
    }

    /// E: the first tick whose jump check sees the character grounded, measured
    /// on a run without presses. A fall below `PlayerVitals.safeFallCells` keeps it
    /// a plain landing.
    private func firstGroundedTick(_ snapshot: SimulationSnapshot) throws -> Int {
        let control = try run(snapshot, ticks: 40)
        let landing = try XCTUnwrap(control.landTicks.first)
        XCTAssertLessThan(FixtureCharacter().position.y - control.character.position.y, PlayerVitals.safeFallCells)
        XCTAssertTrue(control.jumpTicks.isEmpty)
        let firstGrounded = landing + 1
        // Presses at E-5 and earlier are airborne ticks, so the window edge is real.
        XCTAssertGreaterThan(firstGrounded, JumpInputBuffer.windowTicks)
        return firstGrounded
    }

    func testPressAtEMinus0Through4JumpsAtE() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        for age in 0...(JumpInputBuffer.windowTicks - 1) {
            let trace = try run(snapshot, presses: [firstGrounded - age], ticks: firstGrounded + 60)
            XCTAssertEqual(trace.jumpTicks, [firstGrounded], "press \(age) ticks before E")
        }
    }

    func testPressAtEMinus5DoesNotJump() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        let trace = try run(snapshot, presses: [firstGrounded - JumpInputBuffer.windowTicks], ticks: firstGrounded + 60)
        XCTAssertEqual(trace.jumpTicks, [])
    }

    func testGroundedPressJumpsSameTickAndLeavesBufferEmpty() throws {
        let snapshot = try world()
        var character = FixtureCharacter()
        for _ in 0..<40 { try character.advance(snapshot: snapshot, horizontal: 0, jump: false) }
        XCTAssertTrue(character.grounded)
        let groundY = character.position.y
        try character.advance(snapshot: snapshot, horizontal: 0, jump: true)
        XCTAssertGreaterThan(character.position.y, groundY)
        XCTAssertEqual(character.verticalVelocity, 12)
        XCTAssertTrue(character.jumpBuffer.isEmpty)
    }

    func testOnePressGivesOneJump() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        let trace = try run(snapshot, presses: [firstGrounded - 2], ticks: firstGrounded + 60)
        XCTAssertEqual(trace.jumpTicks, [firstGrounded])
        XCTAssertFalse(trace.bufferWasEmpty[firstGrounded - 1])
        XCTAssertTrue(trace.bufferWasEmpty[firstGrounded])
        XCTAssertEqual(trace.bufferWasEmpty.last, true)
    }

    // A low ceiling cuts the first jump short, so the character relands a few
    // ticks later and its next grounded jump check is the last tick a press made
    // on E is still available. The oldest buffered press fires first: presses at
    // E-4 and E give one jump at E (the E-4 press) and one on the reland (the E
    // press). Consuming the newest first would spend the E press at E, leave the
    // E-4 press to expire, and give one jump.
    func testOldestPressFiresFirstAcrossCeilingBonk() throws {
        let snapshot = try world(ceilingY: FixtureCharacter.height)
        let firstGrounded = try firstGroundedTick(snapshot)
        let ticks = firstGrounded + 60

        let control = try run(snapshot, presses: [firstGrounded], ticks: ticks)
        XCTAssertEqual(control.jumpTicks, [firstGrounded])
        let reland = try XCTUnwrap(control.landTicks.first { $0 > firstGrounded })
        let relandCheck = reland + 1
        XCTAssertEqual(relandCheck, firstGrounded + JumpInputBuffer.windowTicks - 1)

        let twoPresses = try run(
            snapshot, presses: [firstGrounded - (JumpInputBuffer.windowTicks - 1), firstGrounded], ticks: ticks)
        XCTAssertEqual(twoPresses.jumpTicks, [firstGrounded, relandCheck])

        let earlyPressAlone = try run(
            snapshot, presses: [firstGrounded - (JumpInputBuffer.windowTicks - 1)], ticks: ticks)
        XCTAssertEqual(earlyPressAlone.jumpTicks, [firstGrounded])
    }

    func testExpiredPressGivesNoJump() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        let expired: Set<Int> = [0, firstGrounded - JumpInputBuffer.windowTicks - 1]
        let trace = try run(snapshot, presses: expired, ticks: firstGrounded + 60)
        XCTAssertEqual(trace.jumpTicks, [])
        XCTAssertTrue(trace.bufferWasEmpty[firstGrounded])
    }

    func testHeldJumpAloneNeverWritesBuffer() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        // No levitation energy: holding jump in the air changes nothing but the flag.
        let trace = try run(snapshot, ticks: firstGrounded + 20, heldJump: true, energy: 0)
        XCTAssertEqual(trace.landTicks.first, firstGrounded - 1)
        XCTAssertTrue(trace.bufferWasEmpty.allSatisfy { $0 })
        XCTAssertEqual(trace.jumpTicks, [])
        XCTAssertTrue(trace.character.grounded)
    }

    // The grounded check runs before the press is consumed: an airborne tick
    // leaves a press made in the air in the buffer, the character keeps falling,
    // and the same press jumps on the first grounded tick.
    func testAirbornePressSurvivesAirborneTickInsideWindowAndJumpsAtE() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        let pressTick = firstGrounded - 3
        var character = FixtureCharacter()
        for tick in 0..<firstGrounded {
            let before = character.position.y
            try character.advance(snapshot: snapshot, horizontal: 0, jump: tick == pressTick)
            if tick >= pressTick {
                XCTAssertFalse(character.jumpBuffer.isEmpty, "tick \(tick): the press waits for the ground")
            }
            if tick > pressTick {
                XCTAssertLessThan(character.position.y, before, "tick \(tick): still falling")
            }
            if tick > pressTick && tick < firstGrounded - 1 {
                XCTAssertFalse(character.grounded, "tick \(tick): airborne, so the press is not consumed")
            }
        }
        let landedHeight = character.position.y
        try character.advance(snapshot: snapshot, horizontal: 0, jump: false)
        XCTAssertGreaterThan(character.position.y, landedHeight, "jumps at E")
        XCTAssertEqual(character.verticalVelocity, 12)
        XCTAssertTrue(character.jumpBuffer.isEmpty)
    }

    func testFiveFalseTicksThenLandingDoesNotJump() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        let pressTick = firstGrounded - JumpInputBuffer.windowTicks
        let trace = try run(snapshot, presses: [pressTick], ticks: firstGrounded + 60)
        XCTAssertFalse(trace.bufferWasEmpty[firstGrounded - 1])
        XCTAssertTrue(trace.bufferWasEmpty[firstGrounded])
        XCTAssertEqual(trace.jumpTicks, [])
        XCTAssertTrue(trace.character.grounded)
    }

    func testBufferIsPartOfEquality() throws {
        let snapshot = try world()
        var pressed = FixtureCharacter()
        var unpressed = FixtureCharacter()
        try pressed.advance(snapshot: snapshot, horizontal: 0, jump: true)
        try unpressed.advance(snapshot: snapshot, horizontal: 0, jump: false)
        XCTAssertFalse(pressed.jumpBuffer.isEmpty)
        XCTAssertNotEqual(pressed, unpressed)
        pressed.clearJumpBuffer()
        XCTAssertTrue(pressed.jumpBuffer.isEmpty)
        XCTAssertEqual(pressed, unpressed)
    }

    func testIdenticalInputsGiveIdenticalCharacters() throws {
        let snapshot = try world()
        let firstGrounded = try firstGroundedTick(snapshot)
        let ticks = firstGrounded + 60
        let presses: Set<Int> = [1, firstGrounded - 4]
        let first = try run(snapshot, presses: presses, ticks: ticks)
        let second = try run(snapshot, presses: presses, ticks: ticks)
        XCTAssertEqual(first.character, second.character)
        XCTAssertEqual(first.positions, second.positions)

        // A press that expires before E leaves the trajectory alone; one that is
        // still buffered at E changes it.
        let none = try run(snapshot, ticks: ticks)
        let expired = try run(snapshot, presses: [firstGrounded - JumpInputBuffer.windowTicks], ticks: ticks)
        let buffered = try run(snapshot, presses: [firstGrounded - 4], ticks: ticks)
        XCTAssertEqual(none.positions, expired.positions)
        XCTAssertNotEqual(none.positions, buffered.positions)
    }
}
