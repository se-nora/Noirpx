/// `CaveRun.kick(facing:)`: which rigid bodies it reaches, the exact impulse each gets,
/// when it is refused, its cooldown, and that it leaves no trace outside the bodies.
@testable import SimulationCore
import WorldTestSupport
import XCTest

final class CharacterKickTests: XCTestCase {

    // MARK: - Helpers

    /// Player body spans x 50...56, y 5...20 on a solid floor at y = 4 (x 50...56 only).
    /// Its center is (53, 13), so the facing-right kick rectangle is x 57...63 and the
    /// facing-left one x 43...49, both y 5...20.
    private let playerPosition = CellPosition(x: 50, y: 5)

    private func makeRun(seed: UInt64 = 7, grounded: Bool = true,
                         bodies: [RigidBodyEntity] = []) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 50...56 {
            cells[CellPosition(x: x, y: 4)] = .solid
        }
        var run = try CaveRun.authored(seed: seed, width: 64, height: 32, cells: cells,
                                       playerPosition: playerPosition)
        run.character = FixtureCharacter(position: playerPosition, grounded: grounded,
                                         verticalVelocity: 0, verticalRemainder: 0)
        for body in bodies {
            run.testInsertRigidBody(body)
        }
        return run
    }

    private func body(_ id: UInt64, _ width: UInt8, _ height: UInt8, x: Int, y: Int) -> RigidBodyEntity {
        RigidBodyEntity(id: id, width: width, height: height, position: .fromCells(x: x, y: y), restitution: 0)
    }

    private func unitBody(_ id: UInt64, x: Int, y: Int) -> RigidBodyEntity {
        body(id, 1, 1, x: x, y: y)
    }

    private func impulse(_ body: RigidBodyEntity, x: Int32, y: Int32) -> RigidBodyCommand {
        .applyImpulse(id: body.id, impulse: FixedPoint(x: x, y: y), worldPoint: body.centerOfMass)
    }

    /// The commands queued for the next tick.
    private func queued(_ run: CaveRun) -> [RigidBodyCommand]? {
        run.simulation.entityCommands[run.simulation.currentTick + 1]
    }

    private func advance(_ run: inout CaveRun, ticks: Int = 1) throws {
        for _ in 0..<ticks {
            try run.advance(horizontal: 0, jump: false)
        }
    }

    private func velocity(_ run: CaveRun, id: UInt64) throws -> FixedPoint {
        try XCTUnwrap(run.simulation.rigidBodies.first { $0.id == id }).velocity
    }

    private func saveState(_ run: CaveRun) throws -> RunSaveState {
        let runtimes = run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: wand.slots.count),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: runtimes))
    }

    /// The kick call returns false, queues nothing and starts no cooldown, and one tick
    /// later the digests and bodies match a control run that never called `kick`.
    /// Uses `testAdvanceSimulation` because `advance` does nothing once the run is dead
    /// or latched.
    private func assertKickRejected(facing: Int = 1,
                                    prepare: (inout CaveRun) throws -> Void = { _ in },
                                    file: StaticString = #filePath, line: UInt = #line) throws {
        let target = unitBody(1, x: 57, y: 6)
        var run = try makeRun(bodies: [target])
        var control = try makeRun(bodies: [target])
        try prepare(&run)
        try prepare(&control)

        XCTAssertFalse(run.kick(facing: facing), file: file, line: line)
        XCTAssertEqual(run.simulation.entityCommands, control.simulation.entityCommands, file: file, line: line)
        try run.testAdvanceSimulation()
        try control.testAdvanceSimulation()

        XCTAssertEqual(run.simulation.snapshot.digest, control.simulation.snapshot.digest, file: file, line: line)
        XCTAssertEqual(run.sessionDigest, control.sessionDigest, file: file, line: line)
        XCTAssertEqual(run.simulation.rigidBodies, control.simulation.rigidBodies, file: file, line: line)
        XCTAssertEqual(run.simulation.entityCommands, control.simulation.entityCommands, file: file, line: line)
        XCTAssertEqual(run.kickReadyTick, 0, file: file, line: line)
    }

    // MARK: - Grounded kick

    func testGroundedKickRightPushesBodyHorizontallyOnly() throws {
        let target = body(1, 3, 3, x: 57, y: 6)
        var run = try makeRun(bodies: [target])
        var control = try makeRun(bodies: [target])

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(queued(run), [
            .applyImpulse(id: 1, impulse: FixedPoint(x: 512, y: 0), worldPoint: FixedPoint(x: 14976, y: 1920))
        ])

        try advance(&run)
        try advance(&control)
        let kicked = try velocity(run, id: 1)
        let free = try velocity(control, id: 1)
        XCTAssertEqual(kicked.x - free.x, 512)
        XCTAssertEqual(kicked.y, free.y)
    }

    func testGroundedKickLeftPushesBodyHorizontallyOnly() throws {
        let target = body(1, 3, 3, x: 47, y: 6)
        var run = try makeRun(bodies: [target])
        var control = try makeRun(bodies: [target])

        XCTAssertTrue(run.kick(facing: -1))
        XCTAssertEqual(queued(run), [
            .applyImpulse(id: 1, impulse: FixedPoint(x: -512, y: 0), worldPoint: FixedPoint(x: 12416, y: 1920))
        ])

        try advance(&run)
        try advance(&control)
        let kicked = try velocity(run, id: 1)
        let free = try velocity(control, id: 1)
        XCTAssertEqual(kicked.x - free.x, -512)
        XCTAssertEqual(kicked.y, free.y)
    }

    // MARK: - Kick rectangle

    func testKickRectangleBoundariesFacingRight() throws {
        let kicked = [
            unitBody(1, x: 57, y: 9), unitBody(2, x: 63, y: 9),
            unitBody(3, x: 58, y: 5), unitBody(4, x: 58, y: 20)
        ]
        let missed = [
            unitBody(5, x: 64, y: 9), unitBody(6, x: 56, y: 9), unitBody(7, x: 45, y: 9),
            unitBody(8, x: 58, y: 4), unitBody(9, x: 58, y: 21)
        ]
        var run = try makeRun(bodies: kicked + missed)

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(queued(run), kicked.map { impulse($0, x: 512, y: 0) })
    }

    func testKickRectangleBoundariesFacingLeft() throws {
        let kicked = [unitBody(1, x: 49, y: 9), unitBody(2, x: 43, y: 9)]
        let missed = [unitBody(3, x: 42, y: 9), unitBody(4, x: 50, y: 9), unitBody(5, x: 57, y: 9)]
        var run = try makeRun(bodies: kicked + missed)

        XCTAssertTrue(run.kick(facing: -1))
        XCTAssertEqual(queued(run), kicked.map { impulse($0, x: -512, y: 0) })
    }

    // MARK: - Character contact

    func testBodyOverlappingOnlyTheCharacterGetsOnlyTheContactImpulse() throws {
        let target = body(1, 2, 2, x: 51, y: 7)
        var run = try makeRun(bodies: [target])
        var control = try makeRun(bodies: [target])
        try advance(&run)
        try advance(&control)
        let contact = try XCTUnwrap(queued(control))
        XCTAssertFalse(contact.isEmpty)

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(queued(run), contact)

        try advance(&run)
        try advance(&control)
        XCTAssertEqual(run.simulation.rigidBodies, control.simulation.rigidBodies)
    }

    func testBodyTouchingCharacterAndKickRectangleGetsContactPlusKick() throws {
        let target = body(1, 3, 3, x: 55, y: 10)
        var run = try makeRun(bodies: [target])
        var control = try makeRun(bodies: [target])
        try advance(&run)
        try advance(&control)
        let contact = try XCTUnwrap(queued(control))
        XCTAssertEqual(contact.count, 1)

        XCTAssertTrue(run.kick(facing: 1))
        // The body fell during the first tick, so its center is read from the run.
        let fallen = try XCTUnwrap(run.simulation.rigidBodies.first)
        XCTAssertNotEqual(fallen.centerOfMass, target.centerOfMass)
        XCTAssertEqual(queued(run), contact + [impulse(fallen, x: 512, y: 0)])

        try advance(&run)
        try advance(&control)
        let kicked = try velocity(run, id: 1)
        let touched = try velocity(control, id: 1)
        XCTAssertEqual(kicked.x - touched.x, 512)
        XCTAssertEqual(kicked.y, touched.y)
    }

    // MARK: - Airborne kick

    func testAirborneKickPushesDownwardOffsetBodyUpwardTowardTheFloor() throws {
        // Body center is (14848, 2560): dx 1280, dy -768 from the character center (13568, 3328).
        var run = try makeRun(grounded: false, bodies: [body(1, 2, 2, x: 57, y: 9)])

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(queued(run), [
            .applyImpulse(id: 1, impulse: FixedPoint(x: 512, y: -306), worldPoint: FixedPoint(x: 14848, y: 2560))
        ])
    }

    func testAirborneKickPushesBodyAboveCenterUpward() throws {
        // Body center is (14848, 4096): dx 1280, dy 768, so dist 1280 and y = (768 * 512 + 640) / 1280.
        var run = try makeRun(grounded: false, bodies: [body(1, 2, 2, x: 57, y: 15)])

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(queued(run), [
            .applyImpulse(id: 1, impulse: FixedPoint(x: 512, y: 307), worldPoint: FixedPoint(x: 14848, y: 4096))
        ])
    }

    func testAirborneKickFacingLeftNeverExceedsTheMagnitude() throws {
        let corner = unitBody(1, x: 47, y: 18)
        let low = unitBody(2, x: 49, y: 5)
        var run = try makeRun(grounded: false, bodies: [corner, low])

        XCTAssertTrue(run.kick(facing: -1))
        let commands = try XCTUnwrap(queued(run))
        XCTAssertEqual(commands, [impulse(corner, x: -512, y: 512), impulse(low, x: -512, y: -511)])
        for command in commands {
            guard case .applyImpulse(_, let applied, _) = command else {
                XCTFail("Unexpected command \(command)")
                continue
            }
            XCTAssertLessThanOrEqual(abs(applied.y), CaveRun.kickImpulseMagnitude)
        }
    }

    func testAirborneKickAtTheCharacterCenterPushesHorizontallyOnly() throws {
        // Position 48.5 cells wide 9: the body center is exactly the character center (13568, 3328).
        let centered = RigidBodyEntity(id: 1, width: 9, height: 1,
                                       position: FixedPoint(x: 12416, y: 3200), restitution: 0)
        XCTAssertEqual(centered.centerOfMass, FixedPoint(x: 13568, y: 3328))
        var run = try makeRun(grounded: false, bodies: [centered])

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(queued(run), [impulse(centered, x: 512, y: 0)])
    }

    // MARK: - Cooldown

    func testCooldownRefusesUntilFifteenTicksHavePassed() throws {
        var run = try makeRun()
        let start = run.simulation.currentTick

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(run.kickReadyTick, start + 15)

        try advance(&run)
        run.testInsertRigidBody(unitBody(10, x: 58, y: 9))
        XCTAssertFalse(run.kick(facing: 1))
        XCTAssertNil(queued(run))

        try advance(&run, ticks: 13)
        XCTAssertEqual(run.simulation.currentTick, start + 14)
        run.testInsertRigidBody(unitBody(11, x: 58, y: 9))
        XCTAssertFalse(run.kick(facing: 1))
        XCTAssertNil(queued(run))

        try advance(&run)
        XCTAssertEqual(run.simulation.currentTick, start + 15)
        let fresh = unitBody(12, x: 58, y: 9)
        run.testInsertRigidBody(fresh)
        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertTrue(try XCTUnwrap(queued(run)).contains(impulse(fresh, x: 512, y: 0)))
        XCTAssertEqual(run.kickReadyTick, start + 30)
    }

    func testRejectedCallsDoNotExtendTheCooldown() throws {
        var run = try makeRun()
        let start = run.simulation.currentTick
        XCTAssertTrue(run.kick(facing: 1))

        try advance(&run, ticks: 5)
        XCTAssertFalse(run.kick(facing: 0))
        XCTAssertFalse(run.kick(facing: 1))
        XCTAssertEqual(run.kickReadyTick, start + 15)

        try advance(&run, ticks: 9)
        XCTAssertFalse(run.kick(facing: 1))
        XCTAssertEqual(run.kickReadyTick, start + 15)

        try advance(&run)
        XCTAssertEqual(run.simulation.currentTick, start + 15)
        XCTAssertTrue(run.kick(facing: 1))
    }

    func testKickThatHitsNothingStartsTheCooldown() throws {
        var run = try makeRun()
        let start = run.simulation.currentTick

        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertNil(queued(run))
        XCTAssertEqual(run.kickReadyTick, start + 15)

        try advance(&run)
        XCTAssertFalse(run.kick(facing: 1))
    }

    // MARK: - Rejections

    func testKickRejectsFacingZero() throws {
        try assertKickRejected(facing: 0)

        var run = try makeRun(bodies: [unitBody(1, x: 57, y: 6)])
        XCTAssertFalse(run.kick(facing: 0))
        XCTAssertTrue(run.kick(facing: 1))
    }

    func testKickRejectsDeadRun() throws {
        try assertKickRejected { run in
            let health = run.healthThousandths
            run.damagePlayer(thousandths: health, cause: .fire)
            XCTAssertNotEqual(run.outcome, .playing)
        }
    }

    func testKickRejectsLatchedLevel() throws {
        try assertKickRejected { run in
            XCTAssertTrue(run.requestLevelComplete())
        }
    }

    func testKickAcceptsExtremeFacingValuesWithoutTrapping() throws {
        var right = try makeRun(bodies: [unitBody(1, x: 57, y: 6)])
        XCTAssertTrue(right.kick(facing: Int.max))
        XCTAssertEqual(queued(right), [impulse(unitBody(1, x: 57, y: 6), x: 512, y: 0)])

        var left = try makeRun(bodies: [unitBody(1, x: 47, y: 6)])
        XCTAssertTrue(left.kick(facing: Int.min))
        XCTAssertEqual(queued(left), [impulse(unitBody(1, x: 47, y: 6), x: -512, y: 0)])
    }

    func testKickRectangleOutsideCoordinateBoundsQueuesNothing() throws {
        let edge = Simulation.coordinateBounds
        var right = try makeRun(bodies: [unitBody(1, x: 57, y: 6)])
        right.character = FixtureCharacter(position: CellPosition(x: edge.upperBound - FixtureCharacter.width + 1, y: 5),
                                           grounded: true, verticalVelocity: 0, verticalRemainder: 0)
        XCTAssertTrue(right.kick(facing: 1))
        XCTAssertNil(queued(right))

        var left = try makeRun(bodies: [unitBody(1, x: 47, y: 6)])
        left.character = FixtureCharacter(position: CellPosition(x: edge.lowerBound, y: 5),
                                          grounded: false, verticalVelocity: 0, verticalRemainder: 0)
        XCTAssertTrue(left.kick(facing: -1))
        XCTAssertNil(queued(left))
    }

    // MARK: - Determinism and isolation

    private struct TickTrace: Equatable {
        let sessionDigest: UInt64
        let snapshotDigest: UInt64
        let bodies: [RigidBodySnapshot]
    }

    /// 32 ticks with kicks before ticks 0 (right), 5 (right, inside the cooldown),
    /// 15 (left) and 30 (right); the tick-0 kick is skipped when `kickFirst` is false.
    private func scriptedTrace(kickFirst: Bool) throws -> (trace: [TickTrace], results: [Int: Bool]) {
        var run = try makeRun(bodies: [
            unitBody(1, x: 57, y: 6), unitBody(2, x: 58, y: 10), unitBody(3, x: 47, y: 6)
        ])
        let script: [Int: Int] = [0: 1, 5: 1, 15: -1, 30: 1]
        var results: [Int: Bool] = [:]
        var trace: [TickTrace] = []
        for index in 0..<32 {
            if let facing = script[index], kickFirst || index != 0 {
                results[index] = run.kick(facing: facing)
            }
            try advance(&run)
            trace.append(TickTrace(sessionDigest: run.sessionDigest,
                                   snapshotDigest: run.simulation.snapshot.digest,
                                   bodies: run.simulation.snapshot.rigidBodies))
        }
        return (trace, results)
    }

    func testScriptedKicksReplayIdentically() throws {
        let first = try scriptedTrace(kickFirst: true)
        let second = try scriptedTrace(kickFirst: true)

        XCTAssertEqual(first.results, [0: true, 5: false, 15: true, 30: true])
        XCTAssertEqual(first.trace, second.trace)

        let withoutFirstKick = try scriptedTrace(kickFirst: false)
        XCTAssertNotEqual(first.trace.map(\.bodies), withoutFirstKick.trace.map(\.bodies))
    }

    func testKickLeavesNoTraceInDigestsOrSaves() throws {
        var kicking = try makeRun()
        var idle = try makeRun()
        for index in 0..<30 {
            if index == 0 || index == 20 {
                XCTAssertTrue(kicking.kick(facing: 1))
            }
            try advance(&kicking)
            try advance(&idle)
        }

        XCTAssertEqual(kicking.sessionDigest, idle.sessionDigest)
        XCTAssertEqual(kicking.simulation.snapshot.digest, idle.simulation.snapshot.digest)
        XCTAssertEqual(try saveState(kicking), try saveState(idle))
    }

    func testKickChangesNoPlayerStateBesidesTheBodies() throws {
        let target = unitBody(1, x: 57, y: 6)
        var run = try makeRun(bodies: [target])
        var control = try makeRun(bodies: [target])
        let runAudio = MockAudioPlayback()
        let controlAudio = MockAudioPlayback()
        run.setAudioPlayback(runAudio)
        control.setAudioPlayback(controlAudio)
        runAudio.reset()
        controlAudio.reset()

        XCTAssertTrue(run.kick(facing: 1))
        try advance(&run, ticks: 3)
        try advance(&control, ticks: 3)

        XCTAssertNotEqual(run.simulation.rigidBodies, control.simulation.rigidBodies)
        XCTAssertEqual(run.flask, control.flask)
        XCTAssertEqual(run.materialPalette, control.materialPalette)
        XCTAssertEqual(run.runGold, control.runGold)
        XCTAssertEqual(runAudio.recordedCalls(), controlAudio.recordedCalls())
        XCTAssertEqual(run.health, control.health)
        XCTAssertEqual(run.healthThousandths, control.healthThousandths)
        XCTAssertEqual(run.playerStatuses, control.playerStatuses)
        XCTAssertEqual(run.character.levitationEnergy, control.character.levitationEnergy)
    }

    // MARK: - Resets

    /// A cave run that has kicked once, 20 ticks in.
    private func makeKickedGeneratedRun(width: Int, height: Int,
                                        modifiers: RunModifiers = .none) throws -> (run: CaveRun, readyTick: UInt64) {
        var run = try CaveRun(seed: DailyWorld.seed, width: width, height: height, modifiers: modifiers)
        try advance(&run, ticks: 20)
        XCTAssertTrue(run.kick(facing: 1))
        XCTAssertEqual(run.kickReadyTick, run.simulation.currentTick + 15)
        return (run, run.kickReadyTick)
    }

    func testEnteringTheSanctuaryClearsTheCooldown() throws {
        var (run, readyTick) = try makeKickedGeneratedRun(width: 256, height: 128)
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))

        XCTAssertLessThan(sanctuary.simulation.currentTick, readyTick)
        XCTAssertEqual(sanctuary.kickReadyTick, 0)
        XCTAssertTrue(sanctuary.kick(facing: 1))

        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(next.kickReadyTick, 0)
    }

    func testSkippingTheSanctuaryClearsTheCooldown() throws {
        var (run, _) = try makeKickedGeneratedRun(width: 256, height: 128, modifiers: [.noSanctuary])
        run.levelComplete = true
        var next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))

        XCTAssertEqual(next.kickReadyTick, 0)
        XCTAssertTrue(next.kick(facing: 1))
    }

    func testRestoringARunClearsTheCooldown() throws {
        let (run, readyTick) = try makeKickedGeneratedRun(width: 128, height: 64)
        var restored = try CaveRun.restore(from: saveState(run))

        XCTAssertLessThan(restored.simulation.currentTick, readyTick)
        XCTAssertEqual(restored.kickReadyTick, 0)
        XCTAssertTrue(restored.kick(facing: 1))
    }

    @available(*, deprecated) // exercises the deprecated save/course API on purpose
    func testLoadingASaveBlobClearsTheCooldown() throws {
        var (run, readyTick) = try makeKickedGeneratedRun(width: 128, height: 64)
        let bytes = try run.encodedCaveRun()

        _ = try run.loadCaveRun(from: bytes)

        XCTAssertLessThan(run.simulation.currentTick, readyTick)
        XCTAssertEqual(run.kickReadyTick, 0)
        XCTAssertTrue(run.kick(facing: 1))
    }
}
