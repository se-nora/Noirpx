import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Background pre-generation of `StreamedWorld`: results never depend on it or
/// on worker timing, the tick never waits for a worker, idle workers serve the
/// next steps from the cache, the cache stays bounded and inside the keep
/// range, and releasing the world stops the workers. Worker timing is steered
/// through the core's test gate, never by sleeping.
final class StreamedPregenerationTests: XCTestCase {
    private typealias Support = StreamedPregenerationSupport
    private typealias Step = StreamedPregenerationSupport.Step

    func testOffOnAndDelayedRunsMatchEveryStep() throws {
        let generator = StreamedWorldGenerator(seed: Support.seed)
        let steps = Support.focusScript() + Support.priorityScript(generator: generator)
        let stroke: Set = [ChunkPosition(x: 31, y: -64), ChunkPosition(x: 32, y: -64)]
        var baseline: [Support.Record] = []
        for mode in [Support.Mode.off, .on, .delayed] {
            let (records, world) = try Support.run(steps, mode: mode)
            XCTAssertEqual(records.count, steps.count, "\(mode)")
            if mode == .off {
                baseline = records
            } else {
                let differing = zip(baseline, records).enumerated().first { $0.element.0 != $0.element.1 }
                XCTAssertNil(differing?.offset, "\(mode): first step that differs from the off run")
            }
            let installed = records.reduce(0) { $0 + $1.report.installed.count }
            let fromStore = records.reduce(0) { $0 + $1.report.installedFromStore.count }
            XCTAssertGreaterThan(fromStore, 0, "\(mode)")
            XCTAssertTrue(stroke.isSubset(of: Set(records.flatMap(\.report.stored))), "\(mode)")
            XCTAssertTrue(stroke.isSubset(of: Set(records.flatMap(\.report.installedFromStore))), "\(mode)")
            let stats = world.pregenerationStats
            XCTAssertEqual(stats.enabled, mode != .off, "\(mode)")
            XCTAssertEqual(stats.cacheHits + stats.tickGeneratedChunks, installed - fromStore, "\(mode)")
            switch mode {
            case .off:
                XCTAssertEqual(stats.cacheHits, 0)
            case .on:
                break
            case .delayed:
                XCTAssertGreaterThan(stats.cacheHits, 0)
                XCTAssertGreaterThan(stats.tickGeneratedChunks, 0)
            }
        }
    }

    func testStalledWorkersNeverBlockSteps() throws {
        var world = try StreamedWorld(seed: Support.seed)
        let core = try XCTUnwrap(world.pregenerator?.core)
        core.hold()
        var driver = Support.Driver()
        var installed = 0
        var fromStore = 0
        var checkedParkedStep: Int?
        for (index, step) in Support.focusScript().enumerated() {
            let previous = world.focus
            let report = try driver.perform(step, on: &world)
            installed += report.installed.count
            fromStore += report.installedFromStore.count
            if checkedParkedStep == nil, let previous, previous != world.focus {
                XCTAssertTrue(core.waitUntilParked(deadline: Support.deadline()), "step \(index)")
                XCTAssertGreaterThan(core.runningWorkerCount, 0, "step \(index)")
                checkedParkedStep = index
            }
        }
        XCTAssertEqual(checkedParkedStep, 3, "the first moving step")
        let stats = world.pregenerationStats
        XCTAssertEqual(stats.cacheHits, 0)
        XCTAssertEqual(stats.workerGenerations, 0)
        XCTAssertGreaterThan(stats.tickGeneratedChunks, 0)
        XCTAssertEqual(stats.tickGeneratedChunks, installed - fromStore)
        core.open()
        XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()))
    }

    func testIdleWorkersServeNextStepFromCache() throws {
        // x = 64 × 63: the focus crosses a chunk boundary at advances 8, 16,
        // ..., 64, each bringing a 13-chunk column installed as 4, 4, 4, 1.
        let start = CellPosition(x: 4_032, y: -3_000)
        var focusSteps = [Step(call: .recenter(start))]
        for index in 1...68 {
            focusSteps.append(Step(call: .advance(CellPosition(x: start.x + 8 * index, y: start.y))))
        }
        let focus = try fromCacheCounts(focusSteps)
        XCTAssertEqual(focus.installingSteps, 32)
        XCTAssertEqual(focus.chunks, 104)

        // Straight descent: 68 × 8 cells crosses 8 chunk rows.
        let top = CellPosition(x: 4_000, y: -2_945)
        var prioritySteps = [Step(call: .priorityRecenter(top))]
        for index in 1...68 {
            prioritySteps.append(Step(call: .priorityAdvance(CellPosition(x: top.x, y: top.y - 8 * index))))
        }
        let priority = try fromCacheCounts(prioritySteps)
        XCTAssertGreaterThanOrEqual(priority.installingSteps, 8)
    }

    func testCacheStaysBoundedAndInsideKeep() throws {
        var steps = [Step(call: .recenter(Support.home))]
        var focus = Support.home
        func travel(_ dx: Int, _ dy: Int, _ count: Int, priority: Bool = false) {
            for _ in 0..<count {
                focus = CellPosition(x: focus.x + dx, y: focus.y + dy)
                steps.append(Step(call: priority ? .priorityAdvance(focus) : .advance(focus)))
            }
        }
        travel(8, 0, 200)
        travel(-8, 0, 200)
        focus = CellPosition(x: 9_000, y: -12_000)
        steps.append(Step(call: .recenter(focus)))
        travel(8, -8, 48)
        travel(-8, 8, 48)
        focus = CellPosition(x: 12_000, y: -20_000)
        steps.append(Step(call: .priorityRecenter(focus)))
        travel(0, -8, 48, priority: true)
        travel(0, 8, 48, priority: true)
        travel(8, 0, 48, priority: true)
        travel(-8, 0, 48, priority: true)
        focus = Support.home
        steps.append(Step(call: .recenter(focus)))
        travel(0, 8, 32)

        var world = try StreamedWorld(seed: Support.seed)
        let core = try XCTUnwrap(world.pregenerator?.core)
        var driver = Support.Driver()
        var violations: [String] = []
        for (index, step) in steps.enumerated() {
            _ = try driver.perform(step, on: &world)
            if index % 4 == 3 {
                XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()), "step \(index)")
            }
            let stats = world.pregenerationStats
            if stats.cachedChunks > core.capacity || stats.peakCachedChunks > core.capacity {
                violations.append("step \(index): \(stats.cachedChunks) cached, peak \(stats.peakCachedChunks)")
            }
            let keep = try driver.lastVisible.map { PriorityTestSupport.grown($0, by: StreamedWorld.priorityKeepGap) }
                ?? StreamedWorld.chunkWindow(around: XCTUnwrap(world.focus), radius: StreamedWorld.keepRadius)
            let resident = world.residentChunks
            for position in core.cachedPositions where !keep.contains(position) || resident.contains(position) {
                violations.append("step \(index): cached \(position) outside keep or resident")
            }
        }
        XCTAssertEqual(Array(violations.prefix(5)), [])
        XCTAssertGreaterThan(world.pregenerationStats.peakCachedChunks, 0)
        XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()))

        // Capacity 4: the first 4 requests are cached, and the next step takes them.
        let order = Support.planOrder(around: Support.home)
        var small = try StreamedWorld(seed: Support.seed, installBudgetPerTick: StreamedWorld.maxInstallsPerTick,
                                      ceilings: .shipped, workers: 1, pregenerationCapacity: 4)
        var off = try StreamedWorld(seed: Support.seed, pregeneration: false)
        let smallCore = try XCTUnwrap(small.pregenerator?.core)
        let first = try small.stream(focus: Support.home)
        XCTAssertEqual(first, try off.stream(focus: Support.home))
        XCTAssertEqual(first.installed, Array(order[0..<4]))
        XCTAssertTrue(smallCore.waitUntilIdle(deadline: Support.deadline()))
        XCTAssertEqual(smallCore.cachedPositions, Set(order[4..<8]))
        XCTAssertEqual(smallCore.lastRequestCount, 165)
        let before = small.pregenerationStats
        XCTAssertEqual(before.cachedChunks, 4)
        let second = try small.stream(focus: Support.home)
        XCTAssertEqual(second, try off.stream(focus: Support.home))
        XCTAssertEqual(second.installed, Array(order[4..<8]))
        let after = small.pregenerationStats
        XCTAssertEqual(after.cacheHits - before.cacheHits, 4)
        XCTAssertEqual(after.tickGeneratedChunks - before.tickGeneratedChunks, 0)
        XCTAssertEqual(small.snapshot.digest, off.snapshot.digest)
        XCTAssertTrue(smallCore.waitUntilIdle(deadline: Support.deadline()))
    }

    func testPregenerationIsOnByDefault() throws {
        let world = try StreamedWorld(seed: Support.seed)
        let core = try XCTUnwrap(world.pregenerator?.core)
        XCTAssertTrue(world.pregenerationStats.enabled)
        XCTAssertEqual(core.capacity, StreamedWorld.maxPregeneratedChunks)
        XCTAssertEqual(core.maxWorkers, StreamedWorld.pregenerationWorkerCount)

        var camera = StreamedRunCamera()
        let run = try StreamedRun(seed: DailyWorld.seed) { camera.residency(focus: $0) }
        XCTAssertNotNil(run.world.pregenerator)
        XCTAssertTrue(run.world.pregenerationStats.enabled)

        var off = try StreamedWorld(seed: Support.seed, pregeneration: false)
        XCTAssertNil(off.pregenerator)
        let report = try off.stream(focus: Support.home)
        XCTAssertEqual(off.pregenerationStats, StreamedWorld.PregenerationStats(
            enabled: false, tickGeneratedChunks: 4, cacheHits: 0, lastStepTickGenerated: report.installed,
            cachedChunks: 0, peakCachedChunks: 0, workerGenerations: 0, discardedGenerations: 0))
    }

    func testReleasingWorldStopsWorkers() throws {
        var world: StreamedWorld? = try StreamedWorld(seed: Support.seed)
        let core = try XCTUnwrap(world?.pregenerator?.core)
        core.hold()
        let report = try world?.stream(focus: Support.home)
        XCTAssertEqual(report?.installed.count, 4)
        XCTAssertEqual(core.lastRequestCount, 165)
        withExtendedLifetime(world) {
            XCTAssertTrue(core.waitUntilParked(deadline: Support.deadline()))
            XCTAssertEqual(core.runningWorkerCount, 2)
            XCTAssertEqual(core.parkedWorkerCount, 2)
        }
        world = nil
        XCTAssertTrue(core.isShutDownForTesting)
        XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()))
        XCTAssertEqual(core.runningWorkerCount, 0)
        XCTAssertEqual(core.cachedChunkCount, 0)
        XCTAssertEqual(core.counters, ChunkPregenerator.Counters(workerGenerations: 0, discardedGenerations: 2,
                                                                 peakCachedChunks: 0))
        core.update(requests: Support.planOrder(around: Support.home))
        XCTAssertEqual(core.runningWorkerCount, 0)
        XCTAssertEqual(core.lastRequestCount, 165)
    }

    func testLateWorkerResultIsDiscardedAndTickGenerates() throws {
        let order = Support.planOrder(around: Support.home)
        XCTAssertEqual(order.count, 169)
        var world = try StreamedWorld(seed: Support.seed)
        var off = try StreamedWorld(seed: Support.seed, pregeneration: false)
        let core = try XCTUnwrap(world.pregenerator?.core)
        func streamBoth() throws -> StreamedWorld.StepReport {
            let report = try world.stream(focus: Support.home)
            let offReport = try off.stream(focus: Support.home)
            XCTAssertEqual(report, offReport)
            XCTAssertEqual(world.snapshot.digest, off.snapshot.digest)
            return report
        }

        core.hold()
        XCTAssertEqual(try streamBoth().installed, Array(order[0..<4]))
        XCTAssertTrue(core.waitUntilParked(deadline: Support.deadline()))
        XCTAssertEqual(core.runningWorkerCount, 2)
        XCTAssertEqual(core.inFlightPositions, Set(order[4...5]))

        // The parked workers' chunks are installed by the tick before they finish.
        XCTAssertEqual(try streamBoth().installed, Array(order[4..<8]))
        XCTAssertEqual(world.pregenerationStats.lastStepTickGenerated, Array(order[4..<8]))
        XCTAssertEqual(world.pregenerationStats.cacheHits, 0)

        core.open()
        XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()))
        XCTAssertEqual(core.counters.discardedGenerations, 2)
        XCTAssertEqual(core.counters.workerGenerations, 64)
        XCTAssertEqual(core.cachedPositions, Set(order[8..<72]))

        let before = world.pregenerationStats
        XCTAssertEqual(try streamBoth().installed, Array(order[8..<12]))
        let after = world.pregenerationStats
        XCTAssertEqual(after.cacheHits - before.cacheHits, 4)
        XCTAssertEqual(after.tickGeneratedChunks - before.tickGeneratedChunks, 0)
        XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()))
    }

    /// Every chunk installed from the cache keeps the worker's creature spawn
    /// plan, equal to the generator's, until it is evicted; tick-generated
    /// chunks keep none until asked.
    func testCacheInstallsKeepCreatureSpawnPlansUntilEviction() throws {
        let generator = StreamedWorldGenerator(seed: Support.seed)
        let start = CellPosition(x: 4_032, y: -3_000)
        var steps = [Step(call: .recenter(start))]
        for index in 1...68 {
            steps.append(Step(call: .advance(CellPosition(x: start.x + 8 * index, y: start.y))))
        }
        steps.append(Step(call: .recenter(Support.home)))
        var world = try StreamedWorld(seed: Support.seed)
        let core = try XCTUnwrap(world.pregenerator?.core)
        var driver = Support.Driver()
        var expected: Set<ChunkPosition> = []
        var cacheInstalls = 0
        var nonEmptyPlans = 0
        for (index, step) in steps.enumerated() {
            let report = try driver.perform(step, on: &world)
            let fromCache = Set(report.installed).subtracting(report.installedFromStore)
                .subtracting(world.pregenerationStats.lastStepTickGenerated)
            cacheInstalls += fromCache.count
            expected = expected.union(fromCache).intersection(world.residentChunks)
            XCTAssertEqual(world.creatureSpawnPlanChunks, expected, "step \(index)")
            for chunk in fromCache {
                let plan = world.creatureSpawns(in: chunk)
                XCTAssertEqual(plan, generator.creatureSpawns(in: chunk), "step \(index), chunk \(chunk)")
                if !plan.isEmpty { nonEmptyPlans += 1 }
            }
            XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()), "step \(index)")
        }
        XCTAssertGreaterThan(cacheInstalls, 0)
        XCTAssertGreaterThan(nonEmptyPlans, 0)
        XCTAssertTrue(world.creatureSpawnPlanChunks.isSubset(of: world.residentChunks))
    }

    func testCacheByteCostMatchesDocumentedBound() {
        let chunk = ChunkSnapshot(position: ChunkPosition(x: 0, y: -1),
                                  cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
        let bytesPerCell = Self.elementStride(chunk.cellsBuffer) + Self.elementStride(chunk.thermalBuffer)
            + Self.elementStride(chunk.velocityBuffer) + Self.elementStride(chunk.travelRemainderBuffer)
        XCTAssertEqual(bytesPerCell, 21)
        XCTAssertEqual(bytesPerCell * SimulationGrid.cellCount, 86_016)
        XCTAssertEqual(bytesPerCell * SimulationGrid.cellCount * StreamedWorld.maxPregeneratedChunks, 5_505_024)
    }

    // MARK: Helpers

    private static func elementStride<Element>(_: COWArray<Element>) -> Int {
        MemoryLayout<Element>.stride
    }

    /// Runs `steps` on a fresh default world, waiting for idle workers after
    /// every step, and checks that from step 2 on every install not from the
    /// store came from the cache. Returns the checked steps that installed
    /// such chunks and their count.
    private func fromCacheCounts(_ steps: [Step], file: StaticString = #filePath, line: UInt = #line)
        throws -> (installingSteps: Int, chunks: Int) {
        var world = try StreamedWorld(seed: Support.seed)
        let core = try XCTUnwrap(world.pregenerator?.core, file: file, line: line)
        var driver = Support.Driver()
        var installingSteps = 0
        var chunks = 0
        for (index, step) in steps.enumerated() {
            let requestsBefore = core.lastRequestCount
            let before = world.pregenerationStats
            let report = try driver.perform(step, on: &world)
            let after = world.pregenerationStats
            if index >= 2 {
                let fresh = report.installed.count - report.installedFromStore.count
                XCTAssertLessThanOrEqual(requestsBefore, core.capacity, "step \(index)", file: file, line: line)
                XCTAssertEqual(after.tickGeneratedChunks - before.tickGeneratedChunks, 0, "step \(index)",
                               file: file, line: line)
                XCTAssertEqual(after.cacheHits - before.cacheHits, fresh, "step \(index)", file: file, line: line)
                if fresh > 0 {
                    installingSteps += 1
                    chunks += fresh
                }
            }
            XCTAssertTrue(core.waitUntilIdle(deadline: Support.deadline()), "step \(index)", file: file, line: line)
        }
        return (installingSteps, chunks)
    }
}
