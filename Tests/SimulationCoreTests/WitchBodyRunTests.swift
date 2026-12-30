import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The witch's body of a `CaveRun`.
final class WitchBodyRunTests: XCTestCase {
    private func makeCourse() throws -> CaveRun {
        try CaveRun.authored(seed: 42, width: 128, height: 128, cells: WitchBodyTrack.cells,
                             playerPosition: WitchBodyTrack.start)
    }

    /// A run that has walked left, so its body is not in the idle pose.
    private func makeWalkedRun(modifiers: RunModifiers = .none) throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, modifiers: modifiers)
        try walkLeft(&run)
        return run
    }

    private func walkLeft(_ run: inout CaveRun) throws {
        for _ in 0..<20 { try run.advance(horizontal: -1, jump: false) }
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.witchBody.facing, .left)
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

    // MARK: - Ticks

    func testScriptedRunsGiveIdenticalMovingJoints() throws {
        var run = try makeCourse()
        var twin = try makeCourse()
        var events = WitchBodyTrack.Events()
        let hairAtRest = run.witchBody.hairOffset
        var hairMoved = false

        for tick in 1...WitchBodyTrack.ticks {
            let before = run.character
            try run.advance(input: WitchBodyTrack.input(tick))
            try twin.advance(input: WitchBodyTrack.input(tick))
            events.observe(before: before, after: run.character)
            hairMoved = hairMoved || run.witchBody.hairOffset != hairAtRest
            XCTAssertEqual(run.witchBody, twin.witchBody, "tick \(tick)")
            run.witchBody.assertRootFollows(run.character, "tick \(tick)")
        }

        events.assertAllHappened()
        XCTAssertTrue(hairMoved)
        XCTAssertEqual(run.outcome, .playing)
        XCTAssertEqual(run.witchBody.discontinuityCount, 1)
        XCTAssertNil(run.witchBody.lastError)
    }

    func testSanctuaryTicksFollowTheCharacter() throws {
        var run = try makeWalkedRun()
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        let count = sanctuary.witchBody.discontinuityCount
        let start = sanctuary.character.position
        sanctuary.witchBody.assertRootFollows(sanctuary.character, "entry")

        for tick in 1...60 {
            try sanctuary.advance(horizontal: tick <= 30 ? 1 : -1, jump: tick == 10)
            sanctuary.witchBody.assertRootFollows(sanctuary.character, "tick \(tick)")
            if tick == 30 { XCTAssertNotEqual(sanctuary.character.position, start) }
        }

        XCTAssertEqual(sanctuary.witchBody.facing, .left)
        XCTAssertEqual(sanctuary.witchBody.discontinuityCount, count)
    }

    // MARK: - Resets

    func testANewRunShowsTheIdlePose() throws {
        let run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        run.witchBody.assertIsPlaced(at: run.character.position)
        XCTAssertEqual(run.witchBody.discontinuityCount, 1)
    }

    func testEnteringAndLeavingTheSanctuaryPlacesTheBody() throws {
        var run = try makeWalkedRun()
        let levelCount = run.witchBody.discontinuityCount
        run.levelComplete = true

        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        sanctuary.witchBody.assertIsPlaced(at: sanctuary.character.position)
        XCTAssertGreaterThan(sanctuary.witchBody.discontinuityCount, levelCount)

        try walkLeft(&sanctuary)
        let sanctuaryCount = sanctuary.witchBody.discontinuityCount
        let next = try XCTUnwrap(sanctuary.exitSanctuary())
        next.witchBody.assertIsPlaced(at: next.character.position)
        XCTAssertGreaterThan(next.witchBody.discontinuityCount, sanctuaryCount)
    }

    func testTheNextLevelWithoutASanctuaryPlacesTheBody() throws {
        var run = try makeWalkedRun(modifiers: [.noSanctuary])
        run.levelComplete = true
        let next = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        next.witchBody.assertIsPlaced(at: next.character.position)
        XCTAssertGreaterThan(next.witchBody.discontinuityCount, run.witchBody.discontinuityCount)
    }

    @available(*, deprecated) // exercises the deprecated save/course API on purpose
    func testLoadingASaveBlobPlacesTheBody() throws {
        var run = try makeWalkedRun()
        let count = run.witchBody.discontinuityCount
        let bytes = try run.encodedCaveRun()

        _ = try run.loadCaveRun(from: bytes)

        run.witchBody.assertIsPlaced(at: run.character.position)
        XCTAssertGreaterThan(run.witchBody.discontinuityCount, count)
    }

    func testARestoredRunShowsTheIdlePose() throws {
        let run = try makeWalkedRun()
        let restored = try CaveRun.restore(from: saveState(run))
        XCTAssertEqual(restored.character.position, run.character.position)
        restored.witchBody.assertIsPlaced(at: restored.character.position)
        XCTAssertEqual(restored.witchBody.discontinuityCount, 1)
    }

    func testPlacingTheCharacterInTheBossArenaPlacesTheBody() throws {
        var run = try CaveRun(seed: DailyWorld.seed, level: CaveRun.bossLevel)
        try walkLeft(&run)
        let count = run.witchBody.discontinuityCount

        XCTAssertTrue(run.placeCharacterInBossArena())

        run.witchBody.assertIsPlaced(at: run.character.position)
        XCTAssertGreaterThan(run.witchBody.discontinuityCount, count)
    }

    func testARejectedBossArenaPlacementLeavesTheBody() throws {
        var run = try makeWalkedRun()
        let body = run.witchBody
        XCTAssertFalse(run.placeCharacterInBossArena())
        XCTAssertEqual(run.witchBody, body)
    }

    func testACharacterMovedFromOutsidePlacesTheBodyOnTheNextTick() throws {
        var run = try makeCourse()
        try walkLeft(&run)
        run.character = FixtureCharacter(position: CellPosition(x: 60, y: 43))

        try run.advance(horizontal: 0, jump: false)

        run.witchBody.assertIsPlaced(at: run.character.position)
        XCTAssertEqual(run.witchBody.discontinuityCount, 2)
    }

    // MARK: - Failure and death

    func testForcedErrorLeavesTickAndDigestUnchanged() throws {
        var run = try makeWalkedRun()
        // Built on its own, not copied from `run`, so the control does not rely on copy independence.
        var control = try makeWalkedRun()
        run.witchBody.errorForTesting = .noDrivenJoint

        for tick in 1...30 {
            try run.advance(horizontal: 1, jump: tick == 5)
            try control.advance(horizontal: 1, jump: tick == 5)
            if tick == 1 {
                run.witchBody.assertIsPlaced(at: run.character.position)
                XCTAssertEqual(run.witchBody.discontinuityCount, control.witchBody.discontinuityCount + 1)
                XCTAssertEqual(run.witchBody.lastError, .noDrivenJoint)
            }
            XCTAssertEqual(run.character, control.character, "tick \(tick)")
            XCTAssertEqual(run.sessionDigest, control.sessionDigest, "tick \(tick)")
        }
        XCTAssertNil(control.witchBody.lastError)
        XCTAssertEqual(try SaveCodec().encodeRun(run), try SaveCodec().encodeRun(control))
        XCTAssertEqual(try saveState(run), try saveState(control))
    }

    func testJointsStayFixedOnceTheCollapseIsOver() throws {
        var run = try makeWalkedRun()
        run.damagePlayer(thousandths: 1_000_000, cause: .explosion)
        XCTAssertEqual(run.outcome, .died)
        let atDeath = run.witchBody.positions

        for _ in 0..<WitchBody.maximumCollapseSteps { try run.advance(horizontal: 1, jump: true) }
        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertNotEqual(run.witchBody.positions, atDeath)
        let body = run.witchBody

        for _ in 0..<30 { try run.advance(horizontal: 1, jump: true) }

        XCTAssertEqual(run.witchBody, body)
        XCTAssertEqual(run.witchBody.positions.count, WitchRig.Joint.allCases.count)
    }

    func testTheTickThatKillsStillFollowsTheCharacter() throws {
        var run = try makeCourse()
        run.testSetHealth(1)
        XCTAssertNotNil(run.addCreature(kind: .crawler, at: CellPosition(x: WitchBodyTrack.start.x + 10,
                                                                         y: WitchBodyTrack.start.y)))
        var before = run.character
        for _ in 0..<WitchBodyTrack.ticks where run.outcome == .playing {
            before = run.character
            try run.advance(horizontal: 1, jump: false)
        }

        XCTAssertEqual(run.outcome, .died)
        XCTAssertEqual(run.lastDamageCause, .contact)
        XCTAssertNotEqual(run.character.position, before.position)
        run.witchBody.assertRootFollows(run.character)
        XCTAssertEqual(run.witchBody.discontinuityCount, 1)
    }

    func testAStatusBlockedWitchKeepsHerFacing() throws {
        var run = try makeWalkedRun()
        var control = try makeWalkedRun()
        XCTAssertTrue(run.applyPlayerStatus(StatusEffect(status: .stunned, remainingTicks: 60,
                                                         source: .explosion, potency: 0)))

        for _ in 0..<10 {
            try run.advance(horizontal: 1, jump: false)
            try control.advance(horizontal: 1, jump: false)
        }

        XCTAssertTrue(run.playerMovementBlocked)
        XCTAssertEqual(run.witchBody.facing, .left)
        XCTAssertEqual(control.witchBody.facing, .right)
    }

    // MARK: - Walls

    /// Free joints reach only two cells from her root, less than half her box, so a
    /// character stopped by the wall proves nothing: this one is carried into it.
    func testFreeJointsNeverEnterASolidWall() throws {
        let wall = 30...37
        var cells: [CellPosition: Material] = [:]
        for x in wall {
            for y in 0..<64 { cells[CellPosition(x: x, y: y)] = .solid }
        }
        var run = try CaveRun.authored(seed: 42, width: 64, height: 64, cells: cells,
                                       playerPosition: CellPosition(x: 5, y: 20))
        var x = wall.lowerBound - 10
        run.witchBody.place(at: CellPosition(x: x, y: 20))
        var control = run.witchBody
        var controlEntered = false

        // Until the box centre is four cells inside.
        while x + FixtureCharacter.width / 2 < wall.lowerBound + 3 {
            let before = FixtureCharacter(position: CellPosition(x: x, y: 20))
            x += 1
            let after = FixtureCharacter(position: CellPosition(x: x, y: 20))
            run.stepWitchBody(before: before, after: after, horizontal: 1)
            control.advance(before: before, after: after, horizontal: 1, isBlocked: { _ in false })
            for cell in run.witchBody.freeJointCells {
                XCTAssertFalse(run.simulation.materialForGameplay(at: cell).blocksCharacter, "box at \(x): \(cell)")
            }
            controlEntered = controlEntered || control.freeJointCells.contains { wall.contains($0.x) }
        }

        XCTAssertTrue(controlEntered)
        XCTAssertEqual(run.witchBody.discontinuityCount, control.discontinuityCount)
    }
}
