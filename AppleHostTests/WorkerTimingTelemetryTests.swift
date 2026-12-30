import Foundation
import XCTest
import GamePersistence
import GamePresentation
import SandboxScenarios
import SimulationCore
@testable import Noirpx

/// Microsecond clock that advances by `step` on every read, so each measured
/// interval (one read at its start, one at its end) is exactly `step`.
final class SteppingClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt64 = 0
    private var currentStep: UInt64

    init(step: UInt64 = 7) {
        currentStep = step
    }

    /// The amount each read adds; changeable between pumps.
    var step: UInt64 {
        get {
            lock.lock()
            defer { lock.unlock() }
            return currentStep
        }
        set {
            lock.lock()
            currentStep = newValue
            lock.unlock()
        }
    }

    /// Moves the clock forward without consuming a read, as work between two
    /// reads would.
    func advance(by microseconds: UInt64) {
        lock.lock()
        value += microseconds
        lock.unlock()
    }

    func read() -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        value += currentStep
        return value
    }
}

/// Worker tick and publish timing: one sample per advanced tick and per
/// published bundle on every run path, none for baselines or `.empty`
/// writes, and `GameModel` absorbing each sample exactly once. Workers are
/// never started and are driven by `pump(steps:)`.
@MainActor
final class WorkerTimingTelemetryTests: XCTestCase {

    private var savesDirectory: URL?

    override func setUpWithError() throws {
        try super.setUpWithError()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_timing_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        savesDirectory = directory
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
    }

    override func tearDown() {
        // The host app's own GameModel may read the shared store meanwhile;
        // it only ever sees the temporary directory.
        SaveStore.setSharedForTesting(nil)
        if let savesDirectory {
            try? FileManager.default.removeItem(at: savesDirectory)
        }
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - Helpers

    /// The `StreamedRunHostTests` residency seed.
    private static let streamedSeed: UInt64 = DailyWorld.seed

    /// Small valid scenario on a 32x32 world (floor at y 1...5, player at 10,6).
    private func fixture(id: String = "fixture", durationTicks: Int = 10,
                         spells: [String] = [], inputs: [SandboxInput] = []) -> SandboxScenario {
        SandboxScenario(id: id, title: "Fixture", summary: "A small valid scenario.",
                        durationTicks: durationTicks, durationRationale: "Covers the scripted inputs.",
                        worldWidth: 32, worldHeight: 32, seed: 1,
                        layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                              player: CellPosition(x: 10, y: 6), creatures: [], spells: spells),
                        inputs: inputs,
                        camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32))
    }

    /// A fixture whose first step fails: it casts a spell into the player.
    private func failingFixture() -> SandboxScenario {
        let center = CellPosition(x: 10 + FixtureCharacter.width / 2, y: 6 + FixtureCharacter.height / 2)
        return fixture(id: "failing", spells: ["firebolt"],
                       inputs: [SandboxInput(tick: 0, action: .cast(spell: "firebolt", aim: center))])
    }

    private func makeWorker(_ clock: SteppingClock) -> SimulationWorker {
        SimulationWorker(timingClock: { clock.read() })
    }

    private func drain(_ worker: SimulationWorker) -> WorkerTimingDrain {
        var drain = WorkerTimingDrain()
        worker.drainTimingSamples(into: &drain)
        return drain
    }

    private func assertDrain(_ worker: SimulationWorker, ticks: [UInt64], publishes: [UInt64], _ message: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        let samples = drain(worker)
        XCTAssertEqual(samples.ticks, ticks, "ticks: \(message)", file: file, line: line)
        XCTAssertEqual(samples.publishes, publishes, "publishes: \(message)", file: file, line: line)
    }

    /// Model with a never-started worker whose timing clock always reads 0.
    private func makeModel(catalog: [SandboxScenario]) -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage(), sandboxCatalog: catalog,
                  startsSimulationThread: false, workerTimingClock: { 0 })
    }

    /// Opens the list, plays the first catalog entry and applies its start.
    private func startSandbox(_ model: GameModel) {
        model.handleActionTag(.titleSandbox)
        XCTAssertEqual(model.appScreen, .sandboxList)
        model.handleActionTag(.sandboxScenario(0))
        XCTAssertEqual(model.appScreen, .sandbox)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
    }

    private func assertRings(_ model: GameModel, ticks: Int, publishes: Int, _ message: String,
                             file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(model.tickTimingSamplesForTesting, Array(repeating: 0, count: ticks),
                       "ticks: \(message)", file: file, line: line)
        XCTAssertEqual(model.publishTimingSamplesForTesting, Array(repeating: 0, count: publishes),
                       "publishes: \(message)", file: file, line: line)
    }

    // MARK: - Worker paths

    func testCaveRunRecordsOneSamplePerTickAndPublish() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 0)
        assertDrain(worker, ticks: [], publishes: [], "the run-start baseline is not timed")

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7], "one tick")
        assertDrain(worker, ticks: [], publishes: [], "a second drain is empty")

        worker.pump(steps: 3)
        assertDrain(worker, ticks: [7, 7, 7], publishes: [7, 7, 7], "three ticks")
    }

    func testCaveRunAdvanceErrorRecordsItsOwnSamples() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 0)
        var publishes = 0
        let production = worker.onBundlePublished
        worker.onBundlePublished = { bundle in
            publishes += 1
            production?(bundle)
        }

        worker.failsNextAdvanceForTesting = true
        worker.pump(steps: 1)
        XCTAssertEqual(publishes, 1, "the failed advance publishes one error bundle")
        assertDrain(worker, ticks: [7], publishes: [7], "the failed tick and its error bundle")

        clock.step = 11
        worker.pump(steps: 1)
        assertDrain(worker, ticks: [11], publishes: [11], "the next tick is measured afresh")
    }

    func testStreamedRunRecordsOneSamplePerTickAndPublish() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.newStreamedRun(seed: Self.streamedSeed, start: .spawnPad))
        worker.pump(steps: 0)
        assertDrain(worker, ticks: [], publishes: [], "the streamed baseline is not timed")

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7], "one tick")

        worker.pump(steps: 3)
        assertDrain(worker, ticks: [7, 7, 7], publishes: [7, 7, 7], "three ticks")
    }

    func testSandboxStartPublishesWithoutATick() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 0)
        assertDrain(worker, ticks: [], publishes: [7], "the reset bundle is a publish without a tick")

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7], "one scenario tick")
    }

    func testEmptyWritesRecordNothing() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 0)
        _ = drain(worker)

        worker.enqueueCommand(.endSandbox, targetTick: 0)
        worker.pump(steps: 0)
        assertDrain(worker, ticks: [], publishes: [], "leaving the sandbox writes .empty")

        worker.enqueueRunStart(.startSandbox(fixture(id: "invalid", durationTicks: 0)))
        worker.pump(steps: 0)
        XCTAssertNil(worker.readFront().sandbox, "the invalid start publishes .empty")
        assertDrain(worker, ticks: [], publishes: [], "a failed sandbox start writes .empty")
    }

    func testFailingSandboxStepRecordsNothing() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.startSandbox(failingFixture()))
        worker.pump(steps: 0)
        assertDrain(worker, ticks: [], publishes: [7], "the failing scenario still starts")

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [], publishes: [], "a throwing step neither ticks nor publishes")
    }

    func testDiscardTimingSamplesEmptiesTheLog() {
        let clock = SteppingClock()
        let worker = makeWorker(clock)
        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 2)
        worker.discardTimingSamples()
        assertDrain(worker, ticks: [], publishes: [], "discarded")
    }

    func testTimingLogKeepsNewestSamplesOldestFirst() {
        let log = WorkerTimingLog(capacity: 3)
        for sample in UInt64(1)...5 {
            log.record(publishMicroseconds: sample * 10, tickMicroseconds: sample)
        }
        log.record(publishMicroseconds: 60, tickMicroseconds: nil)
        var drain = WorkerTimingDrain()
        log.drain(into: &drain)
        XCTAssertEqual(drain.ticks, [3, 4, 5])
        XCTAssertEqual(drain.publishes, [40, 50, 60])

        log.drain(into: &drain)
        XCTAssertEqual(drain.ticks, [], "a drain replaces the previous samples")
        XCTAssertEqual(drain.publishes, [])
    }

    // MARK: - Publish covers the bundle build

    /// A bundle build that takes `buildMicroseconds` must show up in the
    /// publish sample: the clock moves inside the publish window, between the
    /// start read and the end read. These tests fail if the end read is taken
    /// before the bundle is built, as the one-sample-per-frame field once did.
    private static let buildMicroseconds: UInt64 = 1000

    private func makeSlowBuildWorker(_ clock: SteppingClock) -> SimulationWorker {
        let worker = makeWorker(clock)
        worker.onPublishBuildForTesting = { clock.advance(by: Self.buildMicroseconds) }
        return worker
    }

    func testCaveRunPublishSampleIncludesTheBundleBuild() {
        let clock = SteppingClock()
        let worker = makeSlowBuildWorker(clock)
        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 0)
        _ = drain(worker)

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7 + Self.buildMicroseconds],
                    "the publish sample includes the build, the tick sample does not")
    }

    func testCaveRunAdvanceErrorPublishSampleIncludesTheBundleBuild() {
        let clock = SteppingClock()
        let worker = makeSlowBuildWorker(clock)
        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 0)
        _ = drain(worker)

        worker.failsNextAdvanceForTesting = true
        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7 + Self.buildMicroseconds],
                    "the error bundle's build is in the publish sample")
    }

    func testStreamedRunPublishSampleIncludesTheBundleBuild() {
        let clock = SteppingClock()
        let worker = makeSlowBuildWorker(clock)
        worker.enqueueRunStart(.newStreamedRun(seed: Self.streamedSeed, start: .spawnPad))
        worker.pump(steps: 0)
        _ = drain(worker)

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7 + Self.buildMicroseconds],
                    "the publish sample includes the build, the tick sample does not")
    }

    func testSandboxStartPublishSampleIncludesTheBundleBuild() {
        let clock = SteppingClock()
        let worker = makeSlowBuildWorker(clock)
        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 0)
        assertDrain(worker, ticks: [], publishes: [7 + Self.buildMicroseconds],
                    "the reset bundle's build is in the publish sample")
    }

    func testSandboxTickPublishSampleIncludesTheBundleBuild() {
        let clock = SteppingClock()
        let worker = makeSlowBuildWorker(clock)
        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 0)
        _ = drain(worker)

        worker.pump(steps: 1)
        assertDrain(worker, ticks: [7], publishes: [7 + Self.buildMicroseconds],
                    "the publish sample includes the build, the tick sample does not")
    }

    // MARK: - GameModel

    func testSandboxScreenAbsorbsEverySampleOnce() {
        let model = makeModel(catalog: [fixture()])
        startSandbox(model)
        assertRings(model, ticks: 0, publishes: 1, "the start publish")

        model.simulationWorker.pump(steps: 4)
        model.update(at: 1.0 / 60)
        assertRings(model, ticks: 4, publishes: 5, "zero samples are kept on the sandbox screen")

        model.update(at: 2.0 / 60)
        assertRings(model, ticks: 4, publishes: 5, "a frame without ticks adds nothing")
    }

    func testCaveRunBaselineAddsNoSamples() {
        let model = makeModel(catalog: [fixture()])
        model.newRun(seed: DailyWorld.seed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: 0)
        XCTAssertEqual(model.appScreen, .playing)
        assertRings(model, ticks: 0, publishes: 0, "the run-start baseline is not timed")
    }

    func testResetClockDropsUndrainedSamples() {
        let model = makeModel(catalog: [fixture()])
        startSandbox(model)
        model.simulationWorker.pump(steps: 2)
        model.update(at: 1.0 / 60)
        model.simulationWorker.pump(steps: 1)

        model.resetClock()
        assertRings(model, ticks: 0, publishes: 0, "reset empties both rings")

        model.simulationWorker.pump(steps: 1)
        model.update(at: 2.0 / 60)
        assertRings(model, ticks: 1, publishes: 1, "only the post-reset tick")
    }

    func testSandboxRestartDropsUndrainedSamples() {
        let model = makeModel(catalog: [fixture()])
        startSandbox(model)
        model.simulationWorker.pump(steps: 2)
        model.update(at: 1.0 / 60)
        assertRings(model, ticks: 2, publishes: 3, "start publish and two ticks")

        model.simulationWorker.pump(steps: 1)
        model.restart()
        model.simulationWorker.pump(steps: 1)
        model.update(at: 2.0 / 60)
        // The undrained pre-restart tick would have made 6 publishes and 4 ticks.
        assertRings(model, ticks: 3, publishes: 5, "restart publish and one tick after the restart")
    }
}
