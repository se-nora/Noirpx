import GamePresentation
import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The jump buffer inside runs: `CaveRun` and `StreamedRun` fire a press made
/// up to four ticks before the character is grounded, replay it identically,
/// drop it on a movement-blocking status and on every level or world change,
/// and never write it to a save.
final class CaveRunJumpBufferTests: XCTestCase {
    // MARK: - Subjects

    /// One run of either type, reduced to what the window tests need.
    private struct Subject {
        /// Advances one tick with `jump` and returns the character.
        let step: (Bool) throws -> FixtureCharacter
        /// The run's state digest after the ticks so far.
        let digest: () -> UInt64
        /// The character's y before the first tick.
        let startY: Int
        /// The y of the character standing on the rock below it.
        let restY: Int
    }

    private let streamedSeed = StreamedRunTests.seed
    private let codec = StreamedRunCodec()

    /// An authored run: a floor at y = 4 and the character 15 cells above it.
    private func makeCaveFall() throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<64 { cells[CellPosition(x: x, y: 4)] = .solid }
        return try CaveRun.authored(seed: 7, width: 64, height: 40, cells: cells,
                                    playerPosition: CellPosition(x: 30, y: 20))
    }

    private func caveSubject() throws -> Subject {
        var run = try makeCaveFall()
        return Subject(
            step: { jump in
                try run.advance(horizontal: 0, jump: jump)
                return run.character
            },
            digest: { run.sessionDigest },
            startY: run.character.position.y,
            restY: 5)
    }

    /// Rows between the character's start and the slab of a streamed fall.
    private let slabDepth = 15

    /// A corridor run with a painted shaft under the spawn (empty inside, solid
    /// walls, a solid slab `slabDepth` rows down), no creatures. The character
    /// falls 14 cells onto the slab: well under `PlayerVitals.safeFallCells`.
    private func makeStreamedFall(camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: streamedSeed, start: .corridor(depth: 1_000)) { camera.residency(focus: $0) }
        run.testDisableCreatures()
        let slabY = run.spawn.y - slabDepth
        let left = run.spawn.x - 3
        let right = run.spawn.x + FixtureCharacter.width + 2
        for y in slabY..<run.spawn.y {
            for x in left...right {
                let wall = y == slabY || x == left || x == right
                XCTAssertTrue(try run.paint(wall ? .solid : .empty, at: CellPosition(x: x, y: y)))
            }
        }
        return run
    }

    private func streamedSubject() throws -> Subject {
        var camera = StreamedRunCamera()
        var run = try makeStreamedFall(camera: &camera)
        return Subject(
            step: { jump in
                try run.advance(horizontal: 0, jump: jump) { camera.residency(focus: $0) }
                return run.character
            },
            digest: { run.stateDigest },
            startY: run.character.position.y,
            restY: run.spawn.y - slabDepth + 1)
    }

    // MARK: - Traces

    /// What a run showed, tick by tick.
    private struct Trace {
        /// Ticks on which the character left the ground upward: it ended the
        /// tick before grounded, and y rose during this tick.
        var jumpTicks: [Int] = []
        var landTicks: [Int] = []
        var bufferWasEmpty: [Bool] = []
        var positions: [CellPosition] = []
        var character = FixtureCharacter()
        var digest: UInt64 = 0
    }

    private func trace(_ make: () throws -> Subject, presses: Set<Int> = [], ticks: Int) throws -> Trace {
        let subject = try make()
        var trace = Trace()
        var previousY = subject.startY
        var wasGrounded = false
        for tick in 0..<ticks {
            let character = try subject.step(presses.contains(tick))
            if character.position.y > previousY && wasGrounded { trace.jumpTicks.append(tick) }
            if character.landedThisTick { trace.landTicks.append(tick) }
            trace.bufferWasEmpty.append(character.jumpBuffer.isEmpty)
            trace.positions.append(character.position)
            trace.character = character
            previousY = character.position.y
            wasGrounded = character.grounded
        }
        trace.digest = subject.digest()
        return trace
    }

    private let controlTicks = 80

    /// E: the first tick whose jump check sees the character grounded, measured
    /// on a run without presses. The control lands on static rock from a safe
    /// height, and E leaves room for a press five ticks earlier, in the air.
    private func firstGroundedTick(_ make: () throws -> Subject) throws -> Int {
        let subject = try make()
        let control = try trace(make, ticks: controlTicks)
        let landing = try XCTUnwrap(control.landTicks.first)
        XCTAssertEqual(control.landTicks.count, 1, "lands once and stays on the rock")
        XCTAssertEqual(control.character.position.y, subject.restY)
        XCTAssertTrue(control.character.grounded)
        XCTAssertLessThan(subject.startY - subject.restY, PlayerVitals.safeFallCells)
        XCTAssertTrue(control.jumpTicks.isEmpty)
        XCTAssertGreaterThan(landing + 1, JumpInputBuffer.windowTicks)
        return landing + 1
    }

    /// Never rises in `ticks` ticks without a press (a stale press would jump).
    private func assertStaysDown(_ run: inout CaveRun, ticks: Int = 30,
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        var previousY = run.character.position.y
        for tick in 0..<ticks {
            try run.advance(horizontal: 0, jump: false)
            XCTAssertLessThanOrEqual(run.character.position.y, previousY, "tick \(tick)", file: file, line: line)
            previousY = run.character.position.y
        }
    }

    /// A generated run whose character has jumped and then pressed jump again in
    /// the air: one press waits in the buffer.
    private func primedRun(modifiers: RunModifiers = .none) throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: modifiers)
        try prime(&run)
        return run
    }

    private func prime(_ run: inout CaveRun, file: StaticString = #filePath, line: UInt = #line) throws {
        for _ in 0..<4 where run.character.jumpBuffer.isEmpty {
            try run.advance(horizontal: 0, jump: true)
        }
        XCTAssertFalse(run.character.jumpBuffer.isEmpty, "a press waits", file: file, line: line)
        XCTAssertFalse(run.character.grounded, file: file, line: line)
    }

    // MARK: - The window in a run

    private func assertPressWindow(_ make: () throws -> Subject,
                                   file: StaticString = #filePath, line: UInt = #line) throws {
        let firstGrounded = try firstGroundedTick(make)
        let control = try trace(make, ticks: controlTicks)

        let early = try trace(make, presses: [firstGrounded - 4], ticks: controlTicks)
        XCTAssertEqual(early.jumpTicks, [firstGrounded], file: file, line: line)
        XCTAssertFalse(early.bufferWasEmpty[firstGrounded - 1], "the press waits in the air", file: file, line: line)
        XCTAssertTrue(early.bufferWasEmpty[firstGrounded], file: file, line: line)

        let late = try trace(make, presses: [firstGrounded - 5], ticks: controlTicks)
        XCTAssertEqual(late.jumpTicks, [], file: file, line: line)
        XCTAssertTrue(late.bufferWasEmpty[firstGrounded], "the press expired", file: file, line: line)
        XCTAssertEqual(late.positions, control.positions, file: file, line: line)
    }

    func testCaveRunPressWindowEMinus4JumpsEMinus5DoesNot() throws {
        try assertPressWindow(caveSubject)
    }

    func testStreamedRunPressWindowEMinus4JumpsEMinus5DoesNot() throws {
        try assertPressWindow(streamedSubject)
    }

    func testSameSeedAndInputsGiveIdenticalCharacterAndDigest() throws {
        for make in [caveSubject, streamedSubject] {
            let firstGrounded = try firstGroundedTick(make)
            let presses: Set<Int> = [1, firstGrounded - 4]
            let first = try trace(make, presses: presses, ticks: controlTicks)
            let second = try trace(make, presses: presses, ticks: controlTicks)
            XCTAssertEqual(first.character, second.character)
            XCTAssertEqual(first.positions, second.positions)
            XCTAssertEqual(first.digest, second.digest)

            // A press that expires before E leaves the trajectory alone; one that
            // is still buffered at E changes it.
            let none = try trace(make, ticks: controlTicks)
            let expired = try trace(make, presses: [firstGrounded - 5], ticks: controlTicks)
            let buffered = try trace(make, presses: [firstGrounded - 4], ticks: controlTicks)
            XCTAssertEqual(none.positions, expired.positions)
            XCTAssertNotEqual(none.positions, buffered.positions)
        }
    }

    // MARK: - Where the buffer starts and ends

    func testNewRunStartsEmpty() throws {
        XCTAssertTrue(try CaveRun(seed: DailyWorld.seed, width: 128, height: 64).character.jumpBuffer.isEmpty)
        XCTAssertTrue(try makeCaveFall().character.jumpBuffer.isEmpty)
        var camera = StreamedRunCamera()
        let streamed = try makeStreamedFall(camera: &camera)
        XCTAssertTrue(streamed.character.jumpBuffer.isEmpty)
    }

    func testSanctuaryEnterClears() throws {
        var run = try primedRun()
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)
        XCTAssertTrue(sanctuary.character.jumpBuffer.isEmpty)
        try assertStaysDown(&sanctuary)
    }

    func testSanctuaryExitClears() throws {
        var run = try primedRun()
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        try prime(&sanctuary)
        var next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.sanctuaryState, .notInSanctuary)
        XCTAssertTrue(next.character.jumpBuffer.isEmpty)
        try assertStaysDown(&next)
    }

    func testNextLevelNoSanctuaryClears() throws {
        var run = try primedRun(modifiers: [.noSanctuary])
        run.levelComplete = true
        var next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(next.level, 2)
        XCTAssertTrue(next.character.jumpBuffer.isEmpty)
        try assertStaysDown(&next)
    }

    func testSaveRestoreStartsEmpty() throws {
        let run = try primedRun()
        let state = try SaveCodec().decodeRun(SaveCodec().encodeRun(run))
        var restored = try CaveRun.restore(from: state)
        XCTAssertTrue(restored.character.jumpBuffer.isEmpty)
        // The saved character is still rising from its jump: let it land first,
        // then a surviving press would fire on the first grounded tick.
        var landingTicks = 0
        while !restored.character.grounded && landingTicks < controlTicks {
            try restored.advance(horizontal: 0, jump: false)
            landingTicks += 1
        }
        XCTAssertTrue(restored.character.grounded, "the restored character lands")
        try assertStaysDown(&restored)
    }

    // MARK: - Movement-blocking statuses

    /// A stun that covers the landing: the press made at E - 4 is still inside
    /// its window at E, yet it never fires, and nothing buffers while stunned.
    func testMovementBlockingStatusClearsAndRecordsNothing() throws {
        let firstGrounded = try firstGroundedTick(caveSubject)
        var run = try makeCaveFall()
        var previousY = run.character.position.y
        var wasGrounded = false
        var jumpTicks: [Int] = []
        for tick in 0..<(firstGrounded + 40) {
            if tick == firstGrounded - 3 {
                XCTAssertFalse(run.character.jumpBuffer.isEmpty, "the press made one tick ago waits")
                XCTAssertTrue(run.applyPlayerStatus(
                    StatusEffect(status: .stunned, remainingTicks: 8, source: .spell, potency: 0)))
            }
            let stunned = run.playerMovementBlocked
            try run.advance(horizontal: 0, jump: tick >= firstGrounded - 4 && tick <= firstGrounded - 3)
            if run.character.position.y > previousY && wasGrounded { jumpTicks.append(tick) }
            if stunned { XCTAssertTrue(run.character.jumpBuffer.isEmpty, "tick \(tick)") }
            if tick == firstGrounded { XCTAssertTrue(stunned, "the stun covers E") }
            previousY = run.character.position.y
            wasGrounded = run.character.grounded
        }
        XCTAssertFalse(run.playerMovementBlocked, "the stun ended")
        XCTAssertEqual(jumpTicks, [])
        XCTAssertTrue(run.character.grounded)
    }

    // MARK: - Saves

    func testCaveSaveBytesIgnoreBuffer() throws {
        let run = try primedRun()
        var copy = run
        copy.character.clearJumpBuffer()
        XCTAssertTrue(copy.character.jumpBuffer.isEmpty)
        XCTAssertFalse(run.character.jumpBuffer.isEmpty)

        let saveCodec = SaveCodec()
        let bytes = try saveCodec.encodeRun(run)
        XCTAssertEqual(bytes, try saveCodec.encodeRun(copy))
        XCTAssertTrue(try CaveRun.restore(from: saveCodec.decodeRun(bytes)).character.jumpBuffer.isEmpty)
    }

    func testStreamedSaveWithBufferedPressEncodesAndRestoresEmpty() throws {
        var camera = StreamedRunCamera()
        var run = try makeStreamedFall(camera: &camera)
        for _ in 0..<3 {
            try run.advance(horizontal: 0, jump: true) { camera.residency(focus: $0) }
        }
        XCTAssertFalse(run.character.grounded)
        XCTAssertFalse(run.character.jumpBuffer.isEmpty, "a press waits")

        let bytes = try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
        let decoded = try codec.decode(bytes).run
        XCTAssertTrue(decoded.character.jumpBuffer.isEmpty)
        XCTAssertEqual(try codec.encode(decoded, wands: .streamedRunStart(seed: decoded.seed)), bytes)
    }
}
