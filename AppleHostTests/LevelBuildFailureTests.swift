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

    /// The day's seed: every cave of one day is the same. Nothing may kill the
    /// character on the way down the dug shaft, which `reachLatch` asserts.
    private static let seed: UInt64 = DailyWorld.seeds[0]
    /// The core drops commands past this many in one tick.
    private static let paintsPerTick = Simulation.maxSpellCommandsPerTick
    private static let failureMessage = "Next level failed. Start a new run."
    /// The seed of the Cave Run save the load tests write; not `seed`.
    private static let savedSeed: UInt64 = DailyWorld.seeds[1]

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
                         startsSimulationThread: false, startingRunCache: hostTestStartingRunCache)
    }

    private func step(_ model: GameModel, _ steps: Int) {
        model.simulationWorker.pump(steps: steps)
        model.update(at: 0)
    }

    /// Lets worker callbacks hop to the main actor.
    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }

    /// Settles until `condition` holds or the hang limit passes.
    private func settle(until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !condition(), Date() < deadline {
            settle()
        }
    }

    private func dataURL(_ slot: Int) -> URL {
        SaveStore.effectiveShared.savesDirectory.appendingPathComponent("slot_\(slot).nrsv")
    }

    /// Writes a Cave Run of `savedSeed` advanced by 10 ticks into `slot` of the
    /// shared store, as the worker does.
    private func writeCaveSave(slot: Int) throws {
        var run = try CaveRun(seed: Self.savedSeed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wand = run.wands[0]
        let controller = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        let bytes = try SaveCodec().encodeRun(
            try RunSavePreparation.saveState(run: run, wandController: controller)
        )
        var metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        metadata.runIdentity = UUID()
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
    }

    /// Writes a Cave Run save into `slot` whose header and sidecar are valid but
    /// whose bytes from index 24 on are 0xFF, so the worker's decode rejects it
    /// as damaged content.
    private func writeDamagedCaveSave(slot: Int) throws {
        try writeCaveSave(slot: slot)
        var data = try Data(contentsOf: dataURL(slot))
        for index in 24..<data.count { data[index] = 0xFF }
        try data.write(to: dataURL(slot))
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](data))) { error in
            XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
        }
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

    /// A failed exit leaves the sanctuary usable: its perk can be taken, and a
    /// further exit that fails shows the message again.
    func testSanctuaryStillWorksAfterFailedExit() throws {
        let model = makeModel()
        let sanctuary = try failSanctuaryExit(model)
        settle()
        step(model, 0)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
        guard case .inSanctuary(let visit) = model.sanctuaryState else {
            return XCTFail("expected the sanctuary, got \(model.sanctuaryState)")
        }

        let perk = try XCTUnwrap(visit.perkChoice.offers.first)
        model.takeSanctuaryPerk(perk)
        step(model, 0)
        guard case .inSanctuary(let perkVisit) = model.sanctuaryState else {
            return XCTFail("expected the sanctuary, got \(model.sanctuaryState)")
        }
        XCTAssertEqual(perkVisit.perkChoice.taken, perk)
        XCTAssertEqual(try XCTUnwrap(model.currentBundle).runGeneration, sanctuary.runGeneration)

        model.exitSanctuary()
        XCTAssertNil(model.errorMessage)
        model.simulationWorker.pump(steps: 0)
        settle()
        step(model, 0)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
        XCTAssertEqual(try XCTUnwrap(model.currentBundle).runGeneration, sanctuary.runGeneration)
        guard case .inSanctuary = model.sanctuaryState else {
            return XCTFail("expected the sanctuary, got \(model.sanctuaryState)")
        }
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

    /// A refused load keeps the latched run and its generation, so the model
    /// still knows it asked for this run's next level.
    func testRefusedLoadAfterFailedBuildDoesNotAskAgain() throws {
        let model = makeModel()
        let (latched, sent) = try failAtExit(model)
        XCTAssertEqual(sent, 1)
        let generation = model.simulationWorker.runGenerationForTesting

        model.pause()
        try writeDamagedCaveSave(slot: 1)
        try model.loadRun(slot: 1)
        model.simulationWorker.pump(steps: 0)
        settle { model.saveError != nil }
        XCTAssertEqual(model.saveError, "Slot 1: save is damaged")
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(model.simulationWorker.runGenerationForTesting, generation)

        model.resume()
        var resent = 0
        for _ in 0..<5 {
            resent += frame(model)
            settle()
        }
        XCTAssertEqual(resent, 0, "a refused load must not make the model ask for the failed level again")
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.runGeneration, latched.runGeneration)
        XCTAssertTrue(bundle.isLevelComplete)
        XCTAssertEqual(bundle.level, 1)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
    }

    func testAcceptedLoadAfterFailedBuildStartsOneNewGeneration() throws {
        let model = makeModel()
        _ = try failAtExit(model)
        XCTAssertEqual(model.errorMessage, Self.failureMessage)
        let generation = model.simulationWorker.runGenerationForTesting

        try writeCaveSave(slot: 1)
        try model.loadRun(slot: 1)
        model.simulationWorker.pump(steps: 0)
        settle { !model.isRunLoadPending }
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(model.simulationWorker.runGenerationForTesting, generation + 1)
        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.saveError)
        XCTAssertEqual(model.appScreen, .playing)
        let front = model.simulationWorker.readFront()
        XCTAssertEqual(front.runGeneration, generation + 1)
        XCTAssertEqual(front.seed, Self.savedSeed)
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
