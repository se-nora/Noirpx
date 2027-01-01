import XCTest
import GamePresentation
@testable import SimBenchmark
@testable import SimulationCore

/// The collapse of the witch's body in a dead `StreamedRun`, whose world goes on.
final class StreamedWitchCollapseTests: XCTestCase {
    /// The chunks a tick has to find resident, and no others.
    private func residency(focus: CellPosition) -> StreamedRun.Residency {
        let window = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
        return (window, Dictionary(uniqueKeysWithValues: window.positions.map { ($0, ChunkPriority.critical) }))
    }

    private func advance(_ run: inout StreamedRun, horizontal: Int = 0, jump: Bool = false) throws {
        try run.advance(input: CharacterInput(horizontal: horizontal, jump: jump, heldJump: false),
                        residency: residency(focus:))
    }

    /// Paints `cells` with `material`, as many a tick as the world accepts.
    private func paint(_ material: Material, _ cells: [CellPosition], in run: inout StreamedRun) throws {
        var remaining = cells[...]
        while !remaining.isEmpty {
            for cell in remaining.prefix(Simulation.maxSpellCommandsPerTick) {
                XCTAssertTrue(try run.paint(material, at: cell), "\(cell)")
            }
            remaining = remaining.dropFirst(Simulation.maxSpellCommandsPerTick)
            try advance(&run)
        }
    }

    /// A run on the spawn pad with flat ground and open air around it.
    private func makeFlatRun(hasCreatures: Bool = false) throws -> StreamedRun {
        var run = try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, residency: residency(focus:))
        if !hasCreatures { run.testDisableCreatures() }
        let spawn = run.character.position
        let lane = (spawn.x - 30)...(spawn.x + FixtureCharacter.width + 29)
        try paint(.solid, lane.map { CellPosition(x: $0, y: spawn.y - 1) }, in: &run)
        try paint(.empty, lane.flatMap { x in (spawn.y..<(spawn.y + FixtureCharacter.height + 9)).map { CellPosition(x: x, y: $0) } }, in: &run)
        XCTAssertEqual(run.character.position, spawn)
        return run
    }

    private func forceHatOff(_ run: inout StreamedRun, file: StaticString = #filePath, line: UInt = #line) {
        let position = run.character.position
        XCTAssertTrue(run.witchBody.forceHatOffForTesting(
            at: position, awayFrom: CellPosition(x: position.x - 4, y: position.y)), file: file, line: line)
    }

    private func kill(_ run: inout StreamedRun, file: StaticString = #filePath, line: UInt = #line) {
        run.testDamage(1_000, cause: .explosion)
        XCTAssertEqual(run.vitals.outcome, .died, file: file, line: line)
        run.witchBody.assertIsReadyToCollapse(file: file, line: line)
    }

    // MARK: - Determinism

    func testTwoRunsCollapseIdentically() throws {
        func makeDeadRun() throws -> StreamedRun {
            var run = try makeFlatRun()
            for tick in 1...12 { try advance(&run, horizontal: -1, jump: tick == 6) }
            forceHatOff(&run)
            kill(&run)
            return run
        }
        var run = try makeDeadRun()
        var twin = try makeDeadRun()

        for step in 1...WitchBody.maximumCollapseSteps {
            let before = run.witchBody.positions
            try advance(&run)
            try advance(&twin, horizontal: 1, jump: true)
            XCTAssertEqual(run.witchBody, twin.witchBody, "step \(step)")
            if step == 1 { XCTAssertNotEqual(run.witchBody.positions, before) }
        }

        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertGreaterThan(run.witchBody.collapseSteps, 1)
    }

    func testTheCollapseChangesNoStreamedDigestOrSave() throws {
        /// Dead beside a pile of sand that is still coming down.
        func makeDeadRun() throws -> StreamedRun {
            var run = try makeFlatRun()
            let position = run.character.position
            try paint(.sand, (8..<18).flatMap { y in
                (1..<4).map { CellPosition(x: position.x + FixtureCharacter.width + $0, y: position.y + y) }
            }, in: &run)
            kill(&run)
            return run
        }
        var run = try makeDeadRun()
        // Built on its own, not copied from `run`, so the control does not rely on copy independence.
        var control = try makeDeadRun()
        // A body that was only placed has no pose to release: it stays where it is.
        control.witchBody = WitchBody(at: control.character.position)
        let still = control.witchBody.positions
        let codec = StreamedRunCodec()

        var steps = 0
        while !run.isCollapseFinished {
            try advance(&run)
            try advance(&control)
            steps += 1
            XCTAssertEqual(run.stateDigest, control.stateDigest, "step \(steps)")
            XCTAssertEqual(run.character, control.character)
            XCTAssertEqual(run.vitals, control.vitals)
            XCTAssertEqual(try codec.encode(run, wands: .streamedRunStart(seed: run.seed)),
                           try codec.encode(control, wands: .streamedRunStart(seed: control.seed)), "step \(steps)")
        }
        XCTAssertGreaterThan(steps, 1)
        XCTAssertEqual(control.witchBody.positions, still)
        XCTAssertNotEqual(run.witchBody.positions, still)
    }

    // MARK: - Death

    /// A run that has just died of `cause`: the next tick releases the body, once.
    private func assertReleasesOnce(_ run: inout StreamedRun, cause: PlayerVitals.DamageCause,
                                    file: StaticString = #filePath, line: UInt = #line,
                                    residency: (CellPosition) -> StreamedRun.Residency) throws {
        XCTAssertEqual(run.vitals.outcome, .died, file: file, line: line)
        XCTAssertEqual(run.vitals.causeOfDeath, cause, file: file, line: line)
        let placements = run.witchBody.discontinuityCount
        run.witchBody.assertIsReadyToCollapse(file: file, line: line)

        try run.advance(horizontal: 0, jump: false, residency: residency)

        run.witchBody.assertIsReleased(file: file, line: line)
        try run.advance(horizontal: 0, jump: false, residency: residency)
        XCTAssertFalse(run.witchBody.hasPoseToRelease, file: file, line: line)
        XCTAssertEqual(run.witchBody.discontinuityCount, placements, file: file, line: line)
    }

    func testStreamedDeathReleasesOnce() throws {
        for (kind, cause) in [(Creature.Kind.crawler, PlayerVitals.DamageCause.contact), (.suicidegrub, .explosion)] {
            var run = try makeFlatRun(hasCreatures: true)
            let position = run.character.position
            XCTAssertNotEqual(run.testAddCreature(
                kind: kind, position: CellPosition(x: position.x + FixtureCharacter.width + 1, y: position.y)), 0)
            run.testSetHealth(1)
            var ticks = 0
            while run.vitals.outcome == .playing, ticks < 240 {
                try advance(&run)
                ticks += 1
            }
            try assertReleasesOnce(&run, cause: cause, residency: residency(focus:))
        }

        var burnt = try makeFlatRun()
        burnt.testSetHealth(1)
        let position = burnt.character.position
        for y in 0..<FixtureCharacter.height {
            for x in 0..<FixtureCharacter.width {
                XCTAssertTrue(try burnt.paint(.lava, at: CellPosition(x: position.x + x, y: position.y + y)))
            }
        }
        try advance(&burnt)
        try assertReleasesOnce(&burnt, cause: .lava, residency: residency(focus:))

        var camera = StreamedRunCamera()
        var fallen = try makeLandedRun(camera: &camera)
        try assertReleasesOnce(&fallen, cause: .fallDamage) { camera.residency(focus: $0) }
    }

    /// A run at one hit point that fell down a painted shaft onto a slab.
    /// `camera` streams the run.
    private func makeLandedRun(camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: StreamedRunTests.seed, start: .corridor(depth: 1_000)) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        run.testSetHealth(1)
        let slabY = run.spawn.y - 37
        let left = run.spawn.x - 3
        let right = run.spawn.x + FixtureCharacter.width + 2
        for y in slabY..<run.spawn.y {
            for x in left...right {
                let isWall = y == slabY || x == left || x == right
                XCTAssertTrue(try run.paint(isWall ? .solid : .empty, at: CellPosition(x: x, y: y)))
            }
        }
        for _ in 0..<120 where run.vitals.outcome == .playing {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertEqual(run.character.position, CellPosition(x: run.spawn.x, y: slabY + 1))
        return run
    }

    // MARK: - Collision

    /// A box moved by hand along `path`, then dead at its end with the hat just off.
    /// No joint leaves the resident cells; with the cave rule, which reads only the
    /// material, at least one does.
    private func assertCollapseStaysResident(along path: [CellPosition], horizontal: Int, in start: StreamedRun,
                                             file: StaticString = #filePath, line: UInt = #line) {
        var run = start
        run.witchBody.place(at: path[0])
        for (from, to) in zip(path, path.dropFirst()) {
            run.stepWitchBody(before: FixtureCharacter(position: from), after: FixtureCharacter(position: to),
                              horizontal: horizontal)
        }
        let end = path[path.count - 1]
        XCTAssertTrue(run.witchBody.forceHatOffForTesting(at: end, awayFrom: CellPosition(x: end.x - 4, y: end.y)),
                      file: file, line: line)
        kill(&run, file: file, line: line)
        var control = run.witchBody
        var controlLeft = false
        func isResident(_ cell: CellPosition) -> Bool { run.world.isResident(ChunkPosition(cell: cell)) }

        while !run.isCollapseFinished {
            run.advanceCollapse()
            control.collapse(floorY: StreamedWorld.worldCells.minY, isBlocked: {
                run.world.simulation.materialForGameplay(at: $0).blocksCharacter
            })
            for cell in run.witchBody.jointCells + run.witchBody.hat.jointCells {
                XCTAssertTrue(isResident(cell), "step \(run.witchBody.collapseSteps): \(cell)", file: file, line: line)
            }
            controlLeft = controlLeft || control.jointCells.contains { !isResident($0) }
        }

        XCTAssertGreaterThan(run.witchBody.collapseSteps, 1, file: file, line: line)
        XCTAssertTrue(controlLeft, "the control stays inside", file: file, line: line)
        XCTAssertFalse(run.witchBody.isHatWorn, "an edge does not return the hat", file: file, line: line)
    }

    func testNoJointEntersAChunkThatIsNotResident() throws {
        var run = try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, residency: residency(focus:))
        let window = StreamedWorld.chunkWindow(around: run.focus, radius: StreamedWorld.simulatedRadius)
        XCTAssertEqual(run.residentChunks, Set(window.positions))
        let size = SimulationGrid.chunkSize
        /// The first column past the window.
        let rightEdge = (window.x.upperBound + 1) * size
        /// The lowest row of the window.
        let lowerEdge = window.y.lowerBound * size

        // Lanes a box walks and falls along, with room for the joints and the hat.
        let walkY = (window.y.lowerBound + 1) * size + size / 2
        let fallX = window.x.lowerBound * size + size / 2
        try paint(.empty, ((rightEdge - 20)..<rightEdge).flatMap { x in
            ((walkY - 2)...(walkY + FixtureCharacter.height + 5)).map { CellPosition(x: x, y: $0) }
        } + ((fallX - 4)...(fallX + FixtureCharacter.width + 7)).flatMap { x in
            (lowerEdge...(lowerEdge + FixtureCharacter.height + 15)).map { CellPosition(x: x, y: $0) }
        }, in: &run)
        XCTAssertEqual(run.residentChunks, Set(window.positions))

        // Until the box is a cell away from the edge, at a cell a tick.
        assertCollapseStaysResident(along: (0...8).map { CellPosition(x: rightEdge - FixtureCharacter.width - 9 + $0, y: walkY) },
                                    horizontal: 1, in: run)
        assertCollapseStaysResident(along: (0...5).map { CellPosition(x: fallX, y: lowerEdge + 12 - 2 * $0) },
                                    horizontal: 0, in: run)
    }

    // MARK: - Hat

    /// A blast beside her in the tick after her death leaves the hat on.
    func testABlastEventLeavesTheHatOn() throws {
        var run = try makeFlatRun()
        let position = run.character.position
        XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: position.x - 3, y: position.y + 5), radius: 3))
        var living = run
        try advance(&living)
        XCTAssertFalse(living.witchBody.isHatWorn, "the blast takes the hat off a living witch")
        kill(&run)
        let hat = run.witchBody.hat
        XCTAssertTrue(run.witchBody.isHatWorn)

        while !run.isCollapseFinished { try advance(&run) }

        XCTAssertGreaterThan(run.witchBody.collapseSteps, 1)
        XCTAssertEqual(run.witchBody.hat, hat)
    }

    // MARK: - The step on its own

    func testAdvanceCollapseLeavesTheStreamedWorldAlone() throws {
        var run = try makeFlatRun()
        let living = run.witchBody
        run.advanceCollapse()
        XCTAssertEqual(run.witchBody, living, "nothing collapses while she lives")
        kill(&run)
        let body = run.witchBody
        let digest = run.stateDigest
        let tick = run.currentTick
        let snapshotDigest = run.world.simulation.snapshot.digest
        let resident = run.residentChunks
        let character = run.character

        while !run.isCollapseFinished { run.advanceCollapse() }

        XCTAssertNotEqual(run.witchBody.positions, body.positions)
        XCTAssertEqual(run.stateDigest, digest)
        XCTAssertEqual(run.currentTick, tick)
        XCTAssertEqual(run.world.simulation.snapshot.digest, snapshotDigest)
        XCTAssertEqual(run.residentChunks, resident)
        XCTAssertEqual(run.character, character)
    }

    /// Nothing else holds the body, so the steps change it in place.
    func testACollapseStepAllocatesNothing() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        func makeDeadRun() throws -> StreamedRun {
            var run = try makeFlatRun()
            forceHatOff(&run)
            kill(&run)
            return run
        }
        var warmUp = try makeDeadRun()
        while !warmUp.isCollapseFinished { warmUp.advanceCollapse() }

        var run = try makeDeadRun()
        let count = try meter.count { while !run.isCollapseFinished { run.advanceCollapse() } }

        XCTAssertEqual(count.callingThread, 0)
        XCTAssertGreaterThan(run.witchBody.collapseSteps, 1)
        XCTAssertFalse(run.witchBody.isHatWorn)
        XCTAssertEqual(run.witchBody, warmUp.witchBody)
    }
}
