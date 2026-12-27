import XCTest
@testable import GamePersistence
import GamePresentation
import SandboxScenarios
import SimulationCore
@testable import Noirpx

/// How one load settled on a worker: the arguments of `onLoadCompleted`.
private struct LoadCompletion: Equatable {
    let request: UInt64
    let slot: Int
    let start: StreamedRun.Start?
}

/// Records every whole-file read of a slot's data file (the store's
/// `dataReadObserver`): whether it ran on the main thread, after an optional
/// action, held while the gate is closed.
final class ReadRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var mainThreadFlags: [Bool] = []
    private var gate: DispatchSemaphore?
    private var beforeRead: (@Sendable (Int) -> Void)?

    /// `Thread.isMainThread` of each read so far, in order.
    var threads: [Bool] {
        lock.withLock { mainThreadFlags }
    }

    /// Holds the next read until `releaseGate()` (or the hang limit).
    func closeGate() {
        lock.withLock { gate = DispatchSemaphore(value: 0) }
    }

    /// Lets a held read go on; later reads are not held.
    func releaseGate() {
        let released: DispatchSemaphore? = lock.withLock {
            defer { gate = nil }
            return gate
        }
        released?.signal()
    }

    /// Runs `action` with the slot at each later read, before it is held.
    func setBeforeRead(_ action: @escaping @Sendable (Int) -> Void) {
        lock.withLock { beforeRead = action }
    }

    /// The observer body: records the thread, runs the action, waits at the gate.
    func record(slot: Int) {
        let (gate, action) = lock.withLock {
            mainThreadFlags.append(Thread.isMainThread)
            return (gate, beforeRead)
        }
        action?(slot)
        _ = gate?.wait(timeout: .now() + hostTestHangLimit)
    }
}

/// `.loadRunFromSlot`, the load whose save file the worker reads: on
/// never-started workers (every tick is the test's) with a temporary shared
/// `SaveStore`. Then `GameModel.loadRun` and the corrupted-slot marks, on
/// models with a started simulation thread and a store whose slot reads a
/// `ReadRecorder` sees: the save file is read on the worker, never on main.
final class RunLoadOffMainHostTests: XCTestCase {
    private static let caveSeed: UInt64 = 4_242
    private static let streamedSeed: UInt64 = 0x5717_EA3D_0000_0011

    // MARK: - Helpers

    /// Installs an empty temporary shared save store, removed on teardown.
    private func installTemporaryStore() -> SaveStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_run_load_off_main_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory))
        addTeardownBlock {
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
        }
        return SaveStore.effectiveShared
    }

    private func dataURL(_ slot: Int) -> URL {
        SaveStore.effectiveShared.savesDirectory.appendingPathComponent("slot_\(slot).nrsv")
    }

    /// Writes a Cave Run of `seed` advanced by 10 ticks into `slot` of the
    /// shared store, as the worker does, with run identity `identity` (copy of
    /// `StreamedRunSaveSlotHostTests.writeCaveSave`). Returns the sidecar written.
    @discardableResult
    private func writeCaveSave(seed: UInt64, slot: Int, identity: UUID) throws -> SaveSlotMetadata {
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        let wand = run.wands[0]
        let wc = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick,
                               startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        let bytes = try SaveCodec().encodeRun(try RunSavePreparation.saveState(run: run, wandController: wc))
        var metadata = SaveSlotMetadataExtraction().metadata(from: run, slot: slot, date: Date(),
                                                             fileSize: bytes.count)
        metadata.runIdentity = identity
        try SaveStore.effectiveShared.save(slot: slot, runBytes: bytes, metadata: metadata)
        return metadata
    }

    /// Starts a `streamedSeed` streamed run at the spawn pad on a fresh
    /// worker and saves it to `slot` of the shared store.
    private func writeStreamedSave(slot: Int) throws {
        let worker = SimulationWorker()
        worker.enqueueRunStart(.newStreamedRun(seed: Self.streamedSeed, start: .spawnPad))
        worker.pump(steps: 0)
        XCTAssertNotNil(worker.streamedRunForTesting, "streamed run never started")
        var saved = false
        worker.onSaveCompleted = { _, _, _ in saved = true }
        worker.onSaveFailed = { _, _, error in XCTFail("Save failed: \(error)") }
        worker.enqueueCommand(.saveRun(slot: slot, request: 1), targetTick: 0)
        worker.pump(steps: 0)
        XCTAssertTrue(saved, "streamed save never completed")
    }

    /// The opened payload of `slot`; throws on any other outcome.
    private func openedPayload(_ store: SaveStore, slot: Int) throws -> SlotPayload {
        var opened: SlotPayload?
        if case .opened(let payload) = try store.openPayload(slot: slot) {
            opened = payload
        }
        return try XCTUnwrap(opened, "slot \(slot) does not open")
    }

    /// A fresh worker that records its load outcomes into `completions` and
    /// fails the test on a failed load.
    private func loadingWorker(_ completions: @escaping (LoadCompletion) -> Void) -> SimulationWorker {
        let worker = SimulationWorker()
        worker.onLoadCompleted = { request, slot, start in
            completions(LoadCompletion(request: request, slot: slot, start: start))
        }
        worker.onLoadFailed = { _, _, error in XCTFail("Load failed: \(error)") }
        return worker
    }

    /// Small valid scenario on a 32x32 world, 10 ticks long.
    private func fixtureScenario() -> SandboxScenario {
        SandboxScenario(
            id: "fixture", title: "Fixture", summary: "A small valid scenario.",
            durationTicks: 10, durationRationale: "Covers the scripted inputs.",
            worldWidth: 32, worldHeight: 32, seed: 1,
            layout: SandboxLayout(shapes: [SandboxShape(.solid, SandboxRect(x: 1, y: 1, width: 30, height: 5))],
                                  player: CellPosition(x: 10, y: 6), creatures: [], spells: []),
            inputs: [],
            camera: SandboxCamera(center: CellPosition(x: 16, y: 16), longEdgeCells: 32)
        )
    }

    // MARK: - Loads like `.loadRun`

    func testLoadRunFromSlotLoadsLikeLoadRun() throws {
        let store = installTemporaryStore()
        let identity = UUID()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: identity)
        try writeStreamedSave(slot: 2)

        for slot in [1, 2] {
            guard case .success(let data, let metadata) = try store.load(slot: slot) else {
                return XCTFail("Slot \(slot) does not load")
            }
            var byBytes: [LoadCompletion] = []
            var fromSlot: [LoadCompletion] = []
            let bytesWorker = loadingWorker { byBytes.append($0) }
            let slotWorker = loadingWorker { fromSlot.append($0) }
            bytesWorker.enqueueRunStart(.loadRun(slot: slot, bytes: [UInt8](data),
                                                 runIdentity: metadata.runIdentity, request: 7))
            slotWorker.enqueueRunStart(.loadRunFromSlot(payload: try openedPayload(store, slot: slot), request: 7))
            bytesWorker.pump(steps: 0)
            slotWorker.pump(steps: 0)

            XCTAssertEqual(byBytes.count, 1, "slot \(slot)")
            XCTAssertEqual(fromSlot, byBytes, "slot \(slot)")
            XCTAssertEqual(slotWorker.runStartsApplied(), 1, "slot \(slot)")
            XCTAssertEqual(slotWorker.sessionSeedForTesting, bytesWorker.sessionSeedForTesting, "slot \(slot)")
            XCTAssertEqual(slotWorker.runGenerationForTesting, bytesWorker.runGenerationForTesting, "slot \(slot)")
            XCTAssertEqual(slotWorker.readFront().runGeneration, bytesWorker.readFront().runGeneration,
                           "slot \(slot)")
            XCTAssertEqual(slotWorker.readFront().tick, bytesWorker.readFront().tick, "slot \(slot)")
            XCTAssertEqual(slotWorker.readFront().snapshot.digest, bytesWorker.readFront().snapshot.digest,
                           "slot \(slot)")
            XCTAssertEqual(slotWorker.caveRunForTesting?.sessionDigest, bytesWorker.caveRunForTesting?.sessionDigest,
                           "slot \(slot)")
            XCTAssertEqual(slotWorker.streamedRunForTesting?.snapshot.digest,
                           bytesWorker.streamedRunForTesting?.snapshot.digest, "slot \(slot)")
            if slot == 1 {
                XCTAssertEqual(slotWorker.caveRunForTesting?.seed, Self.caveSeed)
                XCTAssertEqual(fromSlot, [LoadCompletion(request: 7, slot: 1, start: nil)])
                // The loaded Cave Run keeps the sidecar's identity for its saves.
                var savedIdentity: UUID?
                slotWorker.onSaveCompleted = { _, _, saved in savedIdentity = saved.runIdentity }
                slotWorker.onSaveFailed = { _, _, error in XCTFail("Save failed: \(error)") }
                slotWorker.enqueueCommand(.saveRun(slot: 3, request: 8), targetTick: 0)
                slotWorker.pump(steps: 0)
                XCTAssertEqual(savedIdentity, identity)
            } else {
                XCTAssertNotNil(slotWorker.streamedRunForTesting)
                XCTAssertEqual(fromSlot, [LoadCompletion(request: 7, slot: 2, start: .spawnPad)])
            }
        }
    }

    // MARK: - A failed read

    func testPayloadReadFailureCallsOnLoadFailedAndKeepsRun() throws {
        let store = installTemporaryStore()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        let worker = SimulationWorker()
        worker.enqueueRunStart(.startSandbox(fixtureScenario()))
        worker.pump(steps: 3)
        let sandboxBefore = try XCTUnwrap(worker.sandboxStateForTesting, "sandbox never started")
        let generationBefore = worker.runGenerationForTesting
        let frontBefore = worker.readFront()
        let appliedBefore = worker.runStartsApplied()

        let payload = try openedPayload(store, slot: 1)
        let handle = try FileHandle(forWritingTo: dataURL(1))
        try handle.truncate(atOffset: 16)
        try handle.close()

        var completed = 0
        var failures: [(UInt64, Int, Error)] = []
        worker.onLoadCompleted = { _, _, _ in completed += 1 }
        worker.onLoadFailed = { request, slot, error in failures.append((request, slot, error)) }
        worker.enqueueRunStart(.loadRunFromSlot(payload: payload, request: 9))
        worker.pump(steps: 0)

        XCTAssertEqual(completed, 0)
        XCTAssertEqual(failures.count, 1)
        let failure = try XCTUnwrap(failures.first)
        XCTAssertEqual(failure.0, 9)
        XCTAssertEqual(failure.1, 1)
        guard case SaveStoreError.readFailed(let cause) = failure.2 else {
            return XCTFail("Expected readFailed, got \(failure.2)")
        }
        XCTAssertEqual(cause as? SlotPayloadReadError, .changedDuringRead)
        XCTAssertEqual(worker.runStartsApplied(), appliedBefore + 1, "the run start is marked applied")
        XCTAssertEqual(worker.runGenerationForTesting, generationBefore)
        let sandboxAfter = try XCTUnwrap(worker.sandboxStateForTesting, "the sandbox ended")
        XCTAssertEqual(sandboxAfter.completedTicks, sandboxBefore.completedTicks)
        XCTAssertEqual(sandboxAfter.sessionDigest, sandboxBefore.sessionDigest)
        XCTAssertNil(worker.caveRunForTesting)
        XCTAssertEqual(worker.readFront().runGeneration, frontBefore.runGeneration)
        XCTAssertEqual(worker.readFront().snapshot.digest, frontBefore.snapshot.digest)
        XCTAssertFalse(payload.isOpen)
    }

    // MARK: - A refused save

    func testRefusedCaveLoadKeepsSandboxAndGeneration() throws {
        let store = installTemporaryStore()
        try writeDamagedCaveSave()
        let error = try assertRefusedLoadKeepsSandbox(store: store)
        XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
    }

    func testSaveRefusedAtRestoreKeepsSandboxAndGeneration() throws {
        let store = installTemporaryStore()
        try writeRestoreRejectedCaveSave()
        let error = try assertRefusedLoadKeepsSandbox(store: store)
        XCTAssertEqual(error as? SaveError, .worldMetadataMismatch, "\(error)")
    }

    func testAcceptedCaveLoadEndsSandboxWithOneNewGeneration() throws {
        let store = installTemporaryStore()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        let worker = SimulationWorker()
        worker.enqueueRunStart(.startSandbox(fixtureScenario()))
        worker.pump(steps: 3)
        XCTAssertNotNil(worker.sandboxStateForTesting, "sandbox never started")
        let generationBefore = worker.runGenerationForTesting

        var completed = 0
        worker.onLoadCompleted = { _, _, _ in completed += 1 }
        worker.onLoadFailed = { _, _, error in XCTFail("Load failed: \(error)") }
        worker.enqueueRunStart(.loadRunFromSlot(payload: try openedPayload(store, slot: 1), request: 9))
        worker.pump(steps: 0)

        XCTAssertEqual(completed, 1)
        XCTAssertNil(worker.sandboxStateForTesting, "an accepted load ends the sandbox")
        XCTAssertEqual(worker.caveRunForTesting?.seed, Self.caveSeed)
        XCTAssertEqual(worker.runGenerationForTesting, generationBefore + 1)
        let front = worker.readFront()
        XCTAssertNil(front.sandbox)
        XCTAssertEqual(front.seed, Self.caveSeed)
        XCTAssertEqual(front.runGeneration, generationBefore + 1)
    }

    /// Loads slot 1 of `store` on a worker playing a scenario, expects one
    /// refusal that changes nothing, and returns its error.
    private func assertRefusedLoadKeepsSandbox(store: SaveStore) throws -> Error {
        let worker = SimulationWorker()
        worker.enqueueRunStart(.startSandbox(fixtureScenario()))
        worker.pump(steps: 3)
        let sandboxBefore = try XCTUnwrap(worker.sandboxStateForTesting, "sandbox never started")
        let generationBefore = worker.runGenerationForTesting
        let frontBefore = worker.readFront()
        let appliedBefore = worker.runStartsApplied()

        let payload = try openedPayload(store, slot: 1)
        var completed = 0
        var failures: [(UInt64, Int, Error)] = []
        worker.onLoadCompleted = { _, _, _ in completed += 1 }
        worker.onLoadFailed = { request, slot, error in failures.append((request, slot, error)) }
        worker.enqueueRunStart(.loadRunFromSlot(payload: payload, request: 9))
        worker.pump(steps: 0)

        XCTAssertEqual(completed, 0)
        XCTAssertEqual(failures.count, 1)
        let failure = try XCTUnwrap(failures.first)
        XCTAssertEqual(failure.0, 9)
        XCTAssertEqual(failure.1, 1)
        XCTAssertEqual(worker.runStartsApplied(), appliedBefore + 1, "the run start is marked applied")
        XCTAssertEqual(worker.runGenerationForTesting, generationBefore)
        let sandboxAfter = try XCTUnwrap(worker.sandboxStateForTesting, "the sandbox ended")
        XCTAssertEqual(sandboxAfter.completedTicks, sandboxBefore.completedTicks)
        XCTAssertEqual(sandboxAfter.sessionDigest, sandboxBefore.sessionDigest)
        XCTAssertNil(worker.caveRunForTesting)
        let frontAfter = worker.readFront()
        XCTAssertEqual(frontAfter.runGeneration, frontBefore.runGeneration)
        XCTAssertEqual(frontAfter.snapshot.digest, frontBefore.snapshot.digest)
        XCTAssertEqual(frontAfter.sandbox?.completedTicks, frontBefore.sandbox?.completedTicks)
        XCTAssertFalse(payload.isOpen)
        return failure.2
    }

    // MARK: - Payload lifetime

    func testPayloadClosedAfterWorkerProcessesIt() throws {
        let store = installTemporaryStore()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        var completions: [LoadCompletion] = []
        let worker = loadingWorker { completions.append($0) }
        weak var weakPayload: SlotPayload?
        do {
            let payload = try openedPayload(store, slot: 1)
            weakPayload = payload
            XCTAssertTrue(payload.isOpen)
            worker.enqueueRunStart(.loadRunFromSlot(payload: payload, request: 1))
            worker.pump(steps: 0)
            XCTAssertFalse(payload.isOpen, "the worker's read closes the descriptor")
            XCTAssertEqual(payload.fileDescriptor, -1)
        }
        XCTAssertEqual(completions, [LoadCompletion(request: 1, slot: 1, start: nil)])
        XCTAssertNil(weakPayload, "the worker keeps no reference to a processed payload")
    }

    func testDroppedLoadCommandClosesThePayload() throws {
        let store = installTemporaryStore()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        weak var weakPayload: SlotPayload?
        var descriptor: Int32 = -1
        do {
            let worker = SimulationWorker()
            let payload = try openedPayload(store, slot: 1)
            weakPayload = payload
            descriptor = payload.fileDescriptor
            worker.enqueueRunStart(.loadRunFromSlot(payload: payload, request: 1))
            XCTAssertNotEqual(fcntl(descriptor, F_GETFD), -1, "the payload's descriptor is open while queued")
        }
        XCTAssertGreaterThanOrEqual(descriptor, 0)
        XCTAssertNil(weakPayload, "releasing the worker releases its queued payload")
        XCTAssertEqual(fcntl(descriptor, F_GETFD), -1, "the dropped payload's descriptor is closed")
    }

    // MARK: - Model helpers

    /// Installs an empty temporary shared save store whose slot reads
    /// `recorder` sees. Teardown releases the gate first, then the store.
    private func installRecordingStore() -> (SaveStore, ReadRecorder) {
        let recorder = ReadRecorder()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_run_load_off_main_\(UUID().uuidString)")
        SaveStore.setSharedForTesting(SaveStore(directory: directory, dataReadObserver: { slot in
            recorder.record(slot: slot)
        }))
        addTeardownBlock {
            recorder.releaseGate()
            SaveStore.setSharedForTesting(nil)
            try? FileManager.default.removeItem(at: directory)
        }
        return (SaveStore.effectiveShared, recorder)
    }

    /// A title-screen model with its simulation thread started, on a fresh
    /// recording store.
    @MainActor
    private func makeThreadedModel() -> (GameModel, SaveStore, ReadRecorder) {
        let (store, recorder) = installRecordingStore()
        return (GameModel(settingsStorage: InMemorySettingsStorage()), store, recorder)
    }

    /// Spins the main run loop until the model settles its pending load or
    /// save; returns how it settled (nil at the hang limit).
    @MainActor
    private func waitUntilSettled(_ model: GameModel) -> GameModel.RunRequestEvent? {
        var settled: GameModel.RunRequestEvent?
        model.onRunRequestSettled = { settled = $0 }
        defer { model.onRunRequestSettled = nil }
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while settled == nil, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return settled
    }

    /// A Cave Run save in slot 1 whose header and sidecar are valid but whose
    /// bytes from index 24 on are 0xFF, so the worker's decode rejects it as
    /// damaged content. Written without the store, so the recorder sees no read.
    private func writeDamagedCaveSave() throws {
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        var data = try Data(contentsOf: dataURL(1))
        for index in 24..<data.count { data[index] = 0xFF }
        try data.write(to: dataURL(1))
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](data))) { error in
            XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
        }
        XCTAssertEqual(SaveStore.effectiveShared.slotStatuses()[0].metadata?.seed, Self.caveSeed)
    }

    /// A Cave Run save in slot 1 that decodes but that `CaveRun.restore`
    /// refuses: its saved world spawn is not the generated world's.
    private func writeRestoreRejectedCaveSave() throws {
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        let state = try SaveCodec().decodeRun([UInt8](try Data(contentsOf: dataURL(1))))
        let altered = RunSaveState(
            seed: state.seed, tick: state.tick, randomState: state.randomState,
            storedDigest: state.storedDigest, chunks: state.chunks, commands: state.commands,
            chunkFlows: state.chunkFlows,
            characterPosition: state.characterPosition, characterGrounded: state.characterGrounded,
            characterVerticalVelocity: state.characterVerticalVelocity,
            characterVerticalRemainder: state.characterVerticalRemainder,
            characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            characterFallStartY: state.characterFallStartY,
            healthThousandths: state.healthThousandths, runGold: state.runGold, runKills: state.runKills,
            level: state.level, biomeName: state.biomeName, outcome: state.outcome,
            causeOfDeath: state.causeOfDeath, lastDamageCause: state.lastDamageCause,
            playerStatuses: state.playerStatuses,
            runStartTick: state.runStartTick,
            fallLimit: state.fallLimit, nextCreatureId: state.nextCreatureId,
            maxGlobalExcavations: state.maxGlobalExcavations, globalExcavatedCells: state.globalExcavatedCells,
            wormExcavations: state.wormExcavations, activePerks: state.activePerks,
            flaskCapacity: state.flaskCapacity, flaskContents: state.flaskContents,
            wands: state.wands, wandRuntimes: state.wandRuntimes,
            worldWidth: state.worldWidth, worldHeight: state.worldHeight,
            worldSpawn: CellPosition(x: state.worldSpawn.x + 1, y: state.worldSpawn.y),
            worldExtentsMinX: state.worldExtentsMinX, worldExtentsMinY: state.worldExtentsMinY,
            worldExtentsMaxX: state.worldExtentsMaxX, worldExtentsMaxY: state.worldExtentsMaxY,
            creatures: state.creatures, biomeHazards: state.biomeHazards,
            nextHazardId: state.nextHazardId, modifiers: state.modifiers,
            pickups: state.pickups, nextPickupId: state.nextPickupId,
            sanctuary: state.sanctuary, debris: state.debris, boss: state.boss,
            carriedParts: state.carriedParts
        )
        let bytes = try SaveCodec().encodeRun(altered)
        try Data(bytes).write(to: dataURL(1))
        let decoded = try SaveCodec().decodeRun(bytes)
        XCTAssertThrowsError(try CaveRun.restore(from: decoded)) { error in
            XCTAssertEqual(error as? SaveError, .worldMetadataMismatch, "\(error)")
        }
    }

    /// Title screen after the worker rejected the damaged slot 1, now marked.
    @MainActor
    private func makeMarkedModel() throws -> (GameModel, SaveStore, ReadRecorder) {
        let (model, store, recorder) = makeThreadedModel()
        try writeDamagedCaveSave()
        model.refreshSaveSlots()
        try model.loadRun(slot: 1)
        XCTAssertEqual(waitUntilSettled(model), .loadFailed)
        XCTAssertEqual(model.saveError, "Slot 1: save is damaged")
        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        return (model, store, recorder)
    }

    // MARK: - GameModel.loadRun reads on the worker

    @MainActor
    func testLoadRunReturnsBeforeTheWorkerReadsTheSlot() throws {
        let (model, _, recorder) = makeThreadedModel()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        recorder.closeGate()

        try model.loadRun(slot: 1)
        XCTAssertTrue(model.isRunLoadPending)
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while recorder.threads.isEmpty, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(recorder.threads, [false], "the worker reads the slot")
        XCTAssertTrue(model.isRunLoadPending, "the load waits for the held read")
        XCTAssertEqual(model.appScreen, .title)

        recorder.releaseGate()
        XCTAssertEqual(waitUntilSettled(model), .loadCompleted)
        XCTAssertEqual(recorder.threads, [false])
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(model.appScreen, .playing)
    }

    @MainActor
    func testLoadRunOpenFailureLeavesSeedEntryOpen() throws {
        let (model, store, recorder) = makeThreadedModel()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        try FileManager.default.removeItem(at: store.savesDirectory.appendingPathComponent("slot_1.meta.json"))
        model.handleActionTag(.titleSeedEntry)
        XCTAssertTrue(model.seedEntryOpen)

        XCTAssertThrowsError(try model.loadRun(slot: 1)) { error in
            guard case SaveStoreError.missingFile(_) = error else {
                return XCTFail("Expected missingFile, got \(error)")
            }
        }

        XCTAssertTrue(model.seedEntryOpen, "a slot that does not open leaves the seed entry open")
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(recorder.threads, [], "a slot that does not open is never read")
    }

    @MainActor
    func testLoadRunSuccessClosesSeedEntry() throws {
        let (model, _, recorder) = makeThreadedModel()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        model.handleActionTag(.titleSeedEntry)
        XCTAssertTrue(model.seedEntryOpen)

        try model.loadRun(slot: 1)
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertTrue(model.isRunLoadPending)

        XCTAssertEqual(waitUntilSettled(model), .loadCompleted)
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(recorder.threads, [false])
    }

    // MARK: - Corrupted-slot marks compare file identity

    @MainActor
    func testSlotChangedDuringReadIsNotMarked() throws {
        let (model, _, recorder) = makeThreadedModel()
        try writeCaveSave(seed: Self.caveSeed, slot: 1, identity: UUID())
        let url = dataURL(1)
        recorder.setBeforeRead { _ in
            guard let handle = try? FileHandle(forWritingTo: url) else { return }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data([0]))
            try? handle.close()
        }

        try model.loadRun(slot: 1)

        XCTAssertEqual(waitUntilSettled(model), .loadFailed)
        XCTAssertEqual(model.saveError, "Slot 1: could not read the save")
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(recorder.threads, [false])
    }

    @MainActor
    func testDamagedLoadMarksWithoutMainThreadRead() throws {
        let (_, _, recorder) = try makeMarkedModel()
        XCTAssertEqual(recorder.threads, [false], "only the worker read the slot")
    }

    @MainActor
    func testRefreshAfterMarkDoesNoMainThreadRead() throws {
        let (model, store, recorder) = try makeMarkedModel()
        let identity = try XCTUnwrap(store.slotFileIdentity(slot: 1))

        model.refreshSaveSlots()

        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        XCTAssertEqual(recorder.threads, [false], "the refresh reads no slot file")
        XCTAssertEqual(store.slotFileIdentity(slot: 1), identity)
    }

    @MainActor
    func testMarkedSlotDeleteDoesNoMainThreadRead() throws {
        let (model, store, recorder) = try makeMarkedModel()
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(1))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 1))

        model.handleActionTag(.slotDeleteConfirm)

        let directory = store.savesDirectory
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("slot_1.nrsv").path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("slot_1.meta.json").path))
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .empty)
        XCTAssertEqual(recorder.threads, [false], "the delete reads no slot file")
    }

    @MainActor
    func testInPlaceModificationDropsTheMark() throws {
        let (model, store, recorder) = try makeMarkedModel()
        let path = dataURL(1).path
        let before = try XCTUnwrap(store.slotFileIdentity(slot: 1))
        let modified = try XCTUnwrap(
            FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)
        let handle = try FileHandle(forWritingTo: dataURL(1))
        try handle.seek(toOffset: 24)
        try handle.write(contentsOf: Data([0xFE]))
        try handle.close()
        try FileManager.default.setAttributes([.modificationDate: modified.addingTimeInterval(60)], ofItemAtPath: path)
        let after = try XCTUnwrap(store.slotFileIdentity(slot: 1))
        XCTAssertEqual(after.inode, before.inode, "written in place")
        XCTAssertEqual(after.size, before.size)

        model.refreshSaveSlots()

        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, Self.caveSeed)
        XCTAssertEqual(recorder.threads, [false])
    }

    /// The accepted tradeoff, in the safe direction: the mark keys the file,
    /// not its bytes, so rewriting the same bytes ends it.
    @MainActor
    func testByteIdenticalRewriteDropsTheMark() throws {
        let (model, store, recorder) = try makeMarkedModel()
        let bytes = try Data(contentsOf: dataURL(1))
        let sidecarURL = store.savesDirectory.appendingPathComponent("slot_1.meta.json")
        let sidecar = try Data(contentsOf: sidecarURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let metadata = try decoder.decode(SaveSlotMetadata.self, from: sidecar)

        try store.save(slot: 1, runBytes: [UInt8](bytes), metadata: metadata)
        XCTAssertEqual(try Data(contentsOf: dataURL(1)), bytes, "the same bytes")
        model.refreshSaveSlots()

        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, Self.caveSeed)
        XCTAssertEqual(recorder.threads, [false])
    }
}
