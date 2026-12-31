import WorldTestSupport
import GamePresentation
import XCTest
@testable import SimulationCore

/// The witch's hat in a `StreamedRun`: what blows it off and what puts it back.
final class StreamedWitchHatTests: XCTestCase {
    private static let seed = StreamedRunTests.seed

    /// The chunks kept loaded around the focus.
    private var loadedRadius = StreamedWorld.simulatedRadius

    private func residency(focus: CellPosition) -> StreamedRun.Residency {
        let loaded = StreamedWorld.chunkWindow(around: focus, radius: loadedRadius)
        return (StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius),
                Dictionary(uniqueKeysWithValues: loaded.positions.map { ($0, ChunkPriority.critical) }))
    }

    private func idle(_ run: inout StreamedRun) throws {
        try run.advance(input: CharacterInput(horizontal: 0, jump: false, heldJump: false),
                        residency: residency(focus:))
    }

    /// A run on the spawn pad, without creatures unless `hasCreatures`.
    private func makeRun(hasCreatures: Bool = false) throws -> StreamedRun {
        var run = try StreamedRun(seed: Self.seed, start: .spawnPad, residency: residency(focus:))
        if !hasCreatures { run.testDisableCreatures() }
        return run
    }

    /// A run on the spawn pad with flat ground and open air around it.
    private func makeFlatRun(hasCreatures: Bool = false) throws -> StreamedRun {
        var run = try makeRun(hasCreatures: hasCreatures)
        let spawn = run.character.position
        let lane = (spawn.x - 30)...(spawn.x + FixtureCharacter.width + 29)
        try paint(.solid, lane.map { CellPosition(x: $0, y: spawn.y - 1) }, in: &run)
        try paint(.empty, lane.flatMap { x in (spawn.y..<(spawn.y + FixtureCharacter.height + 9)).map { CellPosition(x: x, y: $0) } }, in: &run)
        XCTAssertEqual(run.character.position, spawn)
        XCTAssertTrue(run.witchBody.isHatWorn)
        return run
    }

    /// Paints `cells` with `material`, as many a tick as the world accepts.
    private func paint(_ material: Material, _ cells: [CellPosition], in run: inout StreamedRun) throws {
        var remaining = cells[...]
        while !remaining.isEmpty {
            for cell in remaining.prefix(Simulation.maxSpellCommandsPerTick) {
                XCTAssertTrue(try run.paint(material, at: cell), "\(cell)")
            }
            remaining = remaining.dropFirst(Simulation.maxSpellCommandsPerTick)
            try idle(&run)
        }
    }

    /// The centre of a blast that is `gap` cells from her body's first or last
    /// column, high enough to leave the ground whole.
    private func blastCenter(_ run: StreamedRun, gap: Int, onTheRight: Bool) -> CellPosition {
        let position = run.character.position
        return CellPosition(x: onTheRight ? position.x + FixtureCharacter.width - 1 + gap : position.x - gap,
                            y: position.y + 5)
    }

    private func blast(_ run: inout StreamedRun, gap: Int, onTheRight: Bool) throws {
        XCTAssertTrue(try run.enqueuePaintedBlast(center: blastCenter(run, gap: gap, onTheRight: onTheRight),
                                                  radius: 3))
        try idle(&run)
    }

    private func forceHatOff(_ run: inout StreamedRun, at position: CellPosition,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(run.witchBody.forceHatOffForTesting(
            at: position, awayFrom: CellPosition(x: position.x - 4, y: position.y)), file: file, line: line)
    }

    private func isInBox(_ cell: CellPosition, of character: FixtureCharacter) -> Bool {
        (0..<FixtureCharacter.width).contains(cell.x - character.position.x)
            && (0..<FixtureCharacter.height).contains(cell.y - character.position.y)
    }

    // MARK: - Coming off

    func testABlastThatReachesHerFreesTheHatAndOneJustShortDoesNot() throws {
        let flat = try makeFlatRun()
        for onTheRight in [false, true] {
            var short = flat
            try blast(&short, gap: 4, onTheRight: onTheRight)
            XCTAssertTrue(short.witchBody.isHatWorn)

            var reached = flat
            try blast(&reached, gap: 3, onTheRight: onTheRight)
            XCTAssertFalse(reached.witchBody.isHatWorn)
        }
    }

    func testTheHatRestsOnTheSideAwayFromTheBlast() throws {
        let flat = try makeFlatRun()
        for onTheRight in [false, true] {
            var run = flat
            try blast(&run, gap: 3, onTheRight: onTheRight)
            for _ in 0..<240 { try idle(&run) }
            let lying = run.witchBody.hat.positions
            for _ in 0..<60 {
                try idle(&run)
                XCTAssertEqual(run.witchBody.hat.positions, lying)
            }

            XCTAssertFalse(run.witchBody.isHatWorn)
            for cell in lying.map(RagdollGeometry.cell) {
                XCTAssertFalse(isInBox(cell, of: run.character), "\(cell)")
                if onTheRight {
                    XCTAssertLessThan(cell.x, run.character.position.x)
                } else {
                    XCTAssertGreaterThanOrEqual(cell.x, run.character.position.x + FixtureCharacter.width)
                }
            }
        }
    }

    /// Her own bomb, dropped to the ground on her right.
    func testHerOwnBlastFreesTheHat() throws {
        let bomb = try XCTUnwrap(RecipeRegistry.blueprintById["bomb"])
        var run = try makeFlatRun()
        let spawn = run.character.position
        let x = spawn.x + FixtureCharacter.width + 2
        XCTAssertNotEqual(run.castSpell(blueprint: bomb, origin: CellPosition(x: x, y: spawn.y + 4),
                                        toward: CellPosition(x: x, y: spawn.y)), 0)
        var ticks = 0
        while run.witchBody.isHatWorn, ticks < 120 {
            try idle(&run)
            ticks += 1
        }
        XCTAssertFalse(run.witchBody.isHatWorn)
    }

    // MARK: - Coming back

    /// Walls all around her, so the hat never leaves her box.
    func testMeetingTheHatReturnsItFromTheThirtiethTickOnAndTheNextBlastFreesItAgain() throws {
        var run = try makeFlatRun()
        let spawn = run.character.position
        let left = spawn.x - 1
        let right = spawn.x + FixtureCharacter.width
        let top = spawn.y + FixtureCharacter.height
        var walls = (left...right).map { CellPosition(x: $0, y: top) }
        for y in spawn.y..<top { walls += [CellPosition(x: left, y: y), CellPosition(x: right, y: y)] }
        try paint(.solid, walls, in: &run)

        for round in 1...2 {
            forceHatOff(&run, at: spawn)
            for tick in 1...29 {
                try idle(&run)
                XCTAssertFalse(run.witchBody.isHatWorn, "round \(round), tick \(tick)")
            }
            try idle(&run)
            XCTAssertTrue(run.witchBody.isHatWorn, "round \(round)")
        }
        try blast(&run, gap: 3, onTheRight: false)
        XCTAssertFalse(run.witchBody.isHatWorn)
        XCTAssertEqual(run.witchBody.hat.discontinuityCount, 5)
    }

    func testAHatSheNeverMeetsReturnsAfterEighteenHundredTicks() throws {
        var run = try makeFlatRun()
        try blast(&run, gap: 3, onTheRight: false)
        XCTAssertFalse(run.witchBody.isHatWorn)
        for tick in 1...1799 {
            try idle(&run)
            guard !run.witchBody.isHatWorn else { return XCTFail("worn again after \(tick) ticks") }
        }
        try idle(&run)
        XCTAssertTrue(run.witchBody.isHatWorn)
        XCTAssertEqual(run.vitals.outcome, .playing)
    }

    /// A hat that lies chunks away from her, once in a chunk the world still
    /// simulates, once in a resident chunk past that region and once in one that
    /// is not resident. The far body itself is placed at her again by the tick.
    func testAHatOutsideTheSimulatedChunksReturns() throws {
        let size = SimulationGrid.chunkSize
        for radius in [StreamedWorld.simulatedRadius, StreamedWorld.wantedRadius] {
            loadedRadius = radius
            var run = try makeRun()
            let region = try XCTUnwrap(run.world.simulatedRegion)
            let position = run.character.position
            let inside = CellPosition(x: region.x.upperBound * size + size / 2, y: position.y)
            let outside = CellPosition(x: inside.x + size, y: position.y)
            XCTAssertTrue(region.contains(ChunkPosition(cell: inside)))
            XCTAssertFalse(region.contains(ChunkPosition(cell: outside)))
            XCTAssertEqual(run.world.isResident(ChunkPosition(cell: outside)), radius > StreamedWorld.simulatedRadius)

            for (far, returns) in [(inside, false), (outside, true)] {
                run.witchBody = WitchBody(at: far)
                forceHatOff(&run, at: far)
                try idle(&run)
                run.witchBody.assertRootFollows(run.character)
                XCTAssertEqual(run.witchBody.isHatWorn, returns, "at \(far), loaded radius \(radius)")
            }
        }
    }

    /// Blown over the edge of the resident chunks, the hat is never in a cell
    /// past it.
    func testFlyingToANonResidentChunkReturnsTheHat() throws {
        var run = try makeRun()
        let size = SimulationGrid.chunkSize
        let region = try XCTUnwrap(run.world.simulatedRegion)
        let edge = (region.x.upperBound + 1) * size
        let start = CellPosition(x: edge - 12, y: (region.y.upperBound - 1) * size + size / 2)
        var lane: [CellPosition] = []
        for x in (edge - 16)..<edge {
            for y in (start.y - 2)...(start.y + FixtureCharacter.height + 9) { lane.append(CellPosition(x: x, y: y)) }
        }
        try paint(.empty, lane, in: &run)
        XCTAssertEqual(run.world.simulatedRegion, region)
        XCTAssertFalse(run.world.isResident(ChunkPosition(cell: CellPosition(x: edge, y: start.y))))

        run.witchBody = WitchBody(at: start)
        forceHatOff(&run, at: start)
        var ticks = 0
        while !run.witchBody.isHatWorn, ticks < DetachedPiece.minimumTicksFree {
            for cell in run.witchBody.hat.positions.map(RagdollGeometry.cell) { XCTAssertLessThan(cell.x, edge) }
            run.stepWitchBody(before: run.character, after: run.character, horizontal: 0)
            ticks += 1
        }
        XCTAssertTrue(run.witchBody.isHatWorn)
        XCTAssertGreaterThan(ticks, 1)
        XCTAssertLessThan(ticks, DetachedPiece.minimumTicksFree)
    }

    func testEnteringASanctuaryReturnsTheHat() throws {
        let room = StreamedWorldGenerator(seed: Self.seed).sanctuaries[0]
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: room.crossingDepth - 60)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        var controller = DescentController(generator: run.world.generator)
        var outside = run.character
        while run.sanctuaryIndex == nil, run.currentTick < 400 {
            run.witchBody.returnHat()
            forceHatOff(&run, at: run.character.position)
            outside = run.character
            let input = controller.input(for: run.character)
            try run.advance(horizontal: input.horizontal, jump: input.jump, heldJump: input.heldJump) { camera.residency(focus: $0) }
            XCTAssertEqual(run.witchBody.isHatWorn, run.sanctuaryIndex != nil, "tick \(run.currentTick)")
        }
        XCTAssertEqual(run.sanctuaryIndex, 0)
        XCTAssertTrue(run.witchBody.isHatWorn)

        // Only the way in returns it: not a stay in the room, nor the way out.
        let inside = run.character
        forceHatOff(&run, at: inside.position)
        run.stepWitchBody(before: inside, after: inside, horizontal: 0)
        XCTAssertFalse(run.witchBody.isHatWorn)
        run.stepWitchBody(before: inside, after: outside, horizontal: 0)
        XCTAssertFalse(run.witchBody.isHatWorn)
        run.stepWitchBody(before: outside, after: inside, horizontal: 0)
        XCTAssertTrue(run.witchBody.isHatWorn)
    }

    func testRestartAndRestoreWearTheHat() throws {
        var run = try makeRun()
        forceHatOff(&run, at: run.character.position)
        let codec = StreamedRunCodec()
        let restored = try codec.decode(codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
        XCTAssertTrue(restored.witchBody.isHatWorn)
        XCTAssertTrue(try makeRun().witchBody.isHatWorn)
    }

    // MARK: - Determinism, death and saves

    /// The hat lies still before she walks to it.
    func testEqualRunsGiveEqualHatsOnEveryTick() throws {
        var run = try makeFlatRun()
        var twin = try makeFlatRun()
        var offTicks: [Int] = []
        var returnTicks: [Int] = []
        var restingTicks = 0
        for tick in 1...345 {
            let before = run.witchBody.hat
            if tick == 5 {
                let center = blastCenter(run, gap: 3, onTheRight: false)
                XCTAssertTrue(try run.enqueuePaintedBlast(center: center, radius: 3))
                XCTAssertTrue(try twin.enqueuePaintedBlast(center: center, radius: 3))
            }
            if tick == 310 { XCTAssertGreaterThanOrEqual(restingTicks, 60) }
            let input = CharacterInput(horizontal: (310...336).contains(tick) ? 1 : 0, jump: false, heldJump: false)
            try run.advance(input: input, residency: residency(focus:))
            try twin.advance(input: input, residency: residency(focus:))
            let hat = run.witchBody.hat
            XCTAssertEqual(hat.positions, twin.witchBody.hat.positions, "tick \(tick)")
            XCTAssertEqual(run.witchBody.isHatWorn, twin.witchBody.isHatWorn, "tick \(tick)")
            XCTAssertEqual(run.witchBody, twin.witchBody, "tick \(tick)")
            if hat.discontinuityCount != before.discontinuityCount {
                if hat.isFree { offTicks.append(tick) } else { returnTicks.append(tick) }
            }
            restingTicks = hat.isFree && hat.positions == before.positions ? restingTicks + 1 : 0
        }
        XCTAssertEqual(offTicks, [5])
        XCTAssertEqual(returnTicks.count, 1)
        XCTAssertTrue(returnTicks.allSatisfy((310...336).contains), "met on the walk: \(returnTicks)")
    }

    /// A creature's blast: a painted one does not hurt her in a streamed run.
    func testALethalBlastLeavesTheHatOffUntilTheCollapseIsOverWhileTheWorldGoesOn() throws {
        var run = try makeFlatRun(hasCreatures: true)
        let position = run.character.position
        XCTAssertNotEqual(run.testAddCreature(
            kind: .suicidegrub,
            position: CellPosition(x: position.x + FixtureCharacter.width + 1, y: position.y)), 0)
        var ticks = 0
        while run.creaturePopulation.queuedBlastCount == 0, ticks < 120 {
            try idle(&run)
            ticks += 1
        }
        XCTAssertGreaterThan(run.creaturePopulation.queuedBlastCount, 0)
        XCTAssertTrue(run.witchBody.isHatWorn)
        run.testSetHealth(24)
        try idle(&run)
        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertEqual(run.vitals.causeOfDeath, .explosion)
        XCTAssertFalse(run.witchBody.isHatWorn)
        let atDeath = run.witchBody.hat.positions
        let tick = run.currentTick

        for _ in 0..<WitchBody.maximumCollapseSteps { try idle(&run) }
        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertFalse(run.witchBody.isHatWorn)
        XCTAssertNotEqual(run.witchBody.hat.positions, atDeath)
        let body = run.witchBody

        for _ in 0..<60 { try idle(&run) }

        XCTAssertEqual(run.currentTick, tick + UInt64(WitchBody.maximumCollapseSteps) + 60)
        XCTAssertEqual(run.witchBody, body)
    }

    func testAHatThatIsOffChangesNoDigestAndNoSave() throws {
        var run = try makeFlatRun()
        // Built on its own, not copied from `run`, so the control does not rely on copy independence.
        var control = try makeFlatRun()
        forceHatOff(&run, at: run.character.position)
        let codec = StreamedRunCodec()
        for tick in 1...40 {
            try idle(&run)
            try idle(&control)
            XCTAssertFalse(run.witchBody.isHatWorn, "tick \(tick)")
            XCTAssertTrue(control.witchBody.isHatWorn)
            XCTAssertEqual(run.stateDigest, control.stateDigest, "tick \(tick)")
            XCTAssertEqual(try codec.encode(run, wands: .streamedRunStart(seed: run.seed)),
                           try codec.encode(control, wands: .streamedRunStart(seed: control.seed)), "tick \(tick)")
        }
    }
}
