/// Unit tests for `SimBenchmark --allocations`: the run list, the line format,
/// digest parity with the timed `runScene` loop, which work and ticks are
/// counted, the not-playing exemption and the phased agreement rule.
import Dispatch
import Foundation
import GamePresentation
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
        let names = try allocationBenchmarkScenes.map { try $0(.scan).name }
        XCTAssertEqual(names, ["sand_avalanche", "water_oil_pool", "fire_oil_burn",
                               "idle_cave", "cave_run", "idle_cave_512x256", "cave_run_512x256",
                               "idle_cave_1024x512", "cave_run_1024x512"])
    }

    func testLineFormat() throws {
        let scan = AllocationBenchmarkRun(sceneName: "cave_run", schedule: .scan, uncountedTicks: 60,
                                          perTickCounts: [1, 2, 4], digest: 0xab)
        XCTAssertEqual(scan.line, "SCENE=cave_run MODE=scan WORKERS=0 UNCOUNTED_TICKS=60 TICKS=3 "
                           + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab")
        let phased = AllocationBenchmarkRun(sceneName: "sand_avalanche", schedule: try .phased(workers: 4),
                                            uncountedTicks: 61, perTickCounts: [1, 2, 4], digest: 0xab)
        XCTAssertEqual(phased.line, "SCENE=sand_avalanche MODE=phased WORKERS=4 UNCOUNTED_TICKS=61 TICKS=3 "
                             + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab")
    }

    func testLineFormatAppendsAudioEventsOnlyWithSink() throws {
        let scan = AllocationBenchmarkRun(sceneName: "cave_run", schedule: .scan, uncountedTicks: 60,
                                          perTickCounts: [1, 2, 4], digest: 0xab, audioEvents: 7)
        XCTAssertEqual(scan.line, "SCENE=cave_run MODE=scan WORKERS=0 UNCOUNTED_TICKS=60 TICKS=3 "
                           + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab"
                           + " AUDIO_EVENTS=7")
        let phased = AllocationBenchmarkRun(sceneName: "sand_avalanche", schedule: try .phased(workers: 4),
                                            uncountedTicks: 61, perTickCounts: [1, 2, 4], digest: 0xab,
                                            audioEvents: 7)
        XCTAssertEqual(phased.line, "SCENE=sand_avalanche MODE=phased WORKERS=4 UNCOUNTED_TICKS=61 TICKS=3 "
                             + "ALLOCS_PER_TICK_MEAN=2.33 ALLOCS_PER_TICK_MAX=4 DIGEST=00000000000000ab"
                             + " AUDIO_EVENTS=7")
        let withoutSink = AllocationBenchmarkRun(sceneName: "cave_run", schedule: .scan, uncountedTicks: 60,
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
        let sandRun = try runAllocationScene(countedSand, schedule: .scan, meter: meter,
                                             scriptedTicks: 120, uncountedScriptedTicks: 20)
        XCTAssertEqual(sandRun.digest, timedSand.finalDigest)
        XCTAssertEqual(countedSand.finalDigest, timedSand.finalDigest)
        XCTAssertEqual(sandRun.perTickCounts.count, 100)
        XCTAssertEqual(sandRun.uncountedTicks, 21)

        let timedCave = try CaveRunScene()
        let countedCave = try CaveRunScene()
        _ = try runScene(timedCave, measuredTicks: 60)
        let caveRun = try runAllocationScene(countedCave, schedule: .scan, meter: meter,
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

        let run = try runAllocationScene(scene, schedule: .scan, meter: meter,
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

        let run = try runAllocationScene(scene, schedule: .scan, meter: meter)

        XCTAssertEqual(run.uncountedTicks, 60)
        XCTAssertEqual(run.perTickCounts.count, 2)
        // `advanceTick` calls 61 and 62: 100 per call number plus 50.
        let expectedCounts: [UInt64] = [6_150, 6_250]
        for (count, expected) in zip(run.perTickCounts, expectedCounts) {
            XCTAssertGreaterThanOrEqual(count, expected)
            XCTAssertLessThanOrEqual(count, expected + Self.backgroundAllocationSlack)
        }
    }

    /// A factory that dropped the schedule would print scan runs as phased
    /// ones, and both worker counts would still agree. The two passes end on
    /// different digests, so equal digests here mean the schedule was lost.
    func testEverySceneFactoryBuildsForTheGivenSchedule() throws {
        let phased = try SimulationSchedule.phased(workers: 1)
        for makeScene in allocationBenchmarkScenes {
            var digests: [UInt64] = []
            var name = ""
            for schedule in [SimulationSchedule.scan, phased] {
                let scene = try makeScene(schedule)
                name = scene.name
                try scene.prepare()
                for tick in 0..<30 {
                    let input = scene.input(for: tick)
                    let viewport = try scene.currentViewport()
                    try scene.advanceTick(horizontal: input.horizontal, jump: input.jump,
                                          activeChunks: scene.activeChunks(for: viewport))
                }
                digests.append(scene.finalDigest)
            }
            XCTAssertNotEqual(digests.first, digests.last, name)
        }
    }

    func testRunWithNoCountedTicksThrows() throws {
        let meter = try AllocationMeter()
        defer { meter.remove() }
        let scene = try SandAvalancheScene(columnHeight: 64)

        XCTAssertThrowsError(try runAllocationScene(scene, schedule: .scan, meter: meter,
                                                    scriptedTicks: 10, uncountedScriptedTicks: 10)) { error in
            guard case .noCountedTicks(let name, 10, 10)? = error as? AllocationBenchmarkError else {
                return XCTFail("unexpected error \(error)")
            }
            XCTAssertEqual(name, "sand_avalanche")
        }
    }

    func testNotPlayingExemptSetIsExactlyCaveRun1024() {
        XCTAssertEqual(allocationNotPlayingExemptScenes, ["cave_run_1024x512"])
    }

    func testExemptSceneNotPlayingBecomesUnavailableLine() throws {
        let expectedLines: [(SimulationSchedule, String)] = [
            (.scan, "SCENE=cave_run_1024x512 MODE=scan WORKERS=0 UNAVAILABLE=not_playing AT_TICK=261"),
            (try .phased(workers: 1), "SCENE=cave_run_1024x512 MODE=phased WORKERS=1 UNAVAILABLE=not_playing AT_TICK=261"),
            (try .phased(workers: 4), "SCENE=cave_run_1024x512 MODE=phased WORKERS=4 UNAVAILABLE=not_playing AT_TICK=261"),
        ]
        for (schedule, expectedLine) in expectedLines {
            let result = try allocationResult(sceneName: "cave_run_1024x512", schedule: schedule) {
                throw BenchmarkError.sceneNotPlaying(scene: "cave_run_1024x512", tick: 261)
            }
            guard case .unavailable = result else {
                return XCTFail("expected an unavailable result, got \(result.line)")
            }
            XCTAssertEqual(result.line, expectedLine)
        }
    }

    func testOtherSceneNotPlayingIsNotAbsorbed() {
        XCTAssertThrowsError(try allocationResult(sceneName: "cave_run_512x256", schedule: .scan) {
            throw BenchmarkError.sceneNotPlaying(scene: "cave_run_512x256", tick: 100)
        }) { error in
            guard case .sceneNotPlaying("cave_run_512x256", 100)? = error as? BenchmarkError else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testExemptSceneIsNotAbsorbedWhenErrorNamesAnotherScene() {
        XCTAssertThrowsError(try allocationResult(sceneName: "cave_run_1024x512", schedule: .scan) {
            throw BenchmarkError.sceneNotPlaying(scene: "cave_run_512x256", tick: 100)
        }) { error in
            guard case .sceneNotPlaying("cave_run_512x256", 100)? = error as? BenchmarkError else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testOtherErrorFromExemptSceneIsNotAbsorbed() {
        XCTAssertThrowsError(try allocationResult(sceneName: "cave_run_1024x512", schedule: .scan) {
            throw BenchmarkError.viewportCreationFailed
        }) { error in
            guard case .viewportCreationFailed? = error as? BenchmarkError else {
                return XCTFail("unexpected error \(error)")
            }
        }
    }

    func testMeasuredRunPassesThrough() throws {
        let run = AllocationBenchmarkRun(sceneName: "cave_run_1024x512", schedule: .scan, uncountedTicks: 60,
                                         perTickCounts: [3, 5], digest: 0x1f)
        let result = try allocationResult(sceneName: "cave_run_1024x512", schedule: .scan) { run }
        guard case .measured(let passed) = result else {
            return XCTFail("expected a measured result, got \(result.line)")
        }
        XCTAssertEqual(passed.perTickCounts, [3, 5])
        XCTAssertEqual(result.line, run.line)
    }

    func testPhasedAgreementRule() throws {
        let one = try SimulationSchedule.phased(workers: 1)
        let four = try SimulationSchedule.phased(workers: 4)
        func measured(_ schedule: SimulationSchedule, digest: UInt64) -> AllocationBenchmarkResult {
            .measured(AllocationBenchmarkRun(sceneName: "idle_cave", schedule: schedule, uncountedTicks: 60,
                                             perTickCounts: [1], digest: digest))
        }
        func unavailable(_ schedule: SimulationSchedule, atTick: UInt64) -> AllocationBenchmarkResult {
            .unavailable(sceneName: "cave_run_1024x512", schedule: schedule, atTick: atTick)
        }

        XCTAssertNil(phasedAllocationDisagreement(measured(one, digest: 7), measured(four, digest: 7)))
        XCTAssertEqual(phasedAllocationDisagreement(measured(one, digest: 7), measured(four, digest: 8)), "digest")
        XCTAssertNil(phasedAllocationDisagreement(unavailable(one, atTick: 261), unavailable(four, atTick: 261)))
        XCTAssertEqual(phasedAllocationDisagreement(unavailable(one, atTick: 261), unavailable(four, atTick: 262)),
                       "unavailable tick")
        XCTAssertEqual(phasedAllocationDisagreement(measured(one, digest: 7), unavailable(four, atTick: 261)),
                       "availability")
        XCTAssertEqual(phasedAllocationDisagreement(unavailable(one, atTick: 261), measured(four, digest: 7)),
                       "availability")
    }

    func testPhasedAgreementRequiresEqualAudioEvents() throws {
        let one = try SimulationSchedule.phased(workers: 1)
        let four = try SimulationSchedule.phased(workers: 4)
        func measured(_ schedule: SimulationSchedule, digest: UInt64, audioEvents: UInt64?) -> AllocationBenchmarkResult {
            .measured(AllocationBenchmarkRun(sceneName: "fire_oil_burn", schedule: schedule, uncountedTicks: 60,
                                             perTickCounts: [1], digest: digest, audioEvents: audioEvents))
        }

        XCTAssertEqual(phasedAllocationDisagreement(measured(one, digest: 7, audioEvents: 3),
                                                    measured(four, digest: 7, audioEvents: 4)), "audioEvents")
        XCTAssertNil(phasedAllocationDisagreement(measured(one, digest: 7, audioEvents: 3),
                                                  measured(four, digest: 7, audioEvents: 3)))
        XCTAssertNil(phasedAllocationDisagreement(measured(one, digest: 7, audioEvents: nil),
                                                  measured(four, digest: 7, audioEvents: nil)))
        XCTAssertEqual(phasedAllocationDisagreement(measured(one, digest: 7, audioEvents: 3),
                                                    measured(four, digest: 8, audioEvents: 4)),
                       "digest and audioEvents")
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
        XCTAssertTrue(result(.stress, chunkArrays: 400).line.hasSuffix("budget=none verdict=info"))
    }
}
