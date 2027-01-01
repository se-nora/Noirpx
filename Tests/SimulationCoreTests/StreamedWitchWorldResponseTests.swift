import XCTest
@testable import SimulationCore

/// Blasts and currents pushing the witch's loose parts in a `StreamedRun`, whose
/// world goes on after her death.
final class StreamedWitchWorldResponseTests: XCTestCase {
    /// The chunks a tick has to find resident, and no others.
    private func residency(focus: CellPosition) -> StreamedRun.Residency {
        let window = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
        return (window, Dictionary(uniqueKeysWithValues: window.positions.map { ($0, ChunkPriority.critical) }))
    }

    private func advance(_ run: inout StreamedRun) throws {
        try run.advance(input: CharacterInput(horizontal: 0, jump: false, heldJump: false),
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

    /// A run on the spawn pad with flat ground and open air around it. Two of
    /// them are built each on its own, so a control does not rely on copy
    /// independence.
    private func makeFlatRun(workers: Int = 1, responds: Bool = true) throws -> StreamedRun {
        var run = try StreamedRun(seed: StreamedRunTests.seed, start: .spawnPad, workers: workers,
                                  residency: residency(focus:))
        run.testDisableCreatures()
        run.witchBody.respondsToWorld = responds
        let spawn = run.character.position
        let lane = (spawn.x - 30)...(spawn.x + FixtureCharacter.width + 29)
        try paint(.solid, lane.map { CellPosition(x: $0, y: spawn.y - 1) }, in: &run)
        try paint(.empty, lane.flatMap { x in (spawn.y..<(spawn.y + FixtureCharacter.height + 9)).map { CellPosition(x: x, y: $0) } }, in: &run)
        XCTAssertEqual(run.character.position, spawn)
        return run
    }

    private func kill(_ run: inout StreamedRun, file: StaticString = #filePath, line: UInt = #line) {
        run.testDamage(1_000, cause: .explosion)
        XCTAssertEqual(run.vitals.outcome, .died, file: file, line: line)
        run.witchBody.assertIsReadyToCollapse(file: file, line: line)
    }

    /// A blast within reach of her hem that does not reach her box.
    private func paintBlast(in run: inout StreamedRun) throws {
        let hem = RagdollGeometry.cell(run.witchBody.position(of: .hemBack))
        XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: hem.x - 6, y: hem.y), radius: 4))
    }

    /// A block of water just above her.
    private func paintWaterAbove(_ run: inout StreamedRun) throws {
        let position = run.character.position
        for x in (position.x - 4)..<(position.x + FixtureCharacter.width + 4) {
            for y in (position.y + FixtureCharacter.height)..<(position.y + FixtureCharacter.height + 8) {
                XCTAssertTrue(try run.paint(.water, at: CellPosition(x: x, y: y)))
            }
        }
    }

    private func hasFlow(at body: WitchBody, in run: StreamedRun) -> Bool {
        body.jointCells.contains { run.world.simulation.liquidVelocity(at: $0) != .zero }
    }

    // MARK: - Living

    func testABlastPushesTheLivingBody() throws {
        var run = try makeFlatRun()
        var off = try makeFlatRun(responds: false)

        try paintBlast(in: &run)
        try paintBlast(in: &off)
        // The tick of the blast pushes her; the joints move from the next one.
        for _ in 0..<2 {
            try advance(&run)
            try advance(&off)
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertNotEqual(run.witchBody.positions, off.witchBody.positions)
        XCTAssertEqual(run.stateDigest, off.stateDigest)
    }

    /// Without a blast, which would leave the hems apart for good.
    func testACurrentPushesTheLivingBody() throws {
        var run = try makeFlatRun()
        var off = try makeFlatRun(responds: false)
        XCTAssertEqual(run.witchBody.positions, off.witchBody.positions, "before the water")

        try paintWaterAbove(&run)
        try paintWaterAbove(&off)
        var isDrifting = false
        var differs = false
        for tick in 1...30 {
            try advance(&run)
            try advance(&off)
            let flows = hasFlow(at: run.witchBody, in: run)
            isDrifting = isDrifting || flows
            differs = differs || (flows && run.witchBody.positions != off.witchBody.positions)
            XCTAssertTrue(run.world.simulation.explosionDamageEvents.isEmpty, "tick \(tick)")
            XCTAssertEqual(run.stateDigest, off.stateDigest, "tick \(tick)")
        }
        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertTrue(isDrifting)
        XCTAssertTrue(differs)
    }

    // MARK: - Collapse

    func testALaterBlastMovesTheCollapsingBody() throws {
        var run = try makeFlatRun()
        var off = try makeFlatRun()
        try paintBlast(in: &run)
        try paintBlast(in: &off)
        kill(&run)
        kill(&off)
        off.witchBody.respondsToWorld = false

        try advance(&run)
        try advance(&off)

        XCTAssertFalse(run.world.simulation.explosionDamageEvents.isEmpty)
        XCTAssertNotEqual(run.witchBody.positions, off.witchBody.positions)
        XCTAssertEqual(run.stateDigest, off.stateDigest)
    }

    func testACurrentMovesTheCollapsingBody() throws {
        func makeDeadRun() throws -> StreamedRun {
            var run = try makeFlatRun()
            try paintWaterAbove(&run)
            kill(&run)
            return run
        }
        var run = try makeDeadRun()
        var off = try makeDeadRun()
        off.witchBody.respondsToWorld = false
        var differs = false

        while !run.isCollapseFinished {
            try advance(&run)
            try advance(&off)
            XCTAssertTrue(run.world.simulation.explosionDamageEvents.isEmpty)
            differs = differs || (hasFlow(at: run.witchBody, in: run) && run.witchBody.positions != off.witchBody.positions)
            XCTAssertEqual(run.stateDigest, off.stateDigest, "step \(run.witchBody.collapseSteps)")
        }

        XCTAssertTrue(differs)
    }

    func testAdvanceCollapseAlonePushesNothing() throws {
        var run = try makeFlatRun()
        try paintBlast(in: &run)
        kill(&run)
        try advance(&run)
        var off = run
        off.witchBody.respondsToWorld = false
        let events = run.world.simulation.explosionDamageEvents
        XCTAssertFalse(run.isCollapseFinished)
        XCTAssertTrue(run.witchBody.positions.contains { position in
            events.contains { WitchBody.blastPushVelocity(at: position, from: $0) != RagdollVector(x: 0, y: 0) }
        }, "the leftover blast still reaches her")

        run.advanceCollapse()
        off.advanceCollapse()

        XCTAssertEqual(run.witchBody.positions, off.witchBody.positions)
    }

    // MARK: - Determinism

    func testTheResponseChangesNoDigestSaveOrCount() throws {
        var run = try makeFlatRun()
        var off = try makeFlatRun(responds: false)
        try paintBlast(in: &run)
        try paintBlast(in: &off)
        try paintWaterAbove(&run)
        try paintWaterAbove(&off)
        let codec = StreamedRunCodec()
        var differs = false

        for tick in 1...30 {
            try advance(&run)
            try advance(&off)
            differs = differs || run.witchBody.positions != off.witchBody.positions
            XCTAssertEqual(run.stateDigest, off.stateDigest, "tick \(tick)")
            XCTAssertEqual(try codec.encode(run, wands: .streamedRunStart(seed: run.seed)),
                           try codec.encode(off, wands: .streamedRunStart(seed: off.seed)), "tick \(tick)")
            XCTAssertEqual(run.witchBody.discontinuityCount, off.witchBody.discontinuityCount, "tick \(tick)")
        }

        XCTAssertEqual(run.vitals.outcome, .playing)
        XCTAssertTrue(differs)
    }

    func testWorkerCountsGiveEqualJoints() throws {
        func joints(workers: Int) throws -> [[FixedPoint]] {
            var run = try makeFlatRun(workers: workers)
            try paintBlast(in: &run)
            try paintWaterAbove(&run)
            var frames: [[FixedPoint]] = []
            for _ in 0..<30 {
                try advance(&run)
                frames.append(run.witchBody.positions)
            }
            return frames
        }

        XCTAssertEqual(try joints(workers: 1), try joints(workers: 4))
    }

    // MARK: - Residency

    func testANonResidentChunkHasNoCurrent() throws {
        var run = try makeFlatRun()
        try paintWaterAbove(&run)
        var flowing: CellPosition?
        let position = run.character.position
        for _ in 0..<30 where flowing == nil {
            try advance(&run)
            flowing = ((position.x - 10)..<(position.x + 17)).lazy
                .flatMap { x in (position.y..<(position.y + 24)).lazy.map { CellPosition(x: x, y: $0) } }
                .first { run.world.simulation.liquidVelocity(at: $0) != .zero }
        }
        let resident = try XCTUnwrap(flowing)
        XCTAssertNotEqual(StreamedRun.witchBodyFlow(at: resident, in: run.world), .zero)

        let window = StreamedWorld.chunkWindow(around: run.focus, radius: StreamedWorld.simulatedRadius)
        let outside = CellPosition(x: (window.x.upperBound + 1) * SimulationGrid.chunkSize, y: resident.y)
        XCTAssertFalse(run.world.isResident(ChunkPosition(cell: outside)))
        XCTAssertEqual(StreamedRun.witchBodyFlow(at: outside, in: run.world), .zero)
    }
}
