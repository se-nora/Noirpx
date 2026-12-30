import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The witch's hat in a `CaveRun`: what blows it off and what puts it back.
final class WitchHatRunTests: XCTestCase {
    private static let width = 256
    /// She stands on the top floor row, 9.
    private static let spawn = CellPosition(x: 120, y: 10)
    /// Lower rows of her box, so a blast beside her is at her feet's height.
    private static let blastY = spawn.y + 2

    /// An open level with an indestructible floor. Fires that blasts leave do
    /// not hurt her.
    private func makeRun(spawn: CellPosition = spawn, walls: [CellPosition] = []) throws -> CaveRun {
        var cells: [CellPosition: Material] = [:]
        for x in 0..<Self.width { for y in 8...9 { cells[CellPosition(x: x, y: y)] = .sanctuaryWall } }
        for wall in walls { cells[wall] = .sanctuaryWall }
        var run = try CaveRun.authored(seed: 42, width: Self.width, height: 128, cells: cells, playerPosition: spawn)
        run.character.perkFireImmunity = true
        for _ in 0..<3 { try idle(&run) }
        XCTAssertEqual(run.character.position, spawn)
        XCTAssertTrue(run.witchBody.isHatWorn)
        return run
    }

    private func makeGeneratedRun(modifiers: RunModifiers = .none) throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, modifiers: modifiers)
        for _ in 0..<5 { try idle(&run) }
        forceHatOff(&run)
        return run
    }

    private func forceHatOff(_ run: inout CaveRun, file: StaticString = #filePath, line: UInt = #line) {
        let position = run.character.position
        XCTAssertTrue(run.witchBody.forceHatOffForTesting(
            at: position, awayFrom: CellPosition(x: position.x - 4, y: position.y)), file: file, line: line)
        XCTAssertFalse(run.witchBody.isHatWorn, file: file, line: line)
    }

    private func idle(_ run: inout CaveRun) throws {
        try run.advance(horizontal: 0, jump: false)
    }

    /// A blast in the next tick, whose nearest cell to her body is `gap` cells
    /// from its first or last column.
    private func blast(_ run: inout CaveRun, radius: Int, gap: Int, onTheRight: Bool) throws {
        let position = run.character.position
        let x = onTheRight ? position.x + FixtureCharacter.width - 1 + gap : position.x - gap
        XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: x, y: Self.blastY), radius: radius))
        try idle(&run)
    }

    private func isInBox(_ cell: CellPosition, of character: FixtureCharacter) -> Bool {
        (0..<FixtureCharacter.width).contains(cell.x - character.position.x)
            && (0..<FixtureCharacter.height).contains(cell.y - character.position.y)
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

    // MARK: - Coming off

    func testABlastThatReachesHerFreesTheHatAndOneJustShortDoesNot() throws {
        for onTheRight in [false, true] {
            var short = try makeRun()
            try blast(&short, radius: 3, gap: 4, onTheRight: onTheRight)
            XCTAssertEqual(short.health, 100)
            XCTAssertTrue(short.witchBody.isHatWorn)
            XCTAssertEqual(short.witchBody.hat.discontinuityCount, 0)

            var reached = try makeRun()
            try blast(&reached, radius: 3, gap: 3, onTheRight: onTheRight)
            XCTAssertLessThan(reached.health, 100)
            XCTAssertFalse(reached.witchBody.isHatWorn)
            XCTAssertEqual(reached.witchBody.hat.discontinuityCount, 1)
        }
    }

    /// Criteria 2 and 4: the hat flies away from the blast and rests on open
    /// ground outside the box she stands in.
    func testTheHatRestsOnTheSideAwayFromTheBlast() throws {
        for onTheRight in [false, true] {
            var run = try makeRun()
            try blast(&run, radius: 3, gap: 3, onTheRight: onTheRight)
            for _ in 0..<240 { try idle(&run) }
            let lying = run.witchBody.hat.positions
            for _ in 0..<60 {
                try idle(&run)
                XCTAssertEqual(run.witchBody.hat.positions, lying)
            }

            XCTAssertFalse(run.witchBody.isHatWorn)
            XCTAssertEqual(run.character.position, Self.spawn)
            for cell in lying.map(RagdollGeometry.cell) {
                XCTAssertFalse(isInBox(cell, of: run.character), "\(cell)")
                if onTheRight {
                    XCTAssertLessThan(cell.x, Self.spawn.x)
                } else {
                    XCTAssertGreaterThanOrEqual(cell.x, Self.spawn.x + FixtureCharacter.width)
                }
            }
        }
    }

    /// Her own bomb, dropped to the floor on her right.
    func testHerOwnBlastFreesTheHatWithAndWithoutExplosionImmunity() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        for isImmune in [false, true] {
            var run = try makeRun()
            if isImmune { XCTAssertTrue(run.selectPerk(.explosionImmunity)) }
            let x = Self.spawn.x + FixtureCharacter.width + 2
            XCTAssertNotEqual(run.castSpell(blueprint: bomb, origin: CellPosition(x: x, y: Self.spawn.y + 4),
                                            toward: CellPosition(x: x, y: Self.spawn.y)), 0)
            var ticks = 0
            while run.witchBody.isHatWorn, ticks < 120 {
                try idle(&run)
                ticks += 1
            }

            XCTAssertFalse(run.witchBody.isHatWorn, "immune: \(isImmune)")
            if isImmune {
                XCTAssertEqual(run.healthThousandths, 100_000)
            } else {
                XCTAssertLessThan(run.healthThousandths, 100_000)
            }
        }
    }

    // MARK: - Coming back

    /// Walls all around her, so the hat never leaves her box.
    func testMeetingTheHatReturnsItFromTheThirtiethTickOnAndTheNextBlastFreesItAgain() throws {
        let left = Self.spawn.x - 1
        let right = Self.spawn.x + FixtureCharacter.width
        let top = Self.spawn.y + FixtureCharacter.height
        var walls = (left...right).map { CellPosition(x: $0, y: top) }
        for y in Self.spawn.y..<top { walls += [CellPosition(x: left, y: y), CellPosition(x: right, y: y)] }
        var run = try makeRun(walls: walls)

        for round in 1...2 {
            try blast(&run, radius: 3, gap: 3, onTheRight: round == 2)
            XCTAssertFalse(run.witchBody.isHatWorn, "round \(round)")
            for tick in 1...29 {
                try idle(&run)
                XCTAssertFalse(run.witchBody.isHatWorn, "round \(round), tick \(tick)")
                XCTAssertTrue(run.witchBody.hat.positions.map(RagdollGeometry.cell).contains {
                    isInBox($0, of: run.character)
                }, "round \(round), tick \(tick)")
            }
            try idle(&run)
            XCTAssertTrue(run.witchBody.isHatWorn, "round \(round)")
            XCTAssertEqual(run.witchBody.hat.discontinuityCount, UInt64(2 * round))
        }
    }

    func testAHatSheNeverMeetsReturnsAfterEighteenHundredTicks() throws {
        var run = try makeRun()
        try blast(&run, radius: 3, gap: 3, onTheRight: false)
        XCTAssertFalse(run.witchBody.isHatWorn)
        for tick in 1...1799 {
            try idle(&run)
            guard !run.witchBody.isHatWorn else { return XCTFail("worn again after \(tick) ticks") }
        }
        try idle(&run)
        XCTAssertTrue(run.witchBody.isHatWorn)
        XCTAssertEqual(run.outcome, .playing)
    }

    /// Blown towards the last column of the level.
    func testLeavingTheLevelReturnsTheHat() throws {
        var run = try makeRun(spawn: CellPosition(x: Self.width - 10, y: 10))
        XCTAssertEqual(run.worldCells.maxX, Self.width - 1)
        try blast(&run, radius: 3, gap: 3, onTheRight: false)
        XCTAssertFalse(run.witchBody.isHatWorn)
        var ticks = 0
        while !run.witchBody.isHatWorn, ticks < DetachedPiece.minimumTicksFree {
            let cells = run.witchBody.hat.positions.map(RagdollGeometry.cell)
            XCTAssertTrue(cells.allSatisfy { run.worldCells.contains($0) }, "\(cells)")
            try idle(&run)
            ticks += 1
        }
        XCTAssertTrue(run.witchBody.isHatWorn)
        XCTAssertLessThan(ticks, DetachedPiece.minimumTicksFree)
    }

    func testSanctuaryAndNextLevelReturnTheHat() throws {
        var run = try makeGeneratedRun()
        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)
        XCTAssertTrue(sanctuary.witchBody.isHatWorn)

        forceHatOff(&sanctuary)
        XCTAssertTrue(try XCTUnwrap(sanctuary.exitSanctuary()).witchBody.isHatWorn)

        var direct = try makeGeneratedRun(modifiers: [.noSanctuary])
        direct.levelComplete = true
        XCTAssertTrue(try XCTUnwrap(direct.nextLevel(unlockedSpellIds: [])).witchBody.isHatWorn)
    }

    func testRestartAndRestoreWearTheHat() throws {
        let run = try makeGeneratedRun()
        XCTAssertTrue(try CaveRun(seed: run.seed, width: 256, height: 128).witchBody.isHatWorn)
        XCTAssertTrue(try CaveRun.restore(from: saveState(run)).witchBody.isHatWorn)
    }

    @available(*, deprecated) // exercises the deprecated save/course API on purpose
    func testLoadingASaveBlobReturnsTheHat() throws {
        var run = try makeGeneratedRun()
        _ = try run.loadCaveRun(from: run.encodedCaveRun())
        XCTAssertTrue(run.witchBody.isHatWorn)
    }

    func testTheBossArenaReturnsTheHat() throws {
        var run = try CaveRun(seed: DailyWorld.seed, level: CaveRun.bossLevel)
        forceHatOff(&run)
        XCTAssertTrue(run.placeCharacterInBossArena())
        XCTAssertTrue(run.witchBody.isHatWorn)
    }

    // MARK: - Determinism, death and saves

    /// She walks between the blasts only: a blast's reach is measured after her
    /// move, so a step away from the second one would take her out of it.
    func testEqualRunsGiveEqualHatsOnEveryTick() throws {
        var run = try makeRun()
        var twin = try makeRun()
        var offTicks: [Int] = []
        var returnTicks: [Int] = []
        var restingTicks = 0
        for tick in 1...460 {
            let before = run.witchBody.hat
            if tick == 10 || tick == 150 {
                let center = CellPosition(x: run.character.position.x - 3, y: Self.blastY)
                XCTAssertTrue(try run.enqueuePaintedBlast(center: center, radius: 3))
                XCTAssertTrue(try twin.enqueuePaintedBlast(center: center, radius: 3))
            }
            let horizontal = (60...130).contains(tick) ? 1 : 0
            try run.advance(horizontal: horizontal, jump: tick == 90)
            try twin.advance(horizontal: horizontal, jump: tick == 90)
            let hat = run.witchBody.hat
            XCTAssertEqual(hat.positions, twin.witchBody.hat.positions, "tick \(tick)")
            XCTAssertEqual(run.witchBody.isHatWorn, twin.witchBody.isHatWorn, "tick \(tick)")
            XCTAssertEqual(run.witchBody, twin.witchBody, "tick \(tick)")
            if hat.discontinuityCount != before.discontinuityCount {
                if hat.isFree { offTicks.append(tick) } else { returnTicks.append(tick) }
            }
            restingTicks = hat.isFree && hat.positions == before.positions ? restingTicks + 1 : 0
        }
        XCTAssertEqual(offTicks, [10, 150])
        XCTAssertEqual(returnTicks.count, 1)
        XCTAssertTrue(returnTicks.allSatisfy((60...130).contains), "met on the walk: \(returnTicks)")
        XCTAssertGreaterThanOrEqual(restingTicks, 60, "the second time it lies still")
    }

    func testALethalBlastLeavesTheHatOffAndItFallsUntilTheCollapseIsOver() throws {
        var run = try makeRun()
        run.testSetHealth(1)
        try blast(&run, radius: 3, gap: 3, onTheRight: false)
        XCTAssertEqual(run.outcome, .died)
        XCTAssertFalse(run.witchBody.isHatWorn)
        let atDeath = run.witchBody.hat.positions

        for _ in 0..<WitchBody.maximumCollapseSteps { try run.advance(horizontal: 1, jump: true) }
        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertFalse(run.witchBody.isHatWorn)
        XCTAssertNotEqual(run.witchBody.hat.positions, atDeath)
        let body = run.witchBody

        for _ in 0..<60 { try run.advance(horizontal: 1, jump: true) }

        XCTAssertEqual(run.witchBody, body)
    }

    func testAHatThatIsOffChangesNoDigestAndNoSave() throws {
        var run = try makeRun()
        // Built on its own, not copied from `run`, so the control does not rely on copy independence.
        var control = try makeRun()
        forceHatOff(&run)
        for tick in 1...60 {
            try run.advance(horizontal: tick < 20 ? 0 : -1, jump: tick == 40)
            try control.advance(horizontal: tick < 20 ? 0 : -1, jump: tick == 40)
            XCTAssertFalse(run.witchBody.isHatWorn, "tick \(tick)")
            XCTAssertTrue(control.witchBody.isHatWorn)
            XCTAssertEqual(run.sessionDigest, control.sessionDigest, "tick \(tick)")
            XCTAssertEqual(try SaveCodec().encodeRun(run), try SaveCodec().encodeRun(control), "tick \(tick)")
            XCTAssertEqual(try saveState(run), try saveState(control), "tick \(tick)")
        }
    }
}
