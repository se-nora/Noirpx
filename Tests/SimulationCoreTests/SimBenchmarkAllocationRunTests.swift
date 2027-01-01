/// Unit tests for `SimBenchmark --allocations`: the run list, the line format,
/// which work and ticks are counted, and the phased agreement rule.
import Dispatch
import Foundation
import GamePresentation
import WorldTestSupport
import XCTest
import SimulationCore
@testable import SimBenchmark

/// How long either side of a worker handshake waits before giving up.
private let handshakeTimeout = DispatchTimeInterval.seconds(10)

/// Arrays one hook allocates and keeps, so the optimizer cannot drop them. Room
/// is reserved up front and each round replaces the previous one.
private final class HookAllocations: @unchecked Sendable {
    private var arrays: [[UInt8]] = []
    private(set) var rounds = 0

    init(capacity: Int) {
        arrays.reserveCapacity(capacity)
    }

    /// Makes `count` allocations, one array each. Counted code uses `while`,
    /// never `for`-in (see `CalibrationSink.fill`).
    func allocate(_ count: Int) {
        rounds += 1
        arrays.removeAll(keepingCapacity: true)
        var index = 0
        while index < count {
            arrays.append([UInt8](repeating: UInt8(truncatingIfNeeded: index), count: 32))
            index += 1
        }
    }
}

private struct WorkerTimedOut: Error {}

/// A scene whose hooks only allocate known amounts, so a counted run shows
/// which work and which ticks the meter's window covers. The viewport and the
/// snapshot come from a tiny prepared sand scene that never advances again.
private final class AllocatingScene: BenchmarkScene {
    /// `advanceTick` call `n` (from 1, warm-up included) makes `n` times this
    /// many allocations on the calling thread, so every tick differs by more
    /// than the slack for foreign threads.
    static let callingThreadStep = 100
    /// Allocations the worker thread makes during each `advanceTick`.
    static let workerCount = 50
    static let inputCount = 2_000
    static let viewportCount = 3_000
    static let activeChunksCount = 4_000
    static let snapshotCount = 5_000
    static let characterCount = 6_000

    let name = "allocating"
    let warmUpCount: Int
    let measuredCount: Int
    let recreatesViewportEachTick = true

    let advances: HookAllocations
    let inputs = HookAllocations(capacity: inputCount)
    let viewports = HookAllocations(capacity: viewportCount)
    let activeChunkQueries = HookAllocations(capacity: activeChunksCount)
    let snapshots = HookAllocations(capacity: snapshotCount)
    let characters = HookAllocations(capacity: characterCount)

    private let wrapped: SandAvalancheScene
    private let workerGo = DispatchSemaphore(value: 0)
    private let workerDone = DispatchSemaphore(value: 0)
    private let workerFinished = DispatchSemaphore(value: 0)

    init(warmUpCount: Int, measuredCount: Int) throws {
        self.warmUpCount = warmUpCount
        self.measuredCount = measuredCount
        advances = HookAllocations(capacity: (warmUpCount + measuredCount) * Self.callingThreadStep)
        wrapped = try SandAvalancheScene(columnHeight: 8)
    }

    /// Starts the thread that allocates once per `advanceTick`. It exits after
    /// `stopWorker` or when no signal arrives in time.
    func startWorker() {
        let go = workerGo
        let done = workerDone
        let finished = workerFinished
        let ticks = warmUpCount + measuredCount
        let allocations = HookAllocations(capacity: Self.workerCount)
        let count = Self.workerCount
        Thread {
            // The signal after the last tick is `stopWorker`'s, so the thread
            // exits outside every counted window.
            while go.wait(timeout: .now() + handshakeTimeout) == .success, allocations.rounds < ticks {
                allocations.allocate(count)
                done.signal()
            }
            finished.signal()
        }.start()
    }

    func stopWorker() {
        workerGo.signal()
        XCTAssertEqual(workerFinished.wait(timeout: .now() + handshakeTimeout + handshakeTimeout), .success)
    }

    func prepare() throws {
        try wrapped.prepare()
    }

    func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
        advances.allocate((advances.rounds + 1) * Self.callingThreadStep)
        workerGo.signal()
        guard workerDone.wait(timeout: .now() + handshakeTimeout) == .success else {
            throw WorkerTimedOut()
        }
    }

    func input(for index: Int) -> BenchmarkInput {
        inputs.allocate(Self.inputCount)
        return BenchmarkInput(horizontal: 0, jump: false)
    }

    func currentViewport() throws -> FixtureViewport {
        viewports.allocate(Self.viewportCount)
        return try wrapped.currentViewport()
    }

    func activeChunks(for viewport: FixtureViewport) -> ChunkRegion {
        activeChunkQueries.allocate(Self.activeChunksCount)
        return viewport.activeChunks
    }

    var snapshot: SimulationSnapshot {
        snapshots.allocate(Self.snapshotCount)
        return wrapped.snapshot
    }

    var schedule: SimulationSchedule { wrapped.schedule }

    var character: FixtureCharacter? {
        characters.allocate(Self.characterCount)
        return nil
    }

    var finalDigest: UInt64 { wrapped.finalDigest }
    func validate() throws {}
    func setAudioPlayback(_ playback: AudioPlayback?) {}
}

final class SimBenchmarkAllocationRunTests: XCTestCase {
    /// Allocations other threads of the test process may make while a window is
    /// open, as in `AllocationMeterTests`. It is far below every amount the
    /// fake scene allocates, so it cannot hide a wrong window.
    private static let backgroundAllocationSlack: UInt64 = 16

    func testWorkerCountsAreOneAndFour() throws {
        XCTAssertEqual(allocationBenchmarkWorkerCounts, [1, 4])
        let names = try allocationBenchmarkScenes.map { try $0(.singleWorker).name }
        XCTAssertEqual(names, ["sand_avalanche", "water_oil_pool", "fire_oil_burn",
                               "idle_cave", "cave_run", "idle_cave_512x256", "cave_run_512x256",
                               "idle_cave_1024x512", "cave_run_1024x512"])
    }

    func testLineFormat() throws {
        let single = AllocationBenchmarkRun(sceneName: "cave_run", schedule: .singleWorker, uncountedTicks: 60,
                                            perTickCounts: [1, 2, 4], digest: 0xab)
        XCTAssertEqual(single.line, "SCENE=cave_run MODE=phased WORKERS=1 UNCOUNTED_TICKS=60 TICKS=3 "
                             + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab")
        let phased = AllocationBenchmarkRun(sceneName: "sand_avalanche", schedule: try .phased(workers: 4),
                                            uncountedTicks: 61, perTickCounts: [1, 2, 4], digest: 0xab)
        XCTAssertEqual(phased.line, "SCENE=sand_avalanche MODE=phased WORKERS=4 UNCOUNTED_TICKS=61 TICKS=3 "
                             + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab")
    }

    func testLineFormatAppendsAudioEventsOnlyWithSink() throws {
        let one = AllocationBenchmarkRun(sceneName: "cave_run", schedule: .singleWorker, uncountedTicks: 60,
                                         perTickCounts: [1, 2, 4], digest: 0xab, audioEvents: 7)
        XCTAssertEqual(one.line, "SCENE=cave_run MODE=phased WORKERS=1 UNCOUNTED_TICKS=60 TICKS=3 "
                           + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab"
                           + " AUDIO_EVENTS=7")
        let four = AllocationBenchmarkRun(sceneName: "sand_avalanche", schedule: try .phased(workers: 4),
                                          uncountedTicks: 61, perTickCounts: [1, 2, 4], digest: 0xab,
                                          audioEvents: 7)
        XCTAssertEqual(four.line, "SCENE=sand_avalanche MODE=phased WORKERS=4 UNCOUNTED_TICKS=61 TICKS=3 "
                            + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab"
                            + " AUDIO_EVENTS=7")
        let withoutSink = AllocationBenchmarkRun(sceneName: "cave_run", schedule: .singleWorker, uncountedTicks: 60,
                                                 perTickCounts: [1, 2, 4], digest: 0xab)
        XCTAssertFalse(withoutSink.line.contains("AUDIO_EVENTS"), withoutSink.line)
    }

    /// `play` must not allocate, or `--allocations --audio-sink` would charge
    /// the counting sink's own allocations to the simulation.
    func testCountingAudioPlaybackPlayDoesNotAllocate() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let counting = CountingAudioPlayback()
        let sink: any AudioPlayback = counting
        let event = AudioEvent.materialContact(material: .water, secondaryMaterial: .sand,
                                               position: CellPosition(x: 3, y: 4), intensity: 90, tick: 12)

        let count = try meter.count {
            var played = 0
            while played < 1_000 {
                sink.play(event)
                played += 1
            }
        }

        XCTAssertLessThanOrEqual(count.total, Self.backgroundAllocationSlack)
        XCTAssertEqual(counting.eventCount, 1_000)
    }

    /// The sink only listens: the digest is the sink-off run's, and the run
    /// reports the events it played. 120 scripted ticks are the smallest of
    /// the candidate tick counts (120, 300, 600) and already give idle_cave
    /// more than zero events on four workers.
    func testAudioSinkLeavesDigestAndCountsEvents() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let schedule = try SimulationSchedule.phased(workers: 4)

        let withoutSink = try runAllocationScene(try IdleCaveScene(schedule: schedule), schedule: schedule,
                                                 meter: meter, scriptedTicks: 120, uncountedScriptedTicks: 20)
        let audioPlayback = CountingAudioPlayback()
        let withSink = try runAllocationScene(try IdleCaveScene(schedule: schedule), schedule: schedule,
                                              meter: meter, scriptedTicks: 120, uncountedScriptedTicks: 20,
                                              audioPlayback: audioPlayback)

        XCTAssertEqual(withSink.digest, withoutSink.digest)
        XCTAssertNil(withoutSink.audioEvents)
        XCTAssertEqual(withSink.audioEvents, audioPlayback.eventCount)
        XCTAssertGreaterThan(withSink.audioEvents ?? 0, 0)
    }

    func testDigestMatchesRunScene() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }

        let timedSand = try SandAvalancheScene(columnHeight: 64)
        let countedSand = try SandAvalancheScene(columnHeight: 64)
        _ = try runScene(timedSand, measuredTicks: 120)
        let sandRun = try runAllocationScene(countedSand, schedule: .singleWorker, meter: meter,
                                             scriptedTicks: 120, uncountedScriptedTicks: 20)
        XCTAssertEqual(sandRun.digest, timedSand.finalDigest)
        XCTAssertEqual(countedSand.finalDigest, timedSand.finalDigest)
        XCTAssertEqual(sandRun.perTickCounts.count, 100)
        XCTAssertEqual(sandRun.uncountedTicks, 21)

        let timedCave = try CaveRunScene(seed: DailyWorld.seed)
        let countedCave = try CaveRunScene(seed: DailyWorld.seed)
        _ = try runScene(timedCave, measuredTicks: 60)
        let caveRun = try runAllocationScene(countedCave, schedule: .singleWorker, meter: meter,
                                             scriptedTicks: 60, uncountedScriptedTicks: 10)
        XCTAssertEqual(caveRun.digest, timedCave.finalDigest)
        XCTAssertEqual(countedCave.finalDigest, timedCave.finalDigest)
        XCTAssertEqual(countedCave.character, timedCave.character)
        XCTAssertEqual(caveRun.perTickCounts.count, 50)
        XCTAssertEqual(caveRun.uncountedTicks, 10)
    }

    func testPhasedOneAndFourEndOnSameDigest() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        var digests: [UInt64] = []
        for workers in allocationBenchmarkWorkerCounts {
            let schedule = try SimulationSchedule.phased(workers: workers)
            let scene = try SandAvalancheScene(columnHeight: 64, schedule: schedule)
            let run = try runAllocationScene(scene, schedule: schedule, meter: meter,
                                             scriptedTicks: 120, uncountedScriptedTicks: 20)
            XCTAssertTrue(run.line.contains("MODE=phased WORKERS=\(workers) "), run.line)
            digests.append(run.digest)
        }
        XCTAssertEqual(digests.count, 2)
        XCTAssertEqual(digests.first, digests.last)
    }

    func testCountsOnlyAdvanceTickOnAllThreadsAfterUncountedTicks() throws {
        let warmUpTicks = 2
        let uncountedScriptedTicks = 3
        let scriptedTicks = 8
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let scene = try AllocatingScene(warmUpCount: warmUpTicks, measuredCount: scriptedTicks)
        scene.startWorker()
        defer { scene.stopWorker() }

        let run = try runAllocationScene(scene, schedule: .singleWorker, meter: meter,
                                         uncountedScriptedTicks: uncountedScriptedTicks)

        XCTAssertEqual(run.uncountedTicks, 5)
        XCTAssertEqual(run.perTickCounts.count, 5)
        // `advanceTick` calls 6...10 are counted: 100 per call number on the
        // calling thread plus 50 on the worker.
        let expectedCounts: [UInt64] = [650, 750, 850, 950, 1_050]
        for (tick, (count, expected)) in zip(run.perTickCounts, expectedCounts).enumerated() {
            XCTAssertGreaterThanOrEqual(count, expected, "counted tick \(tick)")
            XCTAssertLessThanOrEqual(count, expected + Self.backgroundAllocationSlack, "counted tick \(tick)")
        }
        // Every hook ran, so the amounts missing from the counts were allocated.
        XCTAssertEqual(scene.advances.rounds, 10)
        XCTAssertEqual(scene.inputs.rounds, 10)
        XCTAssertEqual(scene.viewports.rounds, 10)
        XCTAssertEqual(scene.activeChunkQueries.rounds, 10)
        XCTAssertEqual(scene.snapshots.rounds, 8)
        XCTAssertEqual(scene.characters.rounds, 8)
    }

    /// `runAllocationsMode` passes no tick counts: a run takes the scene's
    /// `measuredCount` and leaves the first 60 scripted ticks uncounted.
    func testDefaultLeavesSixtyScriptedTicksUncounted() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let scene = try AllocatingScene(warmUpCount: 0, measuredCount: 62)
        scene.startWorker()
        defer { scene.stopWorker() }

        let run = try runAllocationScene(scene, schedule: .singleWorker, meter: meter)

        XCTAssertEqual(run.uncountedTicks, 60)
        XCTAssertEqual(run.perTickCounts.count, 2)
        // `advanceTick` calls 61 and 62: 100 per call number plus 50.
        let expectedCounts: [UInt64] = [6_150, 6_250]
        for (count, expected) in zip(run.perTickCounts, expectedCounts) {
            XCTAssertGreaterThanOrEqual(count, expected)
            XCTAssertLessThanOrEqual(count, expected + Self.backgroundAllocationSlack)
        }
    }

    /// A factory that dropped the schedule would print WORKERS=4 for a run on
    /// one worker; the worker count never changes the digest, so only the
    /// scene's own schedule shows it.
    func testEverySceneFactoryBuildsForTheGivenSchedule() throws {
        let phased = try SimulationSchedule.phased(workers: 4)
        for makeScene in allocationBenchmarkScenes {
            let scene = try makeScene(phased)
            XCTAssertEqual(scene.schedule.phasedWorkerCount, 4, scene.name)
        }
    }

    func testRunWithNoCountedTicksThrows() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let scene = try SandAvalancheScene(columnHeight: 64)

        XCTAssertThrowsError(try runAllocationScene(scene, schedule: .singleWorker, meter: meter,
                                                    scriptedTicks: 10, uncountedScriptedTicks: 10)) { error in
            guard case .noCountedTicks(let name, 10, 10)? = error as? AllocationBenchmarkError else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertEqual(name, "sand_avalanche")
        }
    }

    func testPhasedAgreementRule() throws {
        let one = try SimulationSchedule.phased(workers: 1)
        let four = try SimulationSchedule.phased(workers: 4)
        func measured(_ schedule: SimulationSchedule, digest: UInt64) -> AllocationBenchmarkResult {
            AllocationBenchmarkResult(run: AllocationBenchmarkRun(sceneName: "idle_cave", schedule: schedule, uncountedTicks: 60,
                                             perTickCounts: [1], digest: digest))
        }

        XCTAssertTrue(phasedAllocationResultsAgree(measured(one, digest: 7), measured(four, digest: 7)))
        XCTAssertFalse(phasedAllocationResultsAgree(measured(one, digest: 7), measured(four, digest: 8)))
    }

    func testPhasedAgreementRequiresEqualAudioEvents() throws {
        let one = try SimulationSchedule.phased(workers: 1)
        let four = try SimulationSchedule.phased(workers: 4)
        func measured(_ schedule: SimulationSchedule, digest: UInt64, audioEvents: UInt64?) -> AllocationBenchmarkResult {
            AllocationBenchmarkResult(run: AllocationBenchmarkRun(sceneName: "fire_oil_burn", schedule: schedule,
                                                                  uncountedTicks: 60, perTickCounts: [1],
                                                                  digest: digest, audioEvents: audioEvents))
        }

        XCTAssertFalse(phasedAllocationResultsAgree(measured(one, digest: 7, audioEvents: 3),
                                                    measured(four, digest: 7, audioEvents: 4)))
        XCTAssertTrue(phasedAllocationResultsAgree(measured(one, digest: 7, audioEvents: 3),
                                                   measured(four, digest: 7, audioEvents: 3)))
        XCTAssertTrue(phasedAllocationResultsAgree(measured(one, digest: 7, audioEvents: nil),
                                                   measured(four, digest: 7, audioEvents: nil)))
        XCTAssertFalse(phasedAllocationResultsAgree(measured(one, digest: 7, audioEvents: 3),
                                                    measured(four, digest: 8, audioEvents: 3)))
    }

    /// cave_run_1024x512 stays in `.playing` for all 600 scripted ticks under
    /// every schedule. Allocation runs under phased-1 and phased-4 each
    /// count 540 ticks (600 - 60 uncounted), match the scene name, and the
    /// phased-1 and phased-4 digests agree (determinism across worker counts).
    func testCaveRun1024x512StaysPlaying600Ticks() throws {
        let schedules: [SimulationSchedule] = [
            try .phased(workers: 1),
            try .phased(workers: 4),
        ]
        var phasedDigests: [UInt64] = []
        for schedule in schedules {
            let scene = try CaveRun1024x512Scene(schedule: schedule)
            let run = try runAllocationScene(scene, schedule: schedule, meter: try AllocationMeter())
            XCTAssertEqual(run.perTickCounts.count, 540, "expected 540 counted ticks (600 - 60 uncounted)")
            XCTAssertEqual(run.sceneName, "cave_run_1024x512")
            phasedDigests.append(run.digest)
        }
        // Phased-1 and phased-4 digests must agree (determinism).
        XCTAssertEqual(phasedDigests[0], phasedDigests[1], "phased-1 and phased-4 digests must match")
    }

    func testShortSnapshotChurnRunReportsEverySceneAndRetention() throws {
        let results = try SnapshotChurnBenchmark.run(warmupTicks: 20, countedTicks: 20)

        XCTAssertEqual(results.map { "\($0.scene.rawValue) \($0.retention.rawValue)" },
                       ["cave app", "cave stress", "streamed app", "streamed stress"])
        for result in results {
            XCTAssertEqual(result.ticks, 20)
            XCTAssertGreaterThanOrEqual(result.dirtyPerTick, 1, result.line)
            XCTAssertGreaterThanOrEqual(result.allBytes, result.chunkArrayBytes, result.line)
        }
    }

    func testOnlyTheAppRetentionLineOfSnapshotChurnIsBudgeted() {
        func result(_ retention: SnapshotChurnBenchmark.RetentionModel,
                    chunkArrays: UInt64) -> SnapshotChurnBenchmark.Result {
            SnapshotChurnBenchmark.Result(scene: .cave, retention: retention, ticks: 10, dirtyChunks: 100,
                                          chunkArrayAllocations: chunkArrays, chunkArrayBytes: chunkArrays * 4_128,
                                          allBytes: chunkArrays * 4_128, medianTickNanoseconds: 1)
        }

        XCTAssertTrue(result(.app, chunkArrays: 40).passes)
        XCTAssertTrue(result(.app, chunkArrays: 40).line.hasSuffix("verdict=pass"))
        XCTAssertFalse(result(.app, chunkArrays: 400).passes)
        XCTAssertTrue(result(.app, chunkArrays: 400).line.hasSuffix("verdict=FAIL"))
        XCTAssertTrue(result(.stress, chunkArrays: 400).passes)
        XCTAssertTrue(result(.stress, chunkArrays: 400).line.hasSuffix("budget=none allBytesBudget=- verdict=info"))
    }

    func testAppRetentionLineIsBudgetedOnTotalBytesPerTick() {
        func result(_ scene: SnapshotChurnBenchmark.SceneKind, _ retention: SnapshotChurnBenchmark.RetentionModel,
                    allBytesPerTick: UInt64) -> SnapshotChurnBenchmark.Result {
            SnapshotChurnBenchmark.Result(scene: scene, retention: retention, ticks: 10, dirtyChunks: 100,
                                          chunkArrayAllocations: 0, chunkArrayBytes: 0,
                                          allBytes: allBytesPerTick * 10, medianTickNanoseconds: 1)
        }

        for scene in SnapshotChurnBenchmark.SceneKind.allCases {
            let budget = UInt64(scene.allBytesPerTickBudget)
            XCTAssertEqual(Double(budget), scene.allBytesPerTickBudget, "\(scene) budget is a whole number of bytes")

            let atBudget = result(scene, .app, allBytesPerTick: budget)
            XCTAssertTrue(atBudget.passes, atBudget.line)
            XCTAssertTrue(atBudget.line.hasSuffix("allBytesBudget=\(budget) verdict=pass"), atBudget.line)

            let overBudget = result(scene, .app, allBytesPerTick: budget + 1)
            XCTAssertFalse(overBudget.passes, overBudget.line)
            XCTAssertTrue(overBudget.line.hasSuffix("allBytesBudget=\(budget) verdict=FAIL"), overBudget.line)

            let stress = result(scene, .stress, allBytesPerTick: budget * 4)
            XCTAssertTrue(stress.passes, "the stress line is never budgeted on total bytes")
            XCTAssertTrue(stress.line.hasSuffix("allBytesBudget=- verdict=info"), stress.line)
        }
    }

    /// A scene that throws `BenchmarkError.sceneNotPlaying` must propagate
    /// the error without producing an unavailable or measured result.
    func testSceneNotPlayingPropagatesError() throws {
        class FailingScene: BenchmarkScene {
            let name = "failing_scene"
            let warmUpCount = 0
            let measuredCount = 100
            let recreatesViewportEachTick = false

            func prepare() throws {}
            func advanceTick(horizontal: Int, jump: Bool, activeChunks: ChunkRegion) throws {
                throw BenchmarkError.sceneNotPlaying(scene: name, tick: 1)
            }
            func input(for index: Int) -> BenchmarkInput { BenchmarkInput(horizontal: 0, jump: false) }
            func currentViewport() throws -> FixtureViewport { FixtureViewport(drawableWidth: 480, drawableHeight: 270)! }
            func activeChunks(for viewport: FixtureViewport) -> ChunkRegion { viewport.activeChunks }
            var snapshot: SimulationSnapshot {
                SimulationSnapshot(tick: 0, seed: 1, randomState: 1, chunks: [], blastFlash: .init(cells: [], tick: 0),
                                  projectiles: [], debris: [], rigidBodies: [])
            }
            var schedule: SimulationSchedule { .singleWorker }
            var character: FixtureCharacter? { nil }
            var finalDigest: UInt64 { 0 }
            func validate() throws {}
            func setAudioPlayback(_ playback: AudioPlayback?) {}
        }

        let meter = try AllocationMeter()
        defer { meter.remove() }
        let scene = FailingScene()

        XCTAssertThrowsError(try runAllocationScene(scene, schedule: .singleWorker, meter: meter)) { error in
            guard case BenchmarkError.sceneNotPlaying(let sceneName, let tick)? = error as? BenchmarkError else {
                return XCTFail("expected sceneNotPlaying, got \(error)")
            }
            XCTAssertEqual(sceneName, "failing_scene")
            XCTAssertEqual(tick, 1)
        }
    }

    /// Pin the expected phased digest for cave_run_1024x512 to cover seeded
    /// replay and catch accidental script changes. Re-recorded for rulesVersion 32
    /// (lava spends heat boiling water): 0x2f7a55f9cee23e07 -> 0x425805722ae6420e.
    /// Re-recorded for digest version 22 (biome structure rooms in roster worlds):
    /// 0x425805722ae6420e -> 0xd99d8c8b3abe621d. Re-recorded for digest version 23
    /// (saved debris), the version word alone: 0xd99d8c8b3abe621d -> 0x027bd0769d2a8f04.
    /// Re-recorded for digest version 24 (cell thermal fields and turn counters):
    /// 0x027bd0769d2a8f04 -> 0x9bc4ce3508bf9d2b. Re-recorded for the heat exchange
    /// pass, which replaces the stored heat of a cell:
    /// 0x9bc4ce3508bf9d2b -> 0xfc6d0b8be48a8e3c.
    /// Re-recorded after lava containment changed the seed 42 world:
    /// 0xfc6d0b8be48a8e3c -> 0x5f2ae463d8cd63a5. Re-recorded for the caves with
    /// room for a 7 x 16 body: 0x5f2ae463d8cd63a5 -> 0xf9dd5ca8cfe7788b.
    /// Re-recorded for open liquid basins, which changed the seed 42 world:
    /// 0xf9dd5ca8cfe7788b -> 0x5f9ca578d5f92e23.
    func testCaveRun1024x512DigestsPinned() throws {
        // Phased-1 schedule
        let phased1Scene = try CaveRun1024x512Scene(schedule: try .phased(workers: 1))
        let phased1Run = try runAllocationScene(phased1Scene, schedule: try .phased(workers: 1), meter: try AllocationMeter())
        XCTAssertEqual(phased1Run.digest, 0x5f9ca578d5f92e23,"phased-1 digest must match seeded replay")

        // Phased-4 schedule
        let phased4Scene = try CaveRun1024x512Scene(schedule: try .phased(workers: 4))
        let phased4Run = try runAllocationScene(phased4Scene, schedule: try .phased(workers: 4), meter: try AllocationMeter())
        XCTAssertEqual(phased4Run.digest, 0x5f9ca578d5f92e23,"phased-4 digest must match seeded replay")
    }
}
