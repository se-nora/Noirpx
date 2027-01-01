import XCTest
import GamePersistence
import GamePresentation
@testable import SimulationCore
@testable import Noirpx

/// A streamed run that dies takes its saves with it: every slot of that run
/// is deleted, slots of other runs stay. Streamed Runs on never-started
/// workers (every tick and frame is the test's) with a temporary shared
/// `SaveStore`.
final class StreamedRunPermadeathHostTests: XCTestCase {
    private static let runSeed: UInt64 = DailyWorld.seed
    private static let otherSeed = DailyWorld.seeds[1]

    // MARK: - Helpers (copies of `StreamedRunSaveSlotHostTests`'s)

    /// Installs an empty temporary shared save store, removed on teardown.
    private func installTemporaryStore() {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_streamed_permadeath_slots_\(UUID().uuidString)")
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
        return GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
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

    /// Writes a Streamed Run save (from another model) into `slot` of the
    /// shared store, with a known run identity.
    @MainActor
    private func writeStreamedSave(seed: UInt64, slot: Int) throws {
        let storage = InMemorySettingsStorage()
        storage.set("corridor:2048", forKey: "noirpx.settings.debug.streamedRun")
        let writer = GameModel(settingsStorage: storage, startsSimulationThread: false)
        writer.handleActionTag(.titleStreamedRun)
        pumpRunStart(writer)
        _ = try XCTUnwrap(writer.simulationWorker.streamedRunForTesting)
        writer.saveRun(slot: slot, quitOnSuccess: true)
        XCTAssertEqual(pumpUntilSettled(writer), .saveCompleted)
        XCTAssertEqual(writer.appScreen, .title)
    }

    // MARK: - Helpers (this suite)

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

    /// Starts a Streamed Run from the title screen.
    @MainActor
    private func startStreamedRun(_ model: GameModel, seed: UInt64 = StreamedRunPermadeathHostTests.runSeed) {
        model.handleActionTag(.titleStreamedRun)
        pumpRunStart(model)
        XCTAssertNotNil(model.simulationWorker.streamedRunForTesting)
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

    /// Paints lava into the character's body and a solid ring around it,
    /// then pumps until the run dies.
    @MainActor
    private func killStreamedRun(_ model: GameModel, file: StaticString = #filePath, line: UInt = #line) throws {
        let worker = model.simulationWorker
        let run = try XCTUnwrap(worker.streamedRunForTesting, file: file, line: line)
        paintLavaPocket(worker, around: run.character)
        for _ in 0..<Self.lavaDeathTickCap where worker.streamedRunForTesting?.vitals.outcome != .died {
            worker.pump(steps: 1)
        }
        let dead = try XCTUnwrap(worker.streamedRunForTesting, file: file, line: line)
        XCTAssertEqual(dead.vitals.outcome, .died, file: file, line: line)
        XCTAssertEqual(dead.vitals.causeOfDeath, .lava, file: file, line: line)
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

    /// Paints, for the worker's next tick, lava into the character's 7 × 16 body
    /// and a solid ring around it. The 162 cells exceed the
    /// `Simulation.maxSpellCommandsPerTick` of one tick, so the top of the
    /// pocket stays open; the lava below still kills.
    private func paintLavaPocket(_ worker: SimulationWorker, around character: FixtureCharacter) {
        let origin = character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                let material: Material = character.contains(cell) ? .lava : .solid
                worker.enqueueCommand(.paint(at: cell, material: material), targetTick: 0)
            }
        }
    }

    private static let lavaDeathTickCap = 60

    // MARK: - Acceptance

    @MainActor
    func testLoadThenDieEmptiesSlotAndContinueGreys() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
        save(model, slot: 1, quit: true)
        XCTAssertNotNil(try runIdentity(1), "a new run's save carries its identity")

        try load(model, slot: 1)
        try killStreamedRun(model)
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
        try writeStreamedSave(seed: Self.otherSeed, slot: 3)
        let otherRunBytes = try Data(contentsOf: dataURL(3))
        startStreamedRun(model)
        save(model, slot: 1)
        save(model, slot: 2, quit: true)

        try load(model, slot: 1)
        try killStreamedRun(model)
        XCTAssertFalse(slotExists(1))
        XCTAssertFalse(slotExists(2), "a slot of the same run it was not loaded from")
        XCTAssertEqual(try Data(contentsOf: dataURL(3)), otherRunBytes, "slot 3 holds another run")
        XCTAssertTrue(pumpFrames(model) { model.saveSlotStatuses[0] == .empty && model.saveSlotStatuses[1] == .empty })
        XCTAssertNotNil(model.saveSlotStatuses[2].metadata)
    }

    @MainActor
    func testAppRestartLoadOneSlotDieEmptiesBoth() throws {
        let first = makePumpedModel()
        startStreamedRun(first)
        save(first, slot: 1)
        save(first, slot: 2, quit: true)

        // A second launch on the same store: nothing carries over but the files.
        let storage = InMemorySettingsStorage()
        storage.set("corridor:2048", forKey: "noirpx.settings.debug.streamedRun")
        let second = GameModel(settingsStorage: storage, startsSimulationThread: false)
        try load(second, slot: 1)
        try killStreamedRun(second)
        XCTAssertFalse(slotExists(1))
        XCTAssertFalse(slotExists(2), "the identity from slot 1's sidecar finds slot 2")
    }

    @MainActor
    func testInGameRestartMintsFreshIdentityAndOldSaveStays() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
        save(model, slot: 1)
        model.restart()
        pumpRunStart(model)
        save(model, slot: 2)
        let firstIdentity = try XCTUnwrap(try runIdentity(1))
        let secondIdentity = try XCTUnwrap(try runIdentity(2))
        XCTAssertNotEqual(firstIdentity, secondIdentity, "a restart is a new run")

        try killStreamedRun(model)
        XCTAssertFalse(slotExists(2))
        XCTAssertTrue(slotExists(1), "the run before the restart did not die")
        XCTAssertEqual(try runIdentity(1), firstIdentity)
    }

    @MainActor
    func testSecondDeathAfterRestartDeletesAgain() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
        save(model, slot: 1)
        try killStreamedRun(model)
        XCTAssertFalse(slotExists(1))

        model.restart()
        pumpRunStart(model)
        save(model, slot: 2)
        XCTAssertTrue(slotExists(2))
        try killStreamedRun(model)
        XCTAssertFalse(slotExists(2), "the restarted run's death deletes its save too")
    }

    @MainActor
    func testSaveAndQuitAloneNeverDeletes() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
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
        startStreamedRun(model)
        save(model, slot: 1, quit: true)
        let bytes = try Data(contentsOf: dataURL(1))

        try load(model, slot: 1)
        model.simulationWorker.pump(steps: 10)
        XCTAssertEqual(model.simulationWorker.streamedRunForTesting?.vitals.outcome, .playing)
        XCTAssertEqual(try Data(contentsOf: dataURL(1)), bytes)
        XCTAssertNotNil(model.saveSlotStatuses[0].metadata)
    }

    // MARK: - Saves without an identity

    @MainActor
    func testLegacyStreamedSaveDeletesOnlyItsOwnSlot() throws {
        let model = makePumpedModel()

        // Write two legacy streamed saves without an identity (simulating an older build).
        // Use a SimulationWorker to create and encode a streamed run, then write with nil identity.
        let worker = SimulationWorker()
        worker.enqueueRunStart(.newStreamedRun(seed: Self.runSeed, start: .corridor(depth: 2_048)))
        worker.pump(steps: 0)
        let run = try XCTUnwrap(worker.streamedRunForTesting)
        let wand = WandController.streamedRunStart(seed: run.seed)
        let bytes = try StreamedRunCodec().encode(run, wands: wand)

        // Write slot 1 with nil identity
        let metadata1 = SaveSlotMetadataExtraction().metadata(from: run, slot: 1, date: Date(),
                                                              fileSize: bytes.count)
        // Force nil identity
        var meta1 = metadata1
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        var json = try encoder.encode(meta1)
        var dict = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        dict["runIdentity"] = nil
        json = try JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys, .prettyPrinted])
        meta1 = try JSONDecoder().decode(SaveSlotMetadata.self, from: json)

        try SaveStore.effectiveShared.save(slot: 1, runBytes: bytes, metadata: meta1)

        // Write slot 2 with nil identity (same run data)
        let metadata2 = SaveSlotMetadataExtraction().metadata(from: run, slot: 2, date: Date(),
                                                              fileSize: bytes.count)
        var meta2 = metadata2
        var json2 = try encoder.encode(meta2)
        var dict2 = try JSONSerialization.jsonObject(with: json2) as! [String: Any]
        dict2["runIdentity"] = nil
        json2 = try JSONSerialization.data(withJSONObject: dict2, options: [.sortedKeys, .prettyPrinted])
        meta2 = try JSONDecoder().decode(SaveSlotMetadata.self, from: json2)

        try SaveStore.effectiveShared.save(slot: 2, runBytes: bytes, metadata: meta2)

        XCTAssertNil(try runIdentity(1), "legacy streamed save has no identity")
        XCTAssertNil(try runIdentity(2), "legacy streamed save has no identity")

        try load(model, slot: 1)
        try killStreamedRun(model)

        XCTAssertFalse(slotExists(1), "the death deleted the loaded slot")
        XCTAssertTrue(slotExists(2), "a save without an identity matches no other")
    }

    @MainActor
    func testLoadedDeadLegacyStreamedSaveIsDeletedAtInstall() throws {
        let model = makePumpedModel()
        // An older build saved dead runs: encode one past the refusal.
        let worker = SimulationWorker()
        worker.enqueueRunStart(.newStreamedRun(seed: Self.runSeed, start: .corridor(depth: 2_048)))
        worker.pump(steps: 0)
        var run = try XCTUnwrap(worker.streamedRunForTesting)
        let wand = WandController.streamedRunStart(seed: run.seed)
        // Kill the run by dealing max damage
        run.testDamage(100, cause: .lava)
        let bytes = try StreamedRunCodec().encode(run, wands: wand)

        let metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: 1, date: Date(),
                                                             fileSize: bytes.count)
        try SaveStore.effectiveShared.save(slot: 1, runBytes: bytes, metadata: metadata)

        try load(model, slot: 1)
        XCTAssertEqual(model.simulationWorker.streamedRunForTesting?.vitals.outcome, .died)
        XCTAssertFalse(slotExists(1), "the load deleted the dead run's save")
        XCTAssertTrue(pumpFrames(model) { model.saveSlotStatuses[0] == .empty })
        XCTAssertNil(model.saveSlotStatuses[0].metadata)
    }

    // MARK: - Ledger lifecycle

    @MainActor
    func testFailedLoadKeepsOldLedger() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
        save(model, slot: 1)
        let worker = model.simulationWorker
        var failedLoads = 0
        worker.onLoadFailed = { _, _, _ in failedLoads += 1 }
        worker.enqueueRunStart(.loadRun(slot: 2, bytes: [1, 2, 3], runIdentity: nil, request: 99))
        worker.pump(steps: 0)
        XCTAssertEqual(failedLoads, 1)

        try killStreamedRun(model)
        XCTAssertFalse(slotExists(1), "the run that saved slot 1 died")
    }

    @MainActor
    func testSaveBeforeRestartIsCreditedToOldRun() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
        // Both are queued before the worker drains: the save belongs to the
        // run before the restart.
        model.saveRun(slot: 1)
        model.restart()
        pumpRunStart(model)
        XCTAssertTrue(slotExists(1))

        try killStreamedRun(model)
        XCTAssertTrue(slotExists(1), "the restarted run never saved to slot 1")
    }

    @MainActor
    func testDeadStreamedRunSaveIsRefusedAndWritesNothing() throws {
        let model = makePumpedModel()
        startStreamedRun(model)
        try killStreamedRun(model)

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
        startStreamedRun(model)
        save(model, slot: 1)
        let directory = SaveStore.effectiveShared.savesDirectory.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory) }

        try killStreamedRun(model)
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