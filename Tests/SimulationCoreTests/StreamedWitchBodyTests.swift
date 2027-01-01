import XCTest
@testable import SimulationCore

/// The witch's body of a `StreamedRun`.
final class StreamedWitchBodyTests: XCTestCase {
    /// The chunks kept loaded around the focus: only those a tick has to find
    /// resident, unless a test walks across a chunk border.
    private var loadedRadius = StreamedWorld.simulatedRadius

    /// The chunks a tick has to find resident.
    private func window(focus: CellPosition) -> ChunkRegion {
        StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
    }

    private func residency(focus: CellPosition) -> StreamedRun.Residency {
        let loaded = StreamedWorld.chunkWindow(around: focus, radius: loadedRadius)
        return (window(focus: focus),
                Dictionary(uniqueKeysWithValues: loaded.positions.map { ($0, ChunkPriority.critical) }))
    }

    private func makeRun() throws -> StreamedRun {
        try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, residency: residency(focus:))
    }

    private func advance(_ run: inout StreamedRun, _ input: CharacterInput) throws {
        try run.advance(input: input, residency: residency(focus:))
    }

    /// A run whose body turned left on the spawn pad and swings from a jump.
    private func makeJumpedRun() throws -> StreamedRun {
        var run = try makeRun()
        for tick in 1...12 {
            try advance(&run, CharacterInput(horizontal: -tick % 2, jump: tick == 4, heldJump: false))
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertEqual(run.witchBody.facing, .left)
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
            try advance(&run, CharacterInput(horizontal: 0, jump: false, heldJump: false))
        }
    }

    private func isResident(_ cell: CellPosition, in run: StreamedRun) -> Bool {
        run.world.isResident(ChunkPosition(cell: cell))
    }

    // MARK: - Ticks

    /// The spawn pad with a painted floor and a three-cell step to its right,
    /// the air above them cleared: the pad may stand beside a wall.
    func testScriptedRunsGiveIdenticalMovingJoints() throws {
        loadedRadius = StreamedWorld.wantedRadius
        var run = try makeRun()
        var twin = try makeRun()
        let spawn = run.character.position
        var ground: [CellPosition] = []
        var air: [CellPosition] = []
        for x in (spawn.x + FixtureCharacter.width)...(spawn.x + 36) {
            let top = x >= spawn.x + 10 ? spawn.y + 2 : spawn.y - 1
            for y in (spawn.y - 1)...top { ground.append(CellPosition(x: x, y: y)) }
            for y in (top + 1)...(spawn.y + FixtureCharacter.height + 15) { air.append(CellPosition(x: x, y: y)) }
        }
        for (material, cells) in [(Material.solid, ground), (.empty, air)] {
            try paint(material, cells, in: &run)
            try paint(material, cells, in: &twin)
        }
        XCTAssertEqual(run.character.position, spawn)

        var events = WitchBodyTrack.Events()
        let hairAtRest = run.witchBody.hairOffset
        var hairMoved = false
        for tick in 1...70 {
            let horizontal: Int
            switch tick {
            case 1...16: horizontal = 1
            case 17...21: horizontal = -1
            default: horizontal = 0
            }
            let input = CharacterInput(horizontal: horizontal, jump: tick == 24, heldJump: (24...36).contains(tick))
            let before = run.character
            try advance(&run, input)
            try advance(&twin, input)
            events.observe(before: before, after: run.character)
            hairMoved = hairMoved || run.witchBody.hairOffset != hairAtRest
            XCTAssertEqual(run.witchBody, twin.witchBody, "tick \(tick)")
            run.witchBody.assertRootFollows(run.character, "tick \(tick)")
        }

        events.assertAllHappened()
        XCTAssertTrue(hairMoved)
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertEqual(run.witchBody.facing, .left)
        XCTAssertEqual(run.witchBody.discontinuityCount, 1)
        XCTAssertNil(run.witchBody.lastError)
    }

    // MARK: - Edges of the resident chunks

    /// A box moved by hand from `path.first` on, one entry a tick. Free joints stay
    /// in resident cells; with the cave rule, which reads only the material, at
    /// least one leaves them.
    private func assertFreeJointsStayResident(along path: [CellPosition], horizontal: Int, in run: inout StreamedRun,
                                              file: StaticString = #filePath, line: UInt = #line) {
        run.witchBody.place(at: path[0])
        var control = run.witchBody
        var controlLeft = false
        for (from, to) in zip(path, path.dropFirst()) {
            let before = FixtureCharacter(position: from)
            let after = FixtureCharacter(position: to)
            run.stepWitchBody(before: before, after: after, horizontal: horizontal)
            control.advance(before: before, after: after, horizontal: horizontal,
                            isBlocked: { run.world.simulation.materialForGameplay(at: $0).blocksCharacter })
            for cell in run.witchBody.freeJointCells {
                XCTAssertTrue(isResident(cell, in: run), "box at \(to): \(cell)", file: file, line: line)
            }
            controlLeft = controlLeft || control.freeJointCells.contains { !isResident($0, in: run) }
        }
        XCTAssertTrue(controlLeft, "the control stays inside", file: file, line: line)
        XCTAssertEqual(run.witchBody.discontinuityCount, control.discontinuityCount, file: file, line: line)
    }

    func testFreeJointsStopAtTheEdgeOfANonResidentChunk() throws {
        var run = try makeRun()
        let window = window(focus: run.focus)
        let resident = run.residentChunks
        XCTAssertEqual(resident, Set(window.positions))
        let size = SimulationGrid.chunkSize
        /// The first column past the window.
        let rightEdge = (window.x.upperBound + 1) * size
        /// The lowest row of the window.
        let lowerEdge = window.y.lowerBound * size
        XCTAssertGreaterThan(rightEdge, 0)
        XCTAssertLessThan(lowerEdge, 0)

        // Lanes a box walks and falls along, with the cells its free joints reach.
        let walkY = (window.y.lowerBound + 1) * size + size / 2
        let fallX = window.x.lowerBound * size + size / 2
        var lane: [CellPosition] = []
        for x in (rightEdge - 20)..<rightEdge {
            for y in (walkY - 2)...(walkY + FixtureCharacter.height + 2) { lane.append(CellPosition(x: x, y: y)) }
        }
        for x in (fallX - 5)...(fallX + FixtureCharacter.width + 4) {
            for y in lowerEdge...(lowerEdge + 31) { lane.append(CellPosition(x: x, y: y)) }
        }
        // Rock first, in and around the lanes, so that no sand or liquid runs
        // into a lane while the rest of it is cleared.
        let rim = Set(lane.flatMap { cell in
            (-1...1).flatMap { dy in (-1...1).map { CellPosition(x: cell.x + $0, y: cell.y + dy) } }
        }).filter { isResident($0, in: run) }
        try paint(.solid, rim.sorted { ($0.y, $0.x) < ($1.y, $1.x) }, in: &run)
        try paint(.empty, lane, in: &run)

        XCTAssertEqual(run.residentChunks, resident)
        for cell in lane {
            XCTAssertFalse(StreamedRun.blocksWitchBody(cell, in: run.world), "\(cell)")
        }
        for y in (walkY - 2)...(walkY + FixtureCharacter.height + 2) {
            let outside = CellPosition(x: rightEdge, y: y)
            XCTAssertFalse(isResident(outside, in: run))
            XCTAssertTrue(StreamedRun.blocksWitchBody(outside, in: run.world), "\(outside)")
        }
        for x in (fallX - 5)...(fallX + FixtureCharacter.width + 4) {
            let outside = CellPosition(x: x, y: lowerEdge - 1)
            XCTAssertFalse(isResident(outside, in: run))
            XCTAssertTrue(StreamedRun.blocksWitchBody(outside, in: run.world), "\(outside)")
        }

        // Until the box centre is four cells past the edge.
        let walk = (0...13).map { CellPosition(x: rightEdge - 10 - FixtureCharacter.width / 2 + $0, y: walkY) }
        XCTAssertEqual(walk[13].x + FixtureCharacter.width / 2, rightEdge + 3)
        assertFreeJointsStayResident(along: walk, horizontal: 1, in: &run)
        let fall = (0...10).map { CellPosition(x: fallX, y: lowerEdge + 16 - FixtureCharacter.height / 2 - 2 * $0) }
        XCTAssertEqual(fall[10].y + FixtureCharacter.height / 2, lowerEdge - 4)
        assertFreeJointsStayResident(along: fall, horizontal: 0, in: &run)

        // A turn mirrors joints past the edge; the same step brings them back.
        let atEdge = FixtureCharacter(position: CellPosition(x: rightEdge - 1 - FixtureCharacter.width / 2, y: walkY))
        run.witchBody.place(at: atEdge.position)
        run.stepWitchBody(before: atEdge, after: atEdge, horizontal: 0)
        XCTAssertEqual(run.witchBody.facing, .right)
        let count = run.witchBody.discontinuityCount
        let rootX = run.witchBody.position(of: .root).x
        let mirrored = WitchBody.freeJoints.map { 2 * rootX - run.witchBody.position(of: $0).x }
        XCTAssertTrue(mirrored.contains { RagdollCollision.cell($0) >= rightEdge }, "\(mirrored)")

        run.stepWitchBody(before: atEdge, after: atEdge, horizontal: -1)

        XCTAssertEqual(run.witchBody.facing, .left)
        XCTAssertEqual(run.witchBody.discontinuityCount, count)
        for cell in run.witchBody.freeJointCells { XCTAssertTrue(isResident(cell, in: run), "\(cell)") }
    }

    // MARK: - Resets, death and failure

    func testTheTickThatKillsStillFollowsTheCharacter() throws {
        var run = try makeRun()
        let spawn = run.character.position
        // A floor to walk on: the spawn pad alone ends in a fall.
        let lane = (spawn.x - 8)...(spawn.x + 24)
        try paint(.solid, lane.map { CellPosition(x: $0, y: spawn.y - 1) }, in: &run)
        try paint(.empty, lane.flatMap { x in (spawn.y..<(spawn.y + FixtureCharacter.height + 3)).map { CellPosition(x: x, y: $0) } }, in: &run)
        run.testSetHealth(1)
        XCTAssertNotEqual(run.testAddCreature(
            kind: .crawler, position: CellPosition(x: spawn.x + FixtureCharacter.width + 4, y: spawn.y)), 0)
        var before = run.character
        for _ in 0..<WitchBodyTrack.ticks where run.vitals.outcome == .playing {
            before = run.character
            try advance(&run, CharacterInput(horizontal: 1, jump: false, heldJump: false))
        }

        XCTAssertEqual(run.vitals.outcome, .died)
        XCTAssertEqual(run.vitals.causeOfDeath, .contact)
        XCTAssertNotEqual(run.character.position, before.position)
        run.witchBody.assertRootFollows(run.character)
        XCTAssertEqual(run.witchBody.discontinuityCount, 1)
    }

    func testBothInitsShowTheIdlePose() throws {
        let fresh = try makeRun()
        fresh.witchBody.assertIsPlaced(at: fresh.character.position)
        XCTAssertEqual(fresh.witchBody.discontinuityCount, 1)

        let run = try makeJumpedRun()
        let codec = StreamedRunCodec()
        let restored = try codec.decode(codec.encode(run, wands: .streamedRunStart(seed: run.seed))).run
        XCTAssertEqual(restored.character.position, run.character.position)
        restored.witchBody.assertIsPlaced(at: restored.character.position)
        XCTAssertEqual(restored.witchBody.discontinuityCount, 1)
    }

    func testJointsStayFixedOnceTheCollapseIsOver() throws {
        var run = try makeJumpedRun()
        run.testDamage(1_000, cause: .explosion)
        XCTAssertEqual(run.vitals.outcome, .died)
        let atDeath = run.witchBody.positions

        for _ in 0..<WitchBody.maximumCollapseSteps {
            try advance(&run, CharacterInput(horizontal: 1, jump: true, heldJump: true))
        }
        XCTAssertTrue(run.isCollapseFinished)
        XCTAssertNotEqual(run.witchBody.positions, atDeath)
        let body = run.witchBody

        for _ in 0..<30 { try advance(&run, CharacterInput(horizontal: 1, jump: true, heldJump: true)) }

        XCTAssertEqual(run.witchBody, body)
        XCTAssertEqual(run.witchBody.positions.count, WitchRig.Joint.allCases.count)
    }

    func testForcedErrorLeavesDigestUnchanged() throws {
        var run = try makeJumpedRun()
        // Built on its own, not copied from `run`, so the control does not rely on copy independence.
        var control = try makeJumpedRun()
        run.witchBody.errorForTesting = .noDrivenJoint

        for tick in 1...10 {
            let input = CharacterInput(horizontal: 1, jump: tick == 5, heldJump: false)
            try advance(&run, input)
            try advance(&control, input)
            if tick == 1 {
                run.witchBody.assertIsPlaced(at: run.character.position)
                XCTAssertEqual(run.witchBody.discontinuityCount, control.witchBody.discontinuityCount + 1)
                XCTAssertEqual(run.witchBody.lastError, .noDrivenJoint)
            }
            XCTAssertEqual(run.character, control.character, "tick \(tick)")
            XCTAssertEqual(run.stateDigest, control.stateDigest, "tick \(tick)")
        }
        XCTAssertNil(control.witchBody.lastError)
        XCTAssertEqual(try StreamedRunCodec().encode(run, wands: .streamedRunStart(seed: run.seed)),
                       try StreamedRunCodec().encode(control, wands: .streamedRunStart(seed: control.seed)))
    }

    func testRejectedWorldStepLeavesTheRig() throws {
        var run = try makeJumpedRun()
        let body = run.witchBody
        let input = CharacterInput(horizontal: 1, jump: false, heldJump: false)

        XCTAssertThrowsError(try run.advance(input: input) { focus in
            let requested = residency(focus: focus)
            let x = requested.visible.x
            return (ChunkRegion(x: (x.lowerBound + 5)...(x.upperBound + 5), y: requested.visible.y),
                    requested.priorities)
        }) { error in
            guard case .invalidVisibleRegion = error as? StreamedWorldError else { return XCTFail("\(error)") }
        }

        XCTAssertEqual(run.witchBody, body)
    }
}
