import XCTest
import GamePersistence
import GamePresentation
@testable import SimulationCore
@testable import Noirpx

/// A run that dies takes its saves with it: every slot of that run is deleted,
/// slots of other runs stay. Cave Runs on never-started workers (every tick and
/// frame is the test's) with a temporary shared `SaveStore`.
final class RunSavePermadeathHostTests: XCTestCase {
    private static let runSeed = DailyWorld.seed
    private static let otherSeed = DailyWorld.seeds[1]

    // MARK: - Helpers (copies of `StreamedRunSaveSlotHostTests`'s)

    /// Installs an empty temporary shared save store, removed on teardown.
    private func installTemporaryStore() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_permadeath_slots_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        addTeardownBlock {
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func dataURL(_ slot: Int) -> URL {
        SaveStore.effectiveShared.savesDirectory.appendingPathComponent("slot_\(slot).nrsv")
    }

    private func sidecarURL(_ slot: Int) -> URL {
        SaveStore.effectiveShared.savesDirectory.appendingPathComponent("slot_\(slot).meta.json")
    }

    /// A model on a never-started worker over a fresh temporary store.
    @MainActor
    private func makePumpedModel() -> GameModel {
        installTemporaryStore()
        return GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false,
                         startingRunCache: hostTestStartingRunCache)
    }

    /// One worker tick and one frame at a time until the loading screen is dismissed.
    @MainActor
    private func pumpRunStart(_ model: GameModel) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    /// Pumps `steps` worker ticks and one frame at a time until the model
    /// settles its pending save or load; returns how it settled.
    @MainActor
    private func pumpUntilSettled(_ model: GameModel, steps: Int = 0) -> GameModel.RunRequestEvent? {
        var settled: GameModel.RunRequestEvent?
        model.onRunRequestSettled = { settled = $0 }
        defer { model.onRunRequestSettled = nil }
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while settled == nil, Date() < deadline {
            model.simulationWorker.pump(steps: steps)
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        model.update(at: ProcessInfo.processInfo.systemUptime)
        return settled
    }

    /// Writes a Cave Run of `seed` advanced by 10 ticks into `slot` of the
    /// shared store, as a build without run identities did: no identity.
    private func writeCaveSave(seed: UInt64, slot: Int) throws {
        let run = try advancedCaveRun(seed: seed)
        let bytes = try SaveCodec().encodeRun(
            try RunSavePreparation.saveState(run: run, wandController: startingWandController(of: run))
        )
        try writeSlot(slot, bytes: bytes, run: run)
    }

    // MARK: - Helpers (this suite)

    private func advancedCaveRun(seed: UInt64) throws -> CaveRun {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        return run
    }

    private func startingWandController(of run: CaveRun) -> WandController {
        let wand = run.wands[0]
        return WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
    }

    private func writeSlot(_ slot: Int, bytes: [UInt8], run: CaveRun) throws {
        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
    }

    /// Frames (no worker ticks) until `condition` holds or the hang limit passes.
    @MainActor
    private func pumpFrames(_ model: GameModel, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !condition(), Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return condition()
    }

    /// Starts a Cave Run of `seed` from the title screen.
    @MainActor
    private func startCaveRun(_ model: GameModel, seed: UInt64 = RunSavePermadeathHostTests.runSeed) {
        model.startTitleRun(seed: seed)
        pumpRunStart(model)
        XCTAssertNotNil(model.simulationWorker.caveRunForTesting)
    }

    /// Saves the run to `slot`; with `quit`, as Save & Quit, back to the title.
    @MainActor
    private func save(_ model: GameModel, slot: Int, quit: Bool = false,
                      file: StaticString = #filePath, line: UInt = #line) {
        model.saveRun(slot: slot, quitOnSuccess: quit)
        XCTAssertEqual(pumpUntilSettled(model), .saveCompleted, file: file, line: line)
        if quit {
            XCTAssertEqual(model.appScreen, .title, file: file, line: line)
        }
    }

    @MainActor
    private func load(_ model: GameModel, slot: Int,
                      file: StaticString = #filePath, line: UInt = #line) throws {
        try model.loadRun(slot: slot)
        XCTAssertEqual(pumpUntilSettled(model), .loadCompleted, file: file, line: line)
    }

    /// Kills the worker's Cave Run, steps it once, and waits for the death screen.
    @MainActor
    private func killCaveRun(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) throws {
        let worker = model.simulationWorker
        var run = try XCTUnwrap(worker.caveRunForTesting, file: file, line: line)
        run.killPlayer(cause: .lava)
        worker.caveRunForTesting = run
        worker.pump(steps: 1)
        XCTAssertEqual(worker.caveRunForTesting?.outcome, .died, file: file, line: line)
        XCTAssertTrue(pumpFrames(model) { model.appScreen == .died }, "no death screen", file: file, line: line)
    }

    private func slotExists(_ slot: Int) -> Bool {
        FileManager.default.fileExists(atPath: dataURL(slot).path)
            || FileManager.default.fileExists(atPath: sidecarURL(slot).path)
    }

    private func runIdentity(_ slot: Int, file: StaticString = #filePath, line: UInt = #line) throws -> UUID? {
        guard case .success(_, let metadata) = try SaveStore.effectiveShared.load(slot: slot) else {
            XCTFail("Slot \(slot) does not load", file: file, line: line)
            return nil
        }
        return metadata.runIdentity
    }

    // MARK: - Acceptance

    @MainActor
    func testLoadThenDieEmptiesSlotAndContinueGreys() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1, quit: true)
        XCTAssertNotNil(try runIdentity(1), "a new run's save carries its identity")

        try load(model, slot: 1)
        try killCaveRun(model)
        XCTAssertFalse(slotExists(1), "the death deleted the loaded slot")
        XCTAssertTrue(pumpFrames(model) { model.saveSlotStatuses == SaveSlotStatus.allEmpty },
                      "the slot list still shows the dead run's save")

        model.returnToTitle()
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.saveSlotStatuses, SaveSlotStatus.allEmpty)
        XCTAssertEqual(model.displayState?.continueEnabled, false, "Continue stays enabled")
        XCTAssertNil(model.saveError)
    }

    @MainActor
    func testTwoSlotsOfRunDeletedOtherRunKept() throws {
        let model = makePumpedModel()
        try writeCaveSave(seed: Self.otherSeed, slot: 3)
        let otherRunBytes = try Data(contentsOf: dataURL(3))
        startCaveRun(model)
        save(model, slot: 1)
        save(model, slot: 2, quit: true)

        try load(model, slot: 1)
        try killCaveRun(model)
        XCTAssertFalse(slotExists(1))
        XCTAssertFalse(slotExists(2), "a slot of the same run it was not loaded from")
        XCTAssertEqual(try Data(contentsOf: dataURL(3)), otherRunBytes, "slot 3 holds another run")
        XCTAssertTrue(pumpFrames(model) { model.saveSlotStatuses[0] == .empty && model.saveSlotStatuses[1] == .empty })
        XCTAssertNotNil(model.saveSlotStatuses[2].metadata)
    }

    @MainActor
    func testAppRestartLoadOneSlotDieEmptiesBoth() throws {
        let first = makePumpedModel()
        startCaveRun(first)
        save(first, slot: 1)
        save(first, slot: 2, quit: true)

        // A second launch on the same store: nothing carries over but the files.
        let second = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false,
                               startingRunCache: hostTestStartingRunCache)
        try load(second, slot: 1)
        try killCaveRun(second)
        XCTAssertFalse(slotExists(1))
        XCTAssertFalse(slotExists(2), "the identity from slot 1's sidecar finds slot 2")
    }

    @MainActor
    func testInGameRestartMintsFreshIdentityAndOldSaveStays() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1)
        model.restart()
        pumpRunStart(model)
        save(model, slot: 2)
        let firstIdentity = try XCTUnwrap(try runIdentity(1))
        let secondIdentity = try XCTUnwrap(try runIdentity(2))
        XCTAssertNotEqual(firstIdentity, secondIdentity, "a restart is a new run")

        try killCaveRun(model)
        XCTAssertFalse(slotExists(2))
        XCTAssertTrue(slotExists(1), "the run before the restart did not die")
        XCTAssertEqual(try runIdentity(1), firstIdentity)
    }

    @MainActor
    func testSecondDeathAfterRestartDeletesAgain() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1)
        try killCaveRun(model)
        XCTAssertFalse(slotExists(1))

        model.restart()
        pumpRunStart(model)
        save(model, slot: 2)
        XCTAssertTrue(slotExists(2))
        try killCaveRun(model)
        XCTAssertFalse(slotExists(2), "the restarted run's death deletes its save too")
    }

    @MainActor
    func testSaveAndQuitAloneNeverDeletes() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1, quit: true)
        let bytes = try Data(contentsOf: dataURL(1))
        model.simulationWorker.pump(steps: 5)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNotNil(model.saveSlotStatuses[0].metadata)
        XCTAssertEqual(try Data(contentsOf: dataURL(1)), bytes)
    }

    @MainActor
    func testLoadAloneNeverDeletes() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1, quit: true)
        let bytes = try Data(contentsOf: dataURL(1))

        try load(model, slot: 1)
        model.simulationWorker.pump(steps: 10)
        XCTAssertEqual(model.simulationWorker.caveRunForTesting?.outcome, .playing)
        XCTAssertEqual(try Data(contentsOf: dataURL(1)), bytes)
        XCTAssertNotNil(model.saveSlotStatuses[0].metadata)
    }

    // MARK: - Saves without an identity

    @MainActor
    func testLegacySaveDeletesOnlyItsOwnSlot() throws {
        let model = makePumpedModel()
        try writeCaveSave(seed: Self.runSeed, slot: 1)
        try writeCaveSave(seed: Self.runSeed, slot: 2)
        XCTAssertNil(try runIdentity(1))

        try load(model, slot: 1)
        try killCaveRun(model)
        XCTAssertFalse(slotExists(1))
        XCTAssertTrue(slotExists(2), "a save without an identity matches no other")
    }

    @MainActor
    func testLoadedDeadLegacyCaveSaveIsDeletedAtInstall() throws {
        let model = makePumpedModel()
        // An older build saved dead runs: encode one past the refusal.
        var run = try advancedCaveRun(seed: Self.runSeed)
        let alive = try RunSavePreparation.saveState(run: run, wandController: startingWandController(of: run))
        run.killPlayer(cause: .lava)
        let dead = try XCTUnwrap(try run.makeSaveState(wandRuntime: alive.wandRuntimes))
        try writeSlot(1, bytes: try SaveCodec().encodeRun(dead), run: run)

        try load(model, slot: 1)
        XCTAssertEqual(model.simulationWorker.caveRunForTesting?.outcome, .died)
        XCTAssertFalse(slotExists(1), "the load deleted the dead run's save")
        XCTAssertTrue(pumpFrames(model) { model.saveSlotStatuses[0] == .empty })
        XCTAssertNil(model.saveError)
    }

    // MARK: - Ledger lifecycle

    @MainActor
    func testFailedLoadKeepsOldLedger() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1)
        let worker = model.simulationWorker
        var failedLoads = 0
        worker.onLoadFailed = { _, _, _ in failedLoads += 1 }
        worker.enqueueRunStart(.loadRun(slot: 2, bytes: [1, 2, 3], runIdentity: nil, request: 99))
        worker.pump(steps: 0)
        XCTAssertEqual(failedLoads, 1)

        try killCaveRun(model)
        XCTAssertFalse(slotExists(1), "the run that saved slot 1 died")
    }

    @MainActor
    func testSaveBeforeRestartIsCreditedToOldRun() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        // Both are queued before the worker drains: the save belongs to the
        // run before the restart.
        model.saveRun(slot: 1)
        model.restart()
        pumpRunStart(model)
        XCTAssertTrue(slotExists(1))

        try killCaveRun(model)
        XCTAssertTrue(slotExists(1), "the restarted run never saved to slot 1")
    }

    @MainActor
    func testDeadCaveRunSaveIsRefusedAndWritesNothing() throws {
        let model = makePumpedModel()
        startCaveRun(model)
        try killCaveRun(model)

        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(model), .saveFailed)
        XCTAssertEqual(model.saveError, "Save failed: Run has ended")
        XCTAssertEqual(model.appScreen, .died, "A refused save leaves the death screen")
        XCTAssertFalse(slotExists(1))
        XCTAssertEqual(model.saveSlotStatuses, SaveSlotStatus.allEmpty)
    }

    @MainActor
    func testDeleteFailureSurfacesOnTitle() throws {
        try XCTSkipIf(geteuid() == 0, "root ignores directory permissions")
        let model = makePumpedModel()
        startCaveRun(model)
        save(model, slot: 1)
        let directory = SaveStore.effectiveShared.savesDirectory.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory) }

        try killCaveRun(model)
        XCTAssertEqual(model.appScreen, .died)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dataURL(1).path), "a read-only directory keeps the save")
        XCTAssertTrue(pumpFrames(model) { model.saveError != nil }, "the failure never reached the model")
        XCTAssertEqual(model.saveError, "Slot 1: could not delete the save")
        XCTAssertNotNil(model.saveSlotStatuses[0].metadata)

        model.returnToTitle()
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.saveError, "Slot 1: could not delete the save")
    }
}
