import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Ticks each reduced dense scene runs in the per-tick worker-count comparison.
private let reducedDenseSceneTicks = 60

/// Two by three chunks around the origin: cells x -64..<64, y -128..<64. The
/// reduced scenes straddle the chunk seams at x = 0 and y = -64 and settle on
/// the region's lower edge.
private let reducedDenseRegion = ChunkRegion(x: -1...0, y: -2...0)

final class PhasedScheduleTests: XCTestCase {
    /// One rectangle of material placed at tick 1.
    private struct Fill {
        let material: Material
        let x: Range<Int>
        let y: Range<Int>
    }

    // MARK: - Schedule values

    func testPhasedWorkerCountOutsideOneToSixtyFourIsRejected() throws {
        for workers in [Int.min, -1, 0, SimulationSchedule.maximumWorkerCount + 1, Int.max] {
            XCTAssertThrowsError(try SimulationSchedule.phased(workers: workers), "workers \(workers)") { error in
                XCTAssertEqual(error as? SimulationError, .invalidWorkerCount(workers))
            }
        }
        XCTAssertEqual(SimulationSchedule.maximumWorkerCount, 64)
        XCTAssertEqual(try SimulationSchedule.phased(workers: 1).phasedWorkerCount, 1)
        XCTAssertEqual(try SimulationSchedule.phased(workers: SimulationSchedule.maximumWorkerCount).phasedWorkerCount,
                       SimulationSchedule.maximumWorkerCount)
        XCTAssertEqual(SimulationSchedule.singleWorker.phasedWorkerCount, 1)
        XCTAssertEqual(SimulationSchedule.singleWorker, try .phased(workers: 1))
        XCTAssertEqual(Simulation(seed: 1).schedule, .singleWorker)
    }

    /// Every session the app and the tests start without naming a schedule
    /// runs the phased pass on one inline worker.
    func testDefaultSessionsUseOneInlineWorker() throws {
        let simulation = Simulation(seed: 1)
        XCTAssertEqual(simulation.schedule, .singleWorker)
        XCTAssertEqual(simulation.schedule.phasedWorkerCount, 1)

        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        XCTAssertEqual(run.schedule, .singleWorker)
        XCTAssertEqual(run.schedule.phasedWorkerCount, 1)
        try run.advance(horizontal: 1, jump: false)

        let codec = SaveCodec()
        let restored = try CaveRun.restore(from: try codec.decodeRun(try codec.encodeRun(run)))
        XCTAssertEqual(restored.schedule, .singleWorker)
        XCTAssertEqual(restored.schedule.phasedWorkerCount, 1)
    }

    // MARK: - Worker-count independence

    func testOneTwoAndFourWorkersPublishTheSameDigestEveryTickOnReducedSandAvalanche() throws {
        try assertWorkerCountsAgreeEveryTick(seed: 1001, fills: [
            Fill(material: .sand, x: -32..<32, y: -64..<64),
        ])
    }

    func testOneTwoAndFourWorkersPublishTheSameDigestEveryTickOnReducedWaterOilPool() throws {
        try assertWorkerCountsAgreeEveryTick(seed: 1002, fills: [
            Fill(material: .oil, x: -48..<48, y: -128 ..< -104),
            Fill(material: .water, x: -48..<48, y: -104 ..< -80),
        ])
    }

    /// Water falls onto an oil layer and sinks through it, so liquid moves in
    /// every measured tick; eight workers split the phases finer than four.
    func testOneTwoFourAndEightWorkersPublishTheSameFlowFieldEveryTickOnReducedWaterIntoOil() throws {
        try assertWorkerCountsAgreeEveryTick(seed: 1009, workerCounts: [1, 2, 4, 8], fills: [
            Fill(material: .oil, x: -64..<64, y: -128 ..< -112),
            Fill(material: .water, x: -32..<32, y: 0..<32),
        ]) { simulation in
            XCTAssertFalse(simulation.chunkFlows.isEmpty, "liquid must move in every measured tick")
        }
    }

    /// Lava falls into a water pool and keeps boiling it across the chunk seam at
    /// x = 0 (both fills lie in chunk row -2) while it spends heat, so quenches
    /// happen on every worker count.
    func testOneTwoFourAndEightWorkersPublishTheSameDigestEveryTickOnLavaPouredIntoWater() throws {
        var inspectCalls = 0
        var steamCells = 0
        var spentLavaCells = 0
        try assertWorkerCountsAgreeEveryTick(seed: 1010, workerCounts: [1, 2, 4, 8], fills: [
            Fill(material: .water, x: -48..<48, y: -128 ..< -112),
            Fill(material: .lava, x: -8..<8, y: -108 ..< -104),
        ]) { simulation in
            inspectCalls += 1
            guard inspectCalls == reducedDenseSceneTicks else { return }
            let spentEnergy = ThermalCellState.freshLavaEnergy - ThermalCellState.waterBoilPrice
            for y in -128 ..< 64 {
                for x in -64..<64 {
                    let position = CellPosition(x: x, y: y)
                    switch simulation.material(at: position) {
                    case .steam:
                        steamCells += 1
                    case .lava:
                        if let state = try? simulation.thermalState(at: position),
                           state.lavaEnergyAboveHardening <= spentEnergy {
                            spentLavaCells += 1
                        }
                    default:
                        break
                    }
                }
            }
        }
        XCTAssertEqual(inspectCalls, reducedDenseSceneTicks)
        XCTAssertGreaterThan(steamCells, 0, "the pour must boil water into steam")
        XCTAssertGreaterThan(spentLavaCells, 0, "some lava must have paid for a quench and still flow")
    }

    func testOneTwoAndFourWorkersPublishTheSameDigestEveryTickOnReducedFireOilBurn() throws {
        try assertWorkerCountsAgreeEveryTick(seed: 1003, fills: [
            Fill(material: .oil, x: -48..<48, y: -128 ..< -96),
            Fill(material: .fire, x: -48..<48, y: -96 ..< -95),
        ])
    }

    /// Gunpowder straddling the x = 0 and y = -64 seams under a fire line:
    /// explosions requested by units of several tiles in one phase must reach
    /// the explosion pass in the same order for every worker count.
    func testOneTwoAndFourWorkersAgreeEveryTickAcrossChunkSeamsWithExplosions() throws {
        var explosionTicks = 0
        try assertWorkerCountsAgreeEveryTick(seed: 1004, fills: [
            Fill(material: .oil, x: -56..<56, y: -128 ..< -112),
            Fill(material: .gunpowder, x: -40..<40, y: -88 ..< -40),
            Fill(material: .fire, x: -40..<40, y: -40 ..< -39),
        ]) { simulation in
            let snapshot = simulation.snapshot
            if snapshot.blastFlash.tick == snapshot.tick && !snapshot.blastFlash.cells.isEmpty {
                explosionTicks += 1
            }
        }
        XCTAssertGreaterThan(explosionTicks, 0, "the scene must explode at least once")
    }

    /// A gunpowder pocket in rock beside a sanctuary wall, lit from above:
    /// planned blasts that the wall shadows and that crumble the rock rim
    /// into sand must leave every worker count with the same world.
    func testOneTwoAndFourWorkersAgreeEveryTickOnBlastInRockBesideWall() throws {
        var explosionTicks = 0
        var sandNearPocket = 0
        var changedBehindWall = 0
        try assertWorkerCountsAgreeEveryTick(seed: 1005, fills: [
            Fill(material: .solid, x: -48..<4, y: -112 ..< -72),
            Fill(material: .solid, x: -48..<4, y: -59 ..< -16),
            Fill(material: .solid, x: -48 ..< -8, y: -72 ..< -59),
            Fill(material: .solid, x: 5..<48, y: -112 ..< -16),
            Fill(material: .sanctuaryWall, x: 4..<5, y: -112 ..< -16),
            Fill(material: .gunpowder, x: -8..<4, y: -72 ..< -60),
            Fill(material: .fire, x: -8..<4, y: -60 ..< -59),
        ]) { simulation in
            let snapshot = simulation.snapshot
            if snapshot.blastFlash.tick == snapshot.tick && !snapshot.blastFlash.cells.isEmpty {
                explosionTicks += 1
            }
            sandNearPocket = 0
            for y in -76 ..< -56 {
                for x in -12..<8 where simulation.material(at: CellPosition(x: x, y: y)) == .sand {
                    sandNearPocket += 1
                }
            }
            for y in -112 ..< -16 {
                for x in 5..<48 where simulation.material(at: CellPosition(x: x, y: y)) != .solid {
                    changedBehindWall += 1
                }
            }
        }
        XCTAssertGreaterThan(explosionTicks, 0, "the scene must explode at least once")
        XCTAssertGreaterThan(sandNearPocket, 0, "the blast rim must crumble rock into sand")
        XCTAssertEqual(changedBehindWall, 0, "the rock behind the wall stays whole on every tick")
    }

    /// A Cave Run driven by a fixed input script (movement, jumps and painted
    /// water, sand, gunpowder and fire next to the character) publishes the
    /// same session digest on one and four workers after every tick.
    func testOneAndFourWorkersAgreeEveryTickOnScriptedCaveRun() throws {
        let schedules = [try SimulationSchedule.phased(workers: 1), try SimulationSchedule.phased(workers: 4)]
        var runs = try schedules.map { try CaveRun(seed: DailyWorld.seed, width: 256, height: 128, schedule: $0) }
        XCTAssertEqual(runs[1].sessionDigest, runs[0].sessionDigest, "after world stamping")
        let initialDigest = runs[0].simulation.snapshot.digest
        for tick in 1...150 {
            for index in runs.indices {
                try advanceScriptedCaveTick(&runs[index], tick: tick)
            }
            guard runs[1].sessionDigest == runs[0].sessionDigest,
                  runs[1].simulation.snapshot.digest == runs[0].simulation.snapshot.digest,
                  runs[1].character.position == runs[0].character.position,
                  runs[1].outcome == runs[0].outcome else {
                XCTFail("one and four workers diverge at scripted tick \(tick)")
                return
            }
        }
        XCTAssertNotEqual(runs[0].simulation.snapshot.digest, initialDigest, "the script must change the world")
    }

    /// One tick of the Cave Run input script: walk in a repeating pattern,
    /// jump every 23 ticks, and paint a 6 x 6 block of material beside the
    /// character on a few ticks.
    private func advanceScriptedCaveTick(_ run: inout CaveRun, tick: Int) throws {
        let paints: [Int: Material] = [10: .water, 30: .sand, 55: .gunpowder, 56: .fire, 80: .oil, 81: .fire]
        if let material = paints[tick] {
            let origin = run.character.position
            for dy in 12..<18 {
                for dx in 6..<12 {
                    try run.paint(material, at: CellPosition(x: origin.x + dx, y: origin.y + dy))
                }
            }
        }
        let horizontal = tick % 40 < 15 ? 1 : (tick % 40 < 25 ? 0 : -1)
        try run.advance(horizontal: horizontal, jump: tick % 23 == 0)
    }

    /// Builds the same world under each worker count and requires equal
    /// snapshot digests after setup, equal snapshot digests and liquid flow
    /// fields after every measured tick, a raw dirty
    /// set equal to the published dirty plus removed chunks after every tick,
    /// a digest that changes while measured, and material accesses within the
    /// reach. `inspect` sees the first worker count's simulation after every
    /// tick.
    private func assertWorkerCountsAgreeEveryTick(seed: UInt64, workerCounts: [Int] = [1, 2, 4], fills: [Fill],
                                                  file: StaticString = #filePath, line: UInt = #line,
                                                  inspect: (Simulation) -> Void = { _ in }) throws {
        var simulations = try workerCounts.map { workers in
            var simulation = Simulation(seed: seed, schedule: try .phased(workers: workers))
            simulation.auditsPhasedReach = true
            try place(fills, into: &simulation)
            return simulation
        }
        let initialDigest = simulations[0].snapshot.digest
        for index in simulations.indices.dropFirst() {
            XCTAssertEqual(simulations[index].snapshot.digest, initialDigest,
                           "\(workerCounts[index]) workers after setup", file: file, line: line)
        }
        var maxObservedReach = 0
        for tick in 1...reducedDenseSceneTicks {
            for index in simulations.indices {
                try simulations[index].advance(activeChunks: reducedDenseRegion)
                maxObservedReach = max(maxObservedReach, simulations[index].phasedDiagnostics.maxObservedReach)
            }
            inspect(simulations[0])
            for index in simulations.indices {
                let incremental = simulations[index].incrementalSnapshot
                guard simulations[index].dirtyChunkCount == incremental.dirty.count + incremental.removed.count else {
                    XCTFail("\(workerCounts[index]) workers: raw dirty set differs from published dirty plus removed "
                            + "at measured tick \(tick)", file: file, line: line)
                    return
                }
            }
            for index in simulations.indices.dropFirst()
            where simulations[index].snapshot.digest != simulations[0].snapshot.digest {
                XCTFail("\(workerCounts[index]) workers differ from \(workerCounts[0]) at measured tick \(tick)",
                        file: file, line: line)
                return
            }
            for index in simulations.indices.dropFirst()
            where simulations[index].snapshot.chunkFlows != simulations[0].snapshot.chunkFlows {
                XCTFail("\(workerCounts[index]) workers publish a flow field different from \(workerCounts[0]) "
                        + "at measured tick \(tick)", file: file, line: line)
                return
            }
        }
        XCTAssertNotEqual(simulations[0].snapshot.digest, initialDigest, "must change while measured",
                          file: file, line: line)
        XCTAssertGreaterThan(maxObservedReach, 0, "the reach audit must record accesses", file: file, line: line)
        XCTAssertLessThanOrEqual(maxObservedReach, PhasedChunkTable.maximumReach,
                                 "a cell reached beyond the phased reach", file: file, line: line)
    }

    /// Enqueues `fills` for tick 1 and runs that tick.
    private func place(_ fills: [Fill], into simulation: inout Simulation) throws {
        for fill in fills {
            for y in fill.y {
                for x in fill.x {
                    try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: y),
                                                             material: fill.material))
                }
            }
        }
        try simulation.advance()
    }

    // MARK: - Chunk table safety

    /// Isolated cells on chunk corners each need three missing neighbours as
    /// provisional entries, far more in one tick than the recycle pool keeps.
    /// The falling sand grains commit their provisional chunks, the resting
    /// solid cells return theirs to the pool, and the raw dirty set never
    /// holds a position that is neither published dirty nor removed.
    func testMoreProvisionalChunksThanThePoolKeepsAreAllocatedInOneTick() throws {
        let sandChunkRows = [-6, -4, -2]
        let solidChunkRows = [0, 2, 4, 6]
        let chunkColumns = Array(stride(from: -6, through: 6, by: 2))
        var commands: [SimulationCommand] = []
        for (rows, material) in [(sandChunkRows, Material.sand), (solidChunkRows, Material.solid)] {
            for chunkY in rows {
                for chunkX in chunkColumns {
                    commands.append(SimulationCommand(
                        tick: 1, position: CellPosition(x: chunkX * Simulation.chunkWidth, y: chunkY * Simulation.chunkWidth),
                        material: material))
                }
            }
        }
        let sandCount = sandChunkRows.count * chunkColumns.count
        let solidCount = solidChunkRows.count * chunkColumns.count
        let expectedProvisionalEntries = 3 * (sandCount + solidCount)

        var oneWorker = Simulation(seed: 77, schedule: try .phased(workers: 1))
        var fourWorkers = Simulation(seed: 77, schedule: try .phased(workers: 4))
        for command in commands {
            try oneWorker.enqueue(command)
            try fourWorkers.enqueue(command)
        }
        for tick in 1...12 {
            try oneWorker.advance()
            try fourWorkers.advance()
            if tick == 1 {
                XCTAssertEqual(fourWorkers.phasedDiagnostics.provisionalEntryCount, expectedProvisionalEntries)
                XCTAssertGreaterThan(fourWorkers.phasedDiagnostics.provisionalEntryCount,
                                     PhasedChunkTable.maximumRecycledChunks)
            }
            XCTAssertEqual(fourWorkers.snapshot.digest, oneWorker.snapshot.digest, "tick \(tick)")
            let incremental = fourWorkers.incrementalSnapshot
            XCTAssertEqual(fourWorkers.dirtyChunkCount, incremental.dirty.count + incremental.removed.count,
                           "tick \(tick): raw dirty set must equal published dirty plus removed")
            _ = fourWorkers.takeDirtyChunks()
            _ = fourWorkers.takeRemovedChunks()
        }
        let counts = materialCounts(fourWorkers.snapshot)
        XCTAssertEqual(counts[.sand], sandCount)
        XCTAssertEqual(counts[.solid], solidCount)
        for chunkY in sandChunkRows {
            for chunkX in chunkColumns {
                let start = CellPosition(x: chunkX * Simulation.chunkWidth, y: chunkY * Simulation.chunkWidth)
                XCTAssertEqual(try fourWorkers.snapshot.material(at: start), .empty, "sand left \(start)")
            }
        }
    }

    /// A chunk outside the reach of every phased unit keeps its published
    /// buffers: the table neither copies nor uniques arrays it does not need.
    func testSleepingChunksOutsideThePhasedReachKeepTheirBuffers() throws {
        var simulation = Simulation(seed: 5, schedule: try .phased(workers: 4))
        try place([
            Fill(material: .solid, x: 0..<64, y: 0..<1),
            Fill(material: .sand, x: 20..<44, y: 10..<30),
            Fill(material: .solid, x: 270..<280, y: 270..<280),
        ], into: &simulation)
        for _ in 0..<6 {
            try simulation.advance()
        }
        let before = simulation.snapshot
        // Two ticks without a snapshot: the next one copies every live chunk
        // from its current arrays instead of reusing the cached publication.
        try simulation.advance()
        try simulation.advance()
        let after = simulation.snapshot

        let farPosition = ChunkPosition(x: 4, y: 4)
        let farBefore = try XCTUnwrap(before.fullChunks.first { $0.position == farPosition })
        let farAfter = try XCTUnwrap(after.fullChunks.first { $0.position == farPosition })
        XCTAssertEqual(farAfter.cellsBuffer.bufferIdentity, farBefore.cellsBuffer.bufferIdentity)
        XCTAssertEqual(farAfter.thermalBuffer.bufferIdentity, farBefore.thermalBuffer.bufferIdentity)
        XCTAssertEqual(farAfter.velocityBuffer.bufferIdentity, farBefore.velocityBuffer.bufferIdentity)
        XCTAssertEqual(farAfter.travelRemainderBuffer.bufferIdentity, farBefore.travelRemainderBuffer.bufferIdentity)

        // Control: the sand chunk is a source every tick, so its published
        // arrays were made unique and the comparison above can see a copy.
        let sourcePosition = ChunkPosition(x: 0, y: 0)
        let sourceBefore = try XCTUnwrap(before.fullChunks.first { $0.position == sourcePosition })
        let sourceAfter = try XCTUnwrap(after.fullChunks.first { $0.position == sourcePosition })
        XCTAssertNotEqual(sourceAfter.cellsBuffer.bufferIdentity, sourceBefore.cellsBuffer.bufferIdentity)
    }

    // MARK: - Schedule lifetime

    func testScheduleSurvivesRestoreAndLevelTransitions() throws {
        let phased = try SimulationSchedule.phased(workers: 4)
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, schedule: phased)
        XCTAssertEqual(run.schedule, phased)
        for _ in 0..<3 {
            try run.advance(horizontal: 1, jump: false)
        }

        let codec = SaveCodec()
        let state = try codec.decodeRun(try codec.encodeRun(run))
        XCTAssertEqual(try CaveRun.restore(from: state, schedule: phased).schedule, phased)
        XCTAssertEqual(try CaveRun.restore(from: state).schedule, .singleWorker)
        var simulation = run.simulation
        try simulation.loadRunSaveState(state)
        XCTAssertEqual(simulation.schedule, phased, "loadRunSaveState keeps the session's schedule")
        XCTAssertEqual(simulation.snapshot.digest, run.simulation.snapshot.digest)

        var saved = Simulation(seed: 3, schedule: phased)
        try place([Fill(material: .solid, x: 0..<4, y: 0..<4)], into: &saved)
        let bytes = try saved.encodedCaveRun(digest: saved.snapshot.digest, characterPosition: CellPosition(x: 0, y: 8),
                                             characterGrounded: true, characterVerticalVelocity: 0,
                                             characterVerticalRemainder: 0)
        var loaded = Simulation(seed: 3, schedule: phased)
        try loaded.loadCaveRun(from: bytes)
        XCTAssertEqual(loaded.schedule, phased, "loadCaveRun keeps the session's schedule")
        XCTAssertEqual(loaded.snapshot.digest, saved.snapshot.digest)

        run.levelComplete = true
        var sanctuary = try XCTUnwrap(run.nextLevel(unlockedSpellIds: []))
        XCTAssertNotEqual(sanctuary.sanctuaryState, .notInSanctuary)
        XCTAssertEqual(sanctuary.schedule, phased, "enterSanctuary")
        let nextLevel = try XCTUnwrap(sanctuary.exitSanctuary())
        XCTAssertEqual(nextLevel.level, 2)
        XCTAssertEqual(nextLevel.schedule, phased, "exitSanctuary")

        var direct = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, modifiers: .noSanctuary, schedule: phased)
        direct.levelComplete = true
        let directNext = try XCTUnwrap(direct.nextLevel(unlockedSpellIds: []))
        XCTAssertEqual(directNext.level, 2)
        XCTAssertEqual(directNext.schedule, phased, "nextLevel without a sanctuary")
    }

    /// Saves and digests describe world state only: the same state under the
    /// default one-worker and four-worker schedules encodes to the same bytes
    /// and digests.
    func testScheduleIsNotPartOfSaveOrDigest() throws {
        let codec = SaveCodec()
        let fourWorkers = try SimulationSchedule.phased(workers: 4)
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64, schedule: fourWorkers)
        for tick in 0..<20 {
            try run.advance(horizontal: tick % 2, jump: tick == 10)
        }
        let bytes = try codec.encodeRun(run)
        let state = try codec.decodeRun(bytes)
        let asDefault = try CaveRun.restore(from: state)
        let asFourWorkers = try CaveRun.restore(from: state, schedule: fourWorkers)
        XCTAssertEqual(asDefault.schedule, .singleWorker)
        XCTAssertEqual(asFourWorkers.schedule, fourWorkers)
        XCTAssertEqual(asDefault.simulation.snapshot.digest, run.simulation.snapshot.digest)
        XCTAssertEqual(asFourWorkers.simulation.snapshot.digest, run.simulation.snapshot.digest)
        XCTAssertEqual(asFourWorkers.sessionDigest, asDefault.sessionDigest)
        XCTAssertEqual(try codec.encodeRun(asDefault), bytes)
        XCTAssertEqual(try codec.encodeRun(asFourWorkers), bytes)
        XCTAssertEqual(asFourWorkers.simulation.snapshot, asDefault.simulation.snapshot)
    }

    // MARK: - Threads

    /// Four workers on a sand block covering 24 tiles run some phase on more
    /// than one thread. `concurrentPerform` may run every iteration on the
    /// calling thread when the machine is busy, so the test passes once any of
    /// up to 60 ticks used several threads rather than requiring it per tick.
    /// One worker runs every unit inline on one thread.
    func testFourWorkersUseSeveralThreadsAndOneWorkerRunsInline() throws {
        let fills = [Fill(material: .sand, x: -64..<64, y: -128..<64)]
        var fourWorkers = Simulation(seed: 1005, schedule: try .phased(workers: 4))
        try place(fills, into: &fourWorkers)
        var maxThreadCount = fourWorkers.phasedDiagnostics.threadCount
        for _ in 0..<60 where maxThreadCount < 2 {
            try fourWorkers.advance(activeChunks: reducedDenseRegion)
            let diagnostics = fourWorkers.phasedDiagnostics
            XCTAssertTrue(diagnostics.unitsPerPhase.allSatisfy { $0 > 1 }, "\(diagnostics.unitsPerPhase)")
            maxThreadCount = max(maxThreadCount, diagnostics.threadCount)
        }
        XCTAssertGreaterThan(maxThreadCount, 1)
        // The count unions the threads of all 4 phases, each with up to 4.
        XCTAssertLessThanOrEqual(maxThreadCount, 16)

        var oneWorker = Simulation(seed: 1005, schedule: try .phased(workers: 1))
        try place(fills, into: &oneWorker)
        for _ in 0..<5 {
            try oneWorker.advance(activeChunks: reducedDenseRegion)
            XCTAssertGreaterThan(oneWorker.phasedDiagnostics.unitsPerPhase.reduce(0, +), 0)
            XCTAssertEqual(oneWorker.phasedDiagnostics.threadCount, 1)
        }
    }

    // MARK: - Helpers

    private func materialCounts(_ snapshot: SimulationSnapshot) -> [Material: Int] {
        var counts: [Material: Int] = [:]
        for chunk in snapshot.fullChunks {
            for material in chunk.cells where material != .empty {
                counts[material, default: 0] += 1
            }
        }
        return counts
    }
}
