import GamePersistence
import GamePresentation
import SimulationCore
import XCTest
@testable import Noirpx

/// A next level the worker cannot build leaves the run latched at the exit or
/// in its sanctuary: the host reports the failure once, never asks again for that run, and a
/// new run or restart clears the report. Runs are driven through the
/// unstarted worker: every tick and every frame update is one the test makes.
@MainActor
final class LevelBuildFailureTests: XCTestCase {

    /// A fixed seed keeps the cave the same on every run; on this one nothing
    /// kills the character on the way down the dug shaft, which `reachLatch`
    /// asserts.
    private static let seed: UInt64 = 1
    /// The core drops commands past this many in one tick.
    private static let paintsPerTick = Simulation.maxSpellCommandsPerTick
    private static let failureMessage = "Next level failed. Start a new run."

    override func setUp() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
    }

    override func tearDown() async throws {
        SaveStore.setSharedForTesting(nil)
    }

    // MARK: - Helpers

    private func makeModel() -> GameModel {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .skipped)
        return GameModel(settingsStorage: InMemorySettingsStorage(), audioEngine: engine,
                         startsSimulationThread: false)
    }

    private func step(_ model: GameModel, _ steps: Int) {
        model.simulationWorker.pump(steps: steps)
        model.update(at: 0)
    }

    /// Lets worker callbacks hop to the main actor.
    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }

    /// Empties a shaft from under the character to a few rows below the exit
    /// band, so completion latches mid-fall and no landing can kill first.
    private func digShaft(_ model: GameModel) throws {
        let bundle = try XCTUnwrap(model.currentBundle)
        let bounds = try XCTUnwrap(bundle.worldBounds)
        let bandY = bounds.y.lowerBound + bundle.worldSize.height / CaveRun.completionBandFraction
        // `position` is the body's lowest, leftmost cell.
        let position = bundle.character.position
        var cells: [CellPosition] = []
        for y in stride(from: position.y - 1, through: bandY - 4, by: -1) {
            for x in (position.x - 1)...(position.x + FixtureCharacter.width) {
                cells.append(CellPosition(x: x, y: y))
            }
        }
        XCTAssertFalse(cells.isEmpty, "the character must start above the exit band")
        for start in stride(from: 0, to: cells.count, by: Self.paintsPerTick) {
            for cell in cells[start..<min(start + Self.paintsPerTick, cells.count)] {
                model.simulationWorker.enqueueCommand(.paint(at: cell, material: .empty), targetTick: 0)
            }
            model.simulationWorker.pump(steps: 1)
        }
    }

    /// Falls until the worker publishes the completion latch. The model has not
    /// updated on that frame yet.
    @discardableResult
    private func reachLatch(_ model: GameModel,
                            file: StaticString = #filePath, line: UInt = #line) throws -> SnapshotBundle {
        try digShaft(model)
        for _ in 0..<600 {
            if model.currentBundle?.isLevelComplete == true { break }
            model.simulationWorker.pump(steps: 1)
            if model.currentBundle?.isLevelComplete != true { model.update(at: 0) }
        }
        let bundle = try XCTUnwrap(model.currentBundle, file: file, line: line)
        XCTAssertTrue(bundle.isLevelComplete, "the exit band was not reached", file: file, line: line)
        XCTAssertEqual(bundle.outcome, .playing, file: file, line: line)
        XCTAssertFalse(bundle.character.grounded, file: file, line: line)
        return bundle
    }

    /// Takes the queued commands, so the worker does not see them until `requeue`.
    private func drain(_ model: GameModel) -> (nextLevelCount: Int, commands: [Noirpx.SimulationCommand]) {
        let commands = model.simulationWorker.drainTestCommands(upToTick: 0)
        return (commands.filter { $0 == .nextLevel }.count, commands)
    }

    private func requeue(_ model: GameModel, _ commands: [Noirpx.SimulationCommand]) {
        for command in commands {
            model.simulationWorker.enqueueCommand(command, targetTick: 0)
        }
    }

    /// One frame: the model updates, the queued commands are counted, and the
    /// worker applies them and takes one tick. Returns the `.nextLevel` count.
    private func frame(_ model: GameModel) -> Int {
        model.update(at: 0)
        let drained = drain(model)
        requeue(model, drained.commands)
        model.simulationWorker.pump(steps: 1)
        return drained.nextLevelCount
    }

    /// Starts a no-sanctuary run whose next level fails to build, reaches the
    /// exit, and plays 30 frames past the latch until the failure is shown.
    /// Returns the latched bundle and how many `.nextLevel` commands were sent.
    private func failAtExit(_ model: GameModel,
                            file: StaticString = #filePath,
                            line: UInt = #line) throws -> (latched: SnapshotBundle, sent: Int) {
        model.newRun(seed: Self.seed, modifiers: .noSanctuary)
        step(model, 0)
        model.simulationWorker.failsNextLevelBuildForTesting = true
        let latched = try reachLatch(model, file: file, line: line)
        var sent = 0
        for _ in 0..<30 {
            sent += frame(model)
            settle()
        }
        for _ in 0..<50 where model.errorMessage == nil {
            settle()
        }
        return (latched, sent)
    }

    /// Plays a run into its first sanctuary, then leaves it with a next level
    /// that fails to build. The worker has applied the exit; its failure report
    /// is only queued for the main actor. Returns the sanctuary bundle.
    private func failSanctuaryExit(_ model: GameModel,
                                   file: StaticString = #filePath, line: UInt = #line) throws -> SnapshotBundle {
        model.newRun(seed: Self.seed)
        step(model, 0)
        try reachLatch(model, file: file, line: line)
        model.update(at: 0)
        step(model, 0)
        let sanctuary = try XCTUnwrap(model.currentBundle, file: file, line: line)
        guard case .inSanctuary = sanctuary.sanctuaryState else {
            XCTFail("expected the sanctuary, got \(sanctuary.sanctuaryState)", file: file, line: line)
            return sanctuary
        }
        model.simulationWorker.failsNextLevelBuildForTesting = true
        model.exitSanctuary()
        model.simulationWorker.pump(steps: 0)
        return sanctuary
    }

    // MARK: - Tests

    func testFailedSanctuaryExitStaysInTheSanctuaryWithTheMessage() throws {
        let model = makeModel()
        let sanctuary = try failSanctuaryExit(model)
        XCTAssertNil(model.errorMessage)
        settle()
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
        XCTAssertFalse(model.debugPanelOpen)

        step(model, 1)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.runGeneration, sanctuary.runGeneration)
        XCTAssertEqual(bundle.sanctuaryState, sanctuary.sanctuaryState)
        XCTAssertEqual(bundle.level, sanctuary.level)
        XCTAssertEqual(model.sanctuaryState, sanctuary.sanctuaryState)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.displayState?.errorMessage, Self.failureMessage)
    }

    func testRetriedSanctuaryExitClearsMessage() throws {
        let model = makeModel()
        let sanctuary = try failSanctuaryExit(model)
        settle()
        XCTAssertEqual(model.errorMessage, Self.failureMessage)

        model.simulationWorker.failsNextLevelBuildForTesting = false
        model.exitSanctuary()
        XCTAssertNil(model.errorMessage)
        step(model, 0)
        settle()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(try XCTUnwrap(model.currentBundle).level, sanctuary.level + 1)
    }

    func testNewRunAfterFailedSanctuaryExitClearsMessage() throws {
        let model = makeModel()
        let sanctuary = try failSanctuaryExit(model)
        settle()
        XCTAssertEqual(model.errorMessage, Self.failureMessage)

        model.newRun(seed: Self.seed)
        step(model, 0)
        XCTAssertEqual(model.sanctuaryState, .notInSanctuary)
        try assertFreshRun(model, after: sanctuary)
    }

    func testLateSanctuaryExitReportAfterNewRunIsAppliedIsDropped() throws {
        let model = makeModel()
        let sanctuary = try failSanctuaryExit(model)
        model.newRun(seed: Self.seed)
        step(model, 0)
        XCTAssertNotEqual(try XCTUnwrap(model.currentBundle).runGeneration, sanctuary.runGeneration)

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(model.errorMessage, "a report for a replaced run must be dropped")
        XCTAssertFalse(model.debugPanelOpen)
    }

    func testFailedBuildSendsOneNextLevel() throws {
        let model = makeModel()
        let (latched, sent) = try failAtExit(model)
        XCTAssertEqual(sent, 1, "a failed build must not be asked for again")
        XCTAssertTrue(model.simulationWorker.drainTestCommands(upToTick: .max).isEmpty)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
        XCTAssertFalse(model.debugPanelOpen)
        let state = try XCTUnwrap(model.displayState)
        XCTAssertEqual(state.errorMessage, Self.failureMessage)
        XCTAssertFalse(state.debugPanelOpen)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(model.level, 1)
        XCTAssertEqual(bundle.level, 1)
        XCTAssertTrue(bundle.isLevelComplete)
        XCTAssertEqual(bundle.tick, latched.tick, "a latched run must stand still")
        XCTAssertEqual(bundle.runGeneration, latched.runGeneration)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNil(model.loadingProgress)

        model.pause()
        XCTAssertEqual(model.appScreen, .paused)
        model.resume()
        XCTAssertEqual(model.appScreen, .playing)
        var resent = 0
        for _ in 0..<5 {
            resent += frame(model)
        }
        settle()
        XCTAssertEqual(resent, 0, "resuming must not ask for the failed level again")
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
        XCTAssertFalse(model.debugPanelOpen)

        model.returnToTitle()
        XCTAssertEqual(model.appScreen, .title)
    }

    func testNewRunAfterFailureClearsMessage() throws {
        let model = makeModel()
        let (latched, _) = try failAtExit(model)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)

        model.newRun(seed: Self.seed)
        step(model, 0)
        try assertFreshRun(model, after: latched)
    }

    func testRestartAfterFailureClearsMessage() throws {
        let model = makeModel()
        let (latched, _) = try failAtExit(model)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)

        model.restart()
        step(model, 0)
        try assertFreshRun(model, after: latched)
    }

    func testNewRunKeepsOtherErrorMessage() {
        let model = makeModel()
        let message = "Renderer failed: device lost"
        model.errorMessage = message
        model.newRun(seed: Self.seed)
        XCTAssertEqual(model.errorMessage, message)
    }

    func testLateFailureReportAfterNewRunIsDropped() throws {
        let model = makeModel()
        model.newRun(seed: Self.seed, modifiers: .noSanctuary)
        step(model, 0)
        model.simulationWorker.failsNextLevelBuildForTesting = true
        let latched = try reachLatch(model)
        model.update(at: 0)
        // Drains `.nextLevel`; the failure report is only queued for the main actor.
        model.simulationWorker.pump(steps: 0)
        model.newRun(seed: Self.seed)
        XCTAssertEqual(model.currentBundle?.runGeneration, latched.runGeneration)

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(model.errorMessage, "a report for a replaced run must be dropped")
        XCTAssertFalse(model.debugPanelOpen)

        step(model, 0)
        let start = try XCTUnwrap(model.currentBundle).tick
        for _ in 0..<3 {
            step(model, 1)
        }
        XCTAssertGreaterThan(try XCTUnwrap(model.currentBundle).tick, start)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.appScreen, .playing)
    }

    /// The new run is applied, so no run start is pending: only the report's
    /// run generation can tell it belongs to the replaced run.
    func testLateFailureReportAfterNewRunIsAppliedIsDropped() throws {
        let model = makeModel()
        model.newRun(seed: Self.seed, modifiers: .noSanctuary)
        step(model, 0)
        model.simulationWorker.failsNextLevelBuildForTesting = true
        let latched = try reachLatch(model)
        model.update(at: 0)
        // Drains `.nextLevel`; the failure report is only queued for the main actor.
        model.simulationWorker.pump(steps: 0)
        model.newRun(seed: Self.seed)
        step(model, 0)
        XCTAssertNotEqual(try XCTUnwrap(model.currentBundle).runGeneration, latched.runGeneration)

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(model.errorMessage, "a report for a replaced run must be dropped")
        XCTAssertFalse(model.debugPanelOpen)
    }

    // MARK: - Assertions

    /// The run started after a failure is a new, playing run with the report gone.
    private func assertFreshRun(_ model: GameModel, after latched: SnapshotBundle,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        XCTAssertNil(model.errorMessage, file: file, line: line)
        XCTAssertFalse(model.debugPanelOpen, file: file, line: line)
        let start = try XCTUnwrap(model.currentBundle, file: file, line: line)
        XCTAssertFalse(start.isLevelComplete, file: file, line: line)
        XCTAssertNotEqual(start.runGeneration, latched.runGeneration, file: file, line: line)
        XCTAssertEqual(model.appScreen, .playing, file: file, line: line)
        for _ in 0..<3 {
            step(model, 1)
        }
        XCTAssertGreaterThan(try XCTUnwrap(model.currentBundle, file: file, line: line).tick, start.tick,
                             file: file, line: line)
        XCTAssertNil(model.errorMessage, file: file, line: line)
    }
}
