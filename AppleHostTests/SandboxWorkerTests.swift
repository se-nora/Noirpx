import XCTest
import GamePersistence
import GamePresentation
import InputAdapters
import SandboxScenarios
import SimulationCore
@testable import Noirpx

/// Scenario playback through the app path: a `SimulationWorker` whose thread
/// is never started, driven by `pump(steps:)` (the same code the run loop
/// calls each iteration). Playback must match the headless `SandboxRunner`,
/// ignore all player input, stop at the time box, and end cleanly.
final class SandboxWorkerTests: XCTestCase {

    private var savesDirectory: URL?

    override func tearDown() {
        // The host app's own GameModel may read the shared store meanwhile;
        // it only ever sees an empty temporary directory.
        SaveStore.setSharedForTesting(nil)
        if let savesDirectory {
            try? FileManager.default.removeItem(at: savesDirectory)
        }
        savesDirectory = nil
        super.tearDown()
    }

    // MARK: - Helpers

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

    private func scenario(_ id: String) throws -> SandboxScenario {
        try XCTUnwrap(SandboxCatalog.all.first { $0.id == id }, "catalog has \(id)")
    }

    /// Never-started worker with `scenario` installed at tick 0.
    private func startedWorker(_ scenario: SandboxScenario) -> SimulationWorker {
        let worker = SimulationWorker()
        worker.enqueueRunStart(.startSandbox(scenario))
        worker.pump(steps: 0)
        return worker
    }

    private func headless(_ scenario: SandboxScenario) throws -> SandboxRunner {
        var runner = try SandboxRunner(scenario: scenario)
        while !runner.isFinished {
            try runner.step()
        }
        return runner
    }

    /// Pumps in batches cycling 1, 4, 2, 3 until the front bundle reports the
    /// time box used up (bounded, so a stuck worker fails instead of hanging).
    private func playToEnd(_ worker: SimulationWorker, _ scenario: SandboxScenario,
                           beforeEachPump: (Int) -> Void = { _ in }) {
        let batches = [1, 4, 2, 3]
        var index = 0
        while worker.readFront().sandbox?.isFinished == false, index <= scenario.durationTicks {
            beforeEachPump(index)
            worker.pump(steps: batches[index % batches.count])
            index += 1
        }
    }

    private func useTemporarySaveStore() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_sandbox_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        savesDirectory = directory
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        return directory
    }

    /// Records `onSandboxFailed` calls (made synchronously by `pump` here).
    private final class FailureLog {
        var calls: [(id: String, message: String)] = []
    }

    private func failureLog(_ worker: SimulationWorker) -> FailureLog {
        let log = FailureLog()
        worker.onSandboxFailed = { id, message in log.calls.append((id, message)) }
        return log
    }

    // MARK: - Playback parity (A6)

    func testPlaybackMatchesHeadlessForEveryCatalogScenario() throws {
        XCTAssertFalse(SandboxCatalog.appPlayable.isEmpty)
        for scenario in SandboxCatalog.appPlayable {
            let cave = try XCTUnwrap(scenario.cave, scenario.id)
            let expected = try headless(scenario)
            let worker = startedWorker(scenario)
            XCTAssertEqual(worker.runStartsApplied(), 1, scenario.id)
            XCTAssertEqual(worker.readFront().sandbox?.completedTicks, 0, scenario.id)

            playToEnd(worker, scenario)

            let state = try XCTUnwrap(worker.sandboxStateForTesting, scenario.id)
            XCTAssertEqual(state.completedTicks, scenario.durationTicks, scenario.id)
            XCTAssertEqual(state.sessionDigest, expected.run.sessionDigest, scenario.id)

            let front = worker.readFront()
            XCTAssertEqual(front.snapshot.digest, expected.run.simulation.snapshot.digest, scenario.id)
            XCTAssertEqual(front.tick, expected.run.currentTick, scenario.id)
            XCTAssertEqual(front.totalSteps, UInt64(scenario.durationTicks), scenario.id)
            XCTAssertEqual(front.runGeneration, 1, scenario.id)
            XCTAssertEqual(front.sandbox, SandboxPlaybackState(
                scenarioId: scenario.id, cameraCenter: cave.camera.center,
                cameraLongEdgeCells: cave.camera.longEdgeCells,
                completedTicks: scenario.durationTicks, durationTicks: scenario.durationTicks), scenario.id)
            // Same world bounds as the headless capture (ScenarioRender).
            XCTAssertEqual(front.worldBounds, FixtureViewport.CellRange(x: 0...cave.worldWidth - 1,
                                                                        y: 0...cave.worldHeight - 1), scenario.id)
        }
    }

    // MARK: - Input isolation and time box (A7)

    func testInjectedInputLeavesDigestUnchanged() throws {
        let directory = try useTemporarySaveStore()
        let scenario = try scenario("firebolt-oil-pool")
        let expected = try headless(scenario)
        let worker = startedWorker(scenario)
        var savesCompleted = 0
        var saveRefusals: [UInt64] = []
        worker.onSaveCompleted = { _, _, _ in savesCompleted += 1 }
        worker.onSaveFailed = { request, _, error in
            XCTAssertEqual(error as? RunSaveRefusal, .noActiveRun)
            saveRefusals.append(request)
        }
        var savesEnqueued: [UInt64] = []

        playToEnd(worker, scenario) { index in
            let cell = CellPosition(x: 20 + index % 40, y: 30)
            worker.writeInput(InputSnapshot(
                horizontal: index % 2 == 0 ? 1 : -1,
                heldJump: true,
                paintHeld: true,
                paintCell: cell,
                castHeld: true,
                castAim: CellPosition(x: 64, y: 20),
                selectedMaterial: .water,
                jump: true,
                paintPressed: true,
                paintPressCell: cell,
                castPressed: true
            ))

            let due = worker.readFront().totalSteps + 1
            worker.enqueueCommand(.paint(at: cell, material: .lava), targetTick: due)
            worker.enqueueCommand(.fluidAction(.pour(at: cell)), targetTick: 0)
            worker.enqueueCommand(.cycleWandSlot(1), targetTick: due)
            worker.enqueueCommand(.resetClock, targetTick: 0)
            let request = UInt64(index + 1)
            worker.enqueueCommand(.saveRun(slot: 1, request: request), targetTick: 0)
            savesEnqueued.append(request)
        }

        let state = try XCTUnwrap(worker.sandboxStateForTesting)
        XCTAssertEqual(state.completedTicks, scenario.durationTicks)
        XCTAssertEqual(state.sessionDigest, expected.run.sessionDigest)
        XCTAssertEqual(worker.readFront().snapshot.digest, expected.run.simulation.snapshot.digest)
        XCTAssertEqual(worker.readFront().totalSteps, UInt64(scenario.durationTicks), "resetClock is dropped")
        XCTAssertEqual(savesCompleted, 0)
        XCTAssertEqual(saveRefusals, savesEnqueued, "every save is refused: no cave run in sandbox mode")
        XCTAssertEqual(SaveStore(directory: directory).slotStatuses(), SaveSlotStatus.allEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }

    func testFinishedPlaybackHoldsUnderFurtherSteps() throws {
        let scenario = fixture()
        let worker = startedWorker(scenario)
        playToEnd(worker, scenario)
        let held = worker.readFront()
        let state = try XCTUnwrap(worker.sandboxStateForTesting)
        XCTAssertEqual(held.sandbox?.isFinished, true)

        for _ in 0..<200 {
            worker.pump(steps: 1)
        }

        let front = worker.readFront()
        XCTAssertEqual(front.tick, held.tick)
        XCTAssertEqual(front.totalSteps, held.totalSteps)
        XCTAssertEqual(front.snapshot.digest, held.snapshot.digest)
        XCTAssertEqual(front.sandbox, held.sandbox)
        let after = try XCTUnwrap(worker.sandboxStateForTesting)
        XCTAssertEqual(after.completedTicks, state.completedTicks)
        XCTAssertEqual(after.sessionDigest, state.sessionDigest)
    }

    func testCatchUpNeverPassesTimeBox() throws {
        for duration in [1, 5] {
            let worker = startedWorker(fixture(durationTicks: duration))
            var expectedTicks = 0
            for _ in 0..<4 {
                worker.pump(steps: 4)
                expectedTicks = min(expectedTicks + 4, duration)
                XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, expectedTicks, "duration \(duration)")
                XCTAssertEqual(worker.readFront().sandbox?.completedTicks, expectedTicks, "duration \(duration)")
                XCTAssertEqual(worker.readFront().totalSteps, UInt64(expectedTicks), "duration \(duration)")
            }
            XCTAssertEqual(worker.readFront().sandbox?.isFinished, true, "duration \(duration)")
        }
    }

    // MARK: - Restart (A8)

    func testRestartMidRunAndAfterFinishReplaysFromTickZero() throws {
        let scenario = try scenario("creatures-lava-trench")
        let expected = try headless(scenario)
        let start = try SandboxRunner(scenario: scenario)
        let worker = startedWorker(scenario)
        let tickZeroDigest = worker.readFront().snapshot.digest
        XCTAssertEqual(tickZeroDigest, start.run.simulation.snapshot.digest)

        for _ in 0..<10 {
            worker.pump(steps: 4)
        }
        XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 40)

        // Restart mid-run, then again after finishing.
        for generation: UInt64 in [2, 3] {
            worker.enqueueRunStart(.startSandbox(scenario))
            worker.pump(steps: 0)
            XCTAssertEqual(worker.runStartsApplied(), generation)
            let restarted = worker.readFront()
            XCTAssertEqual(restarted.runGeneration, generation)
            XCTAssertEqual(restarted.sandbox?.completedTicks, 0)
            XCTAssertEqual(restarted.totalSteps, 0)
            XCTAssertEqual(restarted.snapshot.digest, tickZeroDigest)
            XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 0)

            playToEnd(worker, scenario)
            let state = try XCTUnwrap(worker.sandboxStateForTesting)
            XCTAssertEqual(state.completedTicks, scenario.durationTicks)
            XCTAssertEqual(state.sessionDigest, expected.run.sessionDigest)
        }
    }

    // MARK: - Failures

    func testRunnerFailureIsReportedAndHolds() throws {
        let center = CellPosition(x: 10 + FixtureCharacter.width / 2, y: 6 + FixtureCharacter.height / 2)
        let failing = fixture(id: "failing", spells: ["firebolt"],
                              inputs: [SandboxInput(tick: 0, action: .cast(spell: "firebolt", aim: center))])
        let worker = SimulationWorker()
        let log = failureLog(worker)
        worker.enqueueRunStart(.startSandbox(failing))
        worker.pump(steps: 0)
        XCTAssertTrue(log.calls.isEmpty, "the runner builds")
        let tickZero = worker.readFront()

        worker.pump(steps: 1)
        let message = String(describing: SandboxError.castFailed(tick: 0, spell: "firebolt"))
        XCTAssertEqual(log.calls.map(\.id), ["failing"])
        XCTAssertEqual(log.calls.map(\.message), [message])

        for _ in 0..<3 {
            worker.pump(steps: 4)
        }
        XCTAssertEqual(log.calls.count, 1, "a failed run is not retried")
        XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 0)
        XCTAssertEqual(worker.readFront().sandbox?.completedTicks, 0)
        XCTAssertEqual(worker.readFront().totalSteps, 0)
        XCTAssertEqual(worker.readFront().snapshot.digest, tickZero.snapshot.digest)

        // Restart clears the failure: the run steps (and fails) again.
        worker.enqueueRunStart(.startSandbox(failing))
        worker.pump(steps: 0)
        XCTAssertEqual(log.calls.count, 1)
        worker.pump(steps: 1)
        XCTAssertEqual(log.calls.count, 2)

        // A valid scenario started after the failure plays normally.
        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 3)
        XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 3)
        XCTAssertEqual(log.calls.count, 2)
    }

    func testRunnerInitFailurePublishesEmptyAndMarksStartApplied() throws {
        let invalid = fixture(id: "invalid", durationTicks: 0)
        let worker = startedWorker(fixture())
        worker.pump(steps: 2)
        let log = failureLog(worker)

        worker.enqueueRunStart(.startSandbox(invalid))
        worker.pump(steps: 4)

        XCTAssertEqual(worker.runStartsApplied(), 2)
        XCTAssertEqual(log.calls.map(\.id), ["invalid"])
        XCTAssertEqual(log.calls.map(\.message), [String(describing: SandboxError.durationOutOfRange(0))])
        XCTAssertNil(worker.sandboxStateForTesting)
        let front = worker.readFront()
        XCTAssertNil(front.sandbox)
        XCTAssertEqual(front.seed, 0)
        XCTAssertEqual(front.snapshot.chunks.allCount, 0)
    }

    func testStreamedScenarioFailsThroughOnSandboxFailed() throws {
        let streamed = try scenario("guide-corridor-descent")
        let worker = SimulationWorker()
        let log = failureLog(worker)

        worker.enqueueRunStart(.startSandbox(streamed))
        worker.pump(steps: 4)

        XCTAssertEqual(worker.runStartsApplied(), 1)
        XCTAssertEqual(log.calls.map(\.id), ["guide-corridor-descent"])
        XCTAssertEqual(log.calls.map(\.message),
                       [String(describing: SandboxError.wrongRunKind(id: "guide-corridor-descent", actual: .streamed))])
        XCTAssertNil(worker.sandboxStateForTesting)
        XCTAssertNil(worker.readFront().sandbox)
    }

    // MARK: - Leaving sandbox mode

    func testNormalRunStartEndsSandboxMode() throws {
        let worker = startedWorker(fixture())
        worker.pump(steps: 2)
        let sandboxGeneration = worker.readFront().runGeneration
        XCTAssertNotNil(worker.readFront().sandbox)
        let sessionSeed = worker.sessionSeedForTesting

        worker.enqueueRunStart(.newRun(seed: DailyWorld.seed, modifiers: .none))
        worker.pump(steps: 0)

        XCTAssertEqual(worker.runStartsApplied(), 2)
        XCTAssertNil(worker.sandboxStateForTesting)
        let front = worker.readFront()
        XCTAssertNil(front.sandbox)
        XCTAssertGreaterThan(front.runGeneration, sandboxGeneration)
        XCTAssertEqual(front.seed, DailyWorld.seed)
        XCTAssertNotEqual(sessionSeed, DailyWorld.seed, "the sandbox left the session seed alone")
        XCTAssertEqual(worker.sessionSeedForTesting, DailyWorld.seed)

        // The normal run advances, and a stray .endSandbox does not blank it.
        worker.pump(steps: 2)
        XCTAssertEqual(worker.readFront().totalSteps, 2)
        worker.enqueueCommand(.endSandbox, targetTick: 0)
        worker.pump(steps: 0)
        XCTAssertEqual(worker.readFront().seed, DailyWorld.seed)
        XCTAssertNil(worker.readFront().sandbox)
    }

    func testRefusedLoadKeepsSandboxMode() throws {
        let worker = startedWorker(fixture())
        worker.pump(steps: 2)
        let generation = worker.runGenerationForTesting
        var loadFailures = 0
        worker.onLoadFailed = { _, _, _ in loadFailures += 1 }

        worker.enqueueRunStart(.loadRun(slot: 1, bytes: [1, 2, 3], runIdentity: nil, request: 1))
        worker.pump(steps: 4)

        XCTAssertEqual(loadFailures, 1)
        XCTAssertEqual(worker.runStartsApplied(), 2)
        XCTAssertEqual(worker.runGenerationForTesting, generation)
        XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 6)
        let front = worker.readFront()
        XCTAssertEqual(front.sandbox?.completedTicks, 6)
    }

    func testEndSandboxPublishesEmptyAndIsNoOpWithoutRunner() throws {
        // Without anything installed the command changes nothing.
        let idle = SimulationWorker()
        idle.enqueueCommand(.endSandbox, targetTick: 0)
        idle.pump(steps: 4)
        XCTAssertNil(idle.sandboxStateForTesting)
        XCTAssertNil(idle.readFront().sandbox)
        XCTAssertEqual(idle.readFront().seed, 0)
        XCTAssertEqual(idle.runStartsApplied(), 0)

        // Mid-playback: drained before stepping, so no further sandbox tick.
        let worker = startedWorker(fixture())
        worker.pump(steps: 3)
        XCTAssertEqual(worker.readFront().sandbox?.completedTicks, 3)
        worker.enqueueCommand(.endSandbox, targetTick: 0)
        worker.pump(steps: 4)

        XCTAssertEqual(worker.runStartsApplied(), 1, ".endSandbox is not a run start")
        XCTAssertNil(worker.sandboxStateForTesting)
        let front = worker.readFront()
        XCTAssertNil(front.sandbox)
        XCTAssertEqual(front.seed, 0)
        XCTAssertEqual(front.snapshot.chunks.allCount, 0)
        XCTAssertEqual(front.runGeneration, 0)

        for _ in 0..<3 {
            worker.pump(steps: 4)
        }
        XCTAssertNil(worker.sandboxStateForTesting)
        XCTAssertNil(worker.readFront().sandbox)
    }

    func testRestartCommandEndsSandboxModeWithNewGeneration() throws {
        for newSeed in [false, true] {
            let worker = startedWorker(fixture())
            worker.pump(steps: 2)
            let sandboxGeneration = worker.readFront().runGeneration
            XCTAssertNotNil(worker.readFront().sandbox)
            let applied = worker.runStartsApplied()

            worker.enqueueCommand(.restart(newSeed: newSeed), targetTick: 0)
            worker.pump(steps: 0)

            XCTAssertEqual(worker.runStartsApplied(), applied + 1, "newSeed \(newSeed)")
            XCTAssertNil(worker.sandboxStateForTesting, "newSeed \(newSeed)")
            let front = worker.readFront()
            XCTAssertNil(front.sandbox, "newSeed \(newSeed)")
            XCTAssertGreaterThan(front.runGeneration, sandboxGeneration, "newSeed \(newSeed)")

            // The run that replaced the scenario advances like any normal run.
            worker.pump(steps: 2)
            XCTAssertNil(worker.sandboxStateForTesting)
            XCTAssertNil(worker.readFront().sandbox)
            XCTAssertEqual(worker.readFront().totalSteps, 2, "newSeed \(newSeed)")
        }
    }

    /// `.nextLevel` and `.exitSanctuary` only install a run when a cave run is
    /// at a level end / in a sanctuary. Sandbox mode holds no cave run, so
    /// they bump no generation and leave the scenario alone. (The positive
    /// case needs a completed level or a sanctuary state, which the worker
    /// does not expose without production changes; it is not covered here.)
    func testNextLevelAndExitSanctuaryDuringSandboxChangeNothing() throws {
        let worker = startedWorker(fixture())
        worker.pump(steps: 3)
        let before = worker.readFront()
        let applied = worker.runStartsApplied()

        worker.enqueueCommand(.nextLevel, targetTick: 0)
        worker.enqueueCommand(.exitSanctuary, targetTick: 0)
        worker.enqueueCommand(.purchaseSanctuaryOffer(offerId: "anything"), targetTick: 0)
        worker.pump(steps: 0)

        XCTAssertEqual(worker.runStartsApplied(), applied)
        XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 3)
        let after = worker.readFront()
        XCTAssertEqual(after.runGeneration, before.runGeneration)
        XCTAssertEqual(after.sandbox, before.sandbox)
        XCTAssertEqual(after.snapshot.digest, before.snapshot.digest)
    }

    // MARK: - Commands queued before the start

    func testCommandsEnqueuedBeforeStartSandboxLeaveDigestUnchanged() throws {
        let scenario = try scenario("firebolt-oil-pool")
        let expected = try headless(scenario)
        let cell = CellPosition(x: 20, y: 30)

        for targetTick: UInt64 in [0, 1, 5] {
            let worker = SimulationWorker()
            worker.enqueueCommand(.paint(at: cell, material: .lava), targetTick: targetTick)
            worker.enqueueCommand(.fluidAction(.pour(at: cell)), targetTick: targetTick)
            worker.enqueueCommand(.cycleWandSlot(1), targetTick: targetTick)
            worker.enqueueRunStart(.startSandbox(scenario))
            worker.pump(steps: 0)
            XCTAssertEqual(worker.runStartsApplied(), 1, "targetTick \(targetTick)")
            XCTAssertEqual(worker.sandboxStateForTesting?.completedTicks, 0)

            playToEnd(worker, scenario)

            let state = try XCTUnwrap(worker.sandboxStateForTesting, "targetTick \(targetTick)")
            XCTAssertEqual(state.completedTicks, scenario.durationTicks, "targetTick \(targetTick)")
            XCTAssertEqual(state.sessionDigest, expected.run.sessionDigest, "targetTick \(targetTick)")
            XCTAssertEqual(worker.readFront().snapshot.digest, expected.run.simulation.snapshot.digest,
                           "targetTick \(targetTick)")
            XCTAssertTrue(worker.drainTestCommands(upToTick: .max).isEmpty,
                          "the queued commands were drained, not kept (targetTick \(targetTick))")
        }
    }

    // MARK: - Lifecycle

    func testRestartAfterSandboxVisitRestartsTheStreamedRun() throws {
        let worker = SimulationWorker()
        worker.enqueueRunStart(.newStreamedRun(seed: DailyWorld.seed, start: .spawnPad))
        worker.pump(steps: 0)
        XCTAssertNotNil(worker.readFront().residentChunks)

        worker.enqueueRunStart(.startSandbox(fixture()))
        worker.pump(steps: 0)
        worker.enqueueCommand(.endSandbox, targetTick: 0)
        worker.pump(steps: 0)
        worker.enqueueRunStart(.restart(newSeed: false))
        worker.pump(steps: 0)

        XCTAssertNotNil(worker.readFront().residentChunks, "restart must stay a streamed run")
    }

    func testStopOnNeverStartedWorkerReturns() {
        let worker = SimulationWorker()
        let returned = expectation(description: "stop() returns")
        DispatchQueue.global().async {
            worker.stop()
            returned.fulfill()
        }
        wait(for: [returned], timeout: hostTestHangLimit)
    }
}
