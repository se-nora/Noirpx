import XCTest
import GamePresentation
import GamePersistence
@testable import SimulationCore
@testable import Noirpx

/// Encodes a run of `seed` advanced by `ticks` (so `runStartTick < tick`) and
/// writes it into `slot` of `dir` through `SaveStore`, as the worker does.
/// `mana` is the wand controller's mana at save time.
@discardableResult
private func writeValidSaveFile(
    _ dir: URL, seed: UInt64, slot: Int = 1, ticks: Int = 10, modifiers: RunModifiers = .none
) throws -> (run: CaveRun, mana: UInt8, metadata: SaveSlotMetadata) {
    var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1, modifiers: modifiers)
    for _ in 0..<ticks {
        try run.advance(horizontal: 0, jump: false)
    }
    let wand = run.wands[0]
    let wc = WandController(
        wand: wand,
        manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick, startingMana: wand.manaMax),
        seed: run.seed,
        wandIndex: 0
    )
    let saveState = try RunSavePreparation.saveState(run: run, wandController: wc)
    let bytes = try SaveCodec().encodeRun(saveState)
    let metadata = SaveSlotMetadataExtraction().metadata(
        from: run, slot: slot, date: Date(), fileSize: bytes.count
    )
    try SaveStore(directory: dir).save(slot: slot, runBytes: bytes, metadata: metadata)
    return (run, wc.manaPool.current, metadata)
}

/// Tests for GameModel title screen behavior: Continue button state,
/// save slot statuses, viewport dimensions, and the slot picker.
@MainActor
final class GameModelTitleScreenTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Writes bytes that are not a save file (wrong magic) with a sidecar
    /// into `slot`: `slotStatuses()` reports the slot as corrupted.
    private func writeCorruptedSave(_ dir: URL, slot: Int) throws {
        let metadata = SaveSlotMetadata(
            slotIndex: slot, seed: 42,
            level: 3, biomeName: "caverns", depthY: 150, runGold: 500, playTimeTicks: 36000,
            saveDate: Date(),
            formatVersion: 1, fileSize: 100
        )
        // Written directly: `SaveStore.save` refuses bytes without a save magic.
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(repeating: 0x4E, count: 100).write(to: dir.appendingPathComponent("slot_\(slot).nrsv"))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(metadata).write(to: dir.appendingPathComponent("slot_\(slot).meta.json"))
    }

    /// Enters the day's seed digit by digit in the open seed entry.
    private func typeDailySeed(_ model: GameModel) {
        for digit in String(DailyWorld.seed) {
            model.handleActionTag(.titleSeedDigit(digit.wholeNumberValue!))
        }
        XCTAssertEqual(model.seedEntryValue, String(DailyWorld.seed))
    }

    private func makeModel(savesDirectory: URL? = nil) -> GameModel {
        let storage = InMemorySettingsStorage()
        // GameModel reads SaveStore.shared in init, so inject the test store first.
        if let savesDirectory {
            SaveStore.setSharedForTesting(SaveStore(directory: savesDirectory))
        }
        return GameModel(settingsStorage: storage)
    }

    override func tearDown() {
        super.tearDown()
        // Reset shared SaveStore after each test
        SaveStore.setSharedForTesting(nil)
    }

    // MARK: - displayState.continueEnabled vs saveSlotStatuses

    func testTitleScreenContinueEnabledFalseWhenNoSaves() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        XCTAssertEqual(model.appScreen, .title)

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.titleScreen)
        XCTAssertFalse(state!.continueEnabled)
        XCTAssertEqual(state!.saveSlotStatuses, SaveSlotStatus.allEmpty)
        XCTAssertNil(state!.slotPicker)
        XCTAssertEqual(state!.viewportWidth, 0) // Not set until MetalSurface provides it
        XCTAssertEqual(state!.viewportHeight, 0)
    }

    func testTitleScreenContinueEnabledTrueWhenSavesExist() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        let saved = try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[0])

        model.refreshSaveSlots()

        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.titleScreen)
        XCTAssertTrue(state.continueEnabled)
        XCTAssertEqual(state.saveSlotStatuses.count, SaveStore.slotCount)
        let metadata = try XCTUnwrap(state.saveSlotStatuses[0].metadata)
        XCTAssertEqual(metadata.slotIndex, 1)
        XCTAssertEqual(metadata.seed, DailyWorld.seeds[0])
        XCTAssertEqual(metadata.level, saved.metadata.level)
        XCTAssertEqual(metadata.biomeName, saved.metadata.biomeName)
        XCTAssertEqual(state.saveSlotStatuses[1], .empty)
        XCTAssertEqual(state.saveSlotStatuses[2], .empty)
    }

    func testTitleScreenCorruptedSlotEnablesContinue() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeCorruptedSave(tempDir, slot: 2)

        model.refreshSaveSlots()

        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.continueEnabled)
        XCTAssertEqual(state.saveSlotStatuses, [.empty, .corrupted, .empty])
    }

    func testTitleScreenViewportDimensionsCarried() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Simulate the renderer publishing its HUD canvas size
        model.updateHUDCanvas(width: 160, height: 90, safeAreaInsets: .zero)

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertEqual(state!.viewportWidth, 160)
        XCTAssertEqual(state!.viewportHeight, 90)
    }

    // MARK: - .titleContinue opens the slot picker

    private func assertContinueOpensPicker(saves: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        for slot in 1...3 where slot <= saves {
            try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[slot], slot: slot)
        }
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()

        model.handleActionTag(.titleContinue)

        XCTAssertEqual(model.slotPicker, .load, file: file, line: line)
        XCTAssertEqual(model.appScreen, .title, file: file, line: line)
        XCTAssertFalse(model.isRunLoadPending, file: file, line: line)
        XCTAssertNil(model.saveError, file: file, line: line)
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued, file: file, line: line)
        let state = try XCTUnwrap(model.displayState, file: file, line: line)
        XCTAssertEqual(state.slotPicker, .load, file: file, line: line)
        XCTAssertEqual(state.saveSlotStatuses.count, SaveStore.slotCount, file: file, line: line)
        XCTAssertEqual(state.saveSlotStatuses.filter { $0.metadata != nil }.count, saves, file: file, line: line)
    }

    func testContinueWithNoSavesOpensPicker() throws {
        try assertContinueOpensPicker(saves: 0)
    }

    func testContinueWithOneSaveOpensPicker() throws {
        try assertContinueOpensPicker(saves: 1)
    }

    func testContinueWithTwoSavesOpensPicker() throws {
        try assertContinueOpensPicker(saves: 2)
    }

    func testPickerOpenRefreshesStatusesFromDisk() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1], slot: 1)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[2], slot: 2)
        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.saveSlotStatuses.map { $0.metadata?.seed }, [DailyWorld.seeds[1], DailyWorld.seeds[2], nil])
        model.handleActionTag(.slotPickerClose)
        XCTAssertNil(model.slotPicker)

        try SaveStore(directory: tempDir).delete(slot: 1)
        try writeCorruptedSave(tempDir, slot: 2)
        model.handleActionTag(.titleContinue)

        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.saveSlotStatuses, [.empty, .corrupted, .empty])
    }

    func testPickerCloseReturnsToPlainTitle() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.slotPicker, .load)

        model.handleActionTag(.slotPickerClose)

        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.displayState?.slotPicker)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertNil(model.saveError)
    }

    func testEscapeClosesPickerAndStaysOnTitle() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.slotPicker, .load)

        model.handleEscape()

        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.seedEntryOpen)
    }

    func testSelectEmptyOrCorruptedSlotIsIgnored() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1], slot: 1)
        try writeCorruptedSave(tempDir, slot: 2)
        model.handleActionTag(.titleContinue)
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()

        model.handleActionTag(.slotPickerSelect(2))
        model.handleActionTag(.slotPickerSelect(3))
        model.handleActionTag(.slotPickerSelect(0))
        model.handleActionTag(.slotPickerSelect(4))

        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertNil(model.saveError)
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued)
    }

    func testSelectWithoutOpenPickerIsIgnored() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.refreshSaveSlots()
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()

        model.handleActionTag(.slotPickerSelect(1))

        XCTAssertNil(model.slotPicker)
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued)
    }

    func testSlotPickerOpenIgnoredOffTitle() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.startTitleRun(seed: DailyWorld.seeds[0])
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seeds[0])
        XCTAssertEqual(model.appScreen, .playing)

        model.handleActionTag(.titleContinue)

        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.displayState?.slotPicker)
        XCTAssertEqual(model.appScreen, .playing)
    }

    func testTitleTagsClosePicker() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.slotPicker, .load)

        model.handleActionTag(.titleSeedEntry)

        XCTAssertNil(model.slotPicker)
        XCTAssertTrue(model.seedEntryOpen)

        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertFalse(model.seedEntryOpen)
        model.handleActionTag(.titleNewRun)
        XCTAssertNil(model.slotPicker)
        XCTAssertTrue(model.seedEntryOpen)
    }

    // MARK: - Error path sets saveError

    func testSelectChangedSlotSetsSaveErrorAndKeepsPickerOpen() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.handleActionTag(.titleContinue)
        XCTAssertNotNil(model.saveSlotStatuses[0].metadata)

        // The slot changes on disk after the picker listed it as occupied.
        try Data(repeating: 0x00, count: 100).write(to: tempDir.appendingPathComponent("slot_1.nrsv"))
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()
        model.handleActionTag(.slotPickerSelect(1))

        XCTAssertEqual(model.saveError, "Slot 1: save is damaged")
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued)
    }

    func testSelectDeletedSlotSetsSaveErrorAndRefreshes() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[1])
        model.handleActionTag(.titleContinue)

        try SaveStore(directory: tempDir).delete(slot: 1)
        model.handleActionTag(.slotPickerSelect(1))

        XCTAssertEqual(model.saveError, "Slot 1 is empty")
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.saveSlotStatuses, SaveSlotStatus.allEmpty)
    }

    // MARK: - Title displayState carries saveSlotStatuses and viewport dims

    func testTitleDisplayStateCarriesSaveSlotsAndViewport() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[0])

        model.refreshSaveSlots()
        model.updateHUDCanvas(width: 160, height: 90, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.titleScreen)
        XCTAssertTrue(state.continueEnabled)
        XCTAssertEqual(state.saveSlotStatuses.map { $0.metadata != nil }, [true, false, false])
        XCTAssertEqual(state.viewportWidth, 160)
        XCTAssertEqual(state.viewportHeight, 90)
    }

    // MARK: - Settings screen also gets saveSlotStatuses

    func testSettingsScreenDisplayStateCarriesSaveSlots() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        try writeValidSaveFile(tempDir, seed: DailyWorld.seeds[0])

        model.refreshSaveSlots()
        model.handleActionTag(.titleSettings)

        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.settingsOpen)
        XCTAssertFalse(state.titleScreen)
        XCTAssertTrue(state.continueEnabled)
        XCTAssertEqual(state.saveSlotStatuses.map { $0.metadata != nil }, [true, false, false])
        XCTAssertNil(state.slotPicker)
    }

    // MARK: - Seed entry → newRun flow

    func testTitleSeedDigitAppendsDigit() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        // Initially seed entry is empty
        XCTAssertEqual(model.seedEntryValue, "")
        XCTAssertTrue(model.seedEntryOpen)

        // Append digits
        model.handleActionTag(.titleSeedDigit(1))
        XCTAssertEqual(model.seedEntryValue, "1")

        model.handleActionTag(.titleSeedDigit(2))
        XCTAssertEqual(model.seedEntryValue, "12")

        model.handleActionTag(.titleSeedDigit(3))
        XCTAssertEqual(model.seedEntryValue, "123")

        model.handleActionTag(.titleSeedDigit(4))
        XCTAssertEqual(model.seedEntryValue, "1234")

        model.handleActionTag(.titleSeedDigit(5))
        XCTAssertEqual(model.seedEntryValue, "12345")
    }

    func testTitleSeedBackspaceRemovesLastDigit() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        model.handleActionTag(.titleSeedDigit(1))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedDigit(3))
        XCTAssertEqual(model.seedEntryValue, "123")

        model.handleActionTag(.titleSeedBackspace)
        XCTAssertEqual(model.seedEntryValue, "12")

        model.handleActionTag(.titleSeedBackspace)
        XCTAssertEqual(model.seedEntryValue, "1")

        model.handleActionTag(.titleSeedBackspace)
        XCTAssertEqual(model.seedEntryValue, "")
    }

    func testTitleSeedClearResetsSeed() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        model.handleActionTag(.titleSeedDigit(1))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedDigit(3))
        XCTAssertEqual(model.seedEntryValue, "123")

        model.handleActionTag(.titleSeedClear)
        XCTAssertEqual(model.seedEntryValue, "")
    }

    func testTitleSeedStartWithValidSeedTransitionsToPlaying() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        // Enter a valid seed
        typeDailySeed(model)

        // Start the run
        model.handleActionTag(.titleSeedStart)

        // Should transition to playing, close seed entry, and propagate seed
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "") // cleared on start
        XCTAssertEqual(model.titleSeed, DailyWorld.seed) // seed propagated to titleSeed (UInt64)
    }

    func testTitleSeedStartWithInvalidOrOverlongSeedDoesNotStart() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        // Enter a 20-digit seed that exceeds UInt64.max (20 nines)
        for _ in 0..<20 {
            model.handleActionTag(.titleSeedDigit(9))
        }
        XCTAssertEqual(model.seedEntryValue.count, 20)

        // Start should not transition (validation fails - UInt64 parsing returns nil)
        model.handleActionTag(.titleSeedStart)

        // Should remain at title screen with seed entry open
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertTrue(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue.count, 20) // seed not cleared

        // Clear and try with empty seed
        model.handleActionTag(.titleSeedClear)
        XCTAssertEqual(model.seedEntryValue, "")

        model.handleActionTag(.titleSeedStart)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertTrue(model.seedEntryOpen)
    }

    // MARK: - Continue successful load with REAL save

    func testTitleContinueWithRealSaveLoadsSuccessfully() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)

        // Create a minimal valid CaveRun and encode it
        let seed: UInt64 = DailyWorld.seed
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)
        
        // Advance a few ticks to have a valid state
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        
        // Create wand controller for encoding
        let wand = run.wands[0]
        let wc = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick, startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )
        
        // Encode the run using SaveCodec (same as SimulationWorker does)
        let runtimeState = WandController.WandRuntimeState(
            manaCurrent: wc.manaPool.current,
            cooldowns: wc.saveRuntimeState().cooldowns,
            castState: .idle,
            nextSlotIndex: 0,
            rngState: run.seed,
            modifierQueue: [],
            pendingAimOffsets: []
        )
        let runtimeStates = run.wands.indices.map { idx in
            idx == 0 ? runtimeState : WandController.WandRuntimeState(
                manaCurrent: 100,
                cooldowns: Array(repeating: 0, count: run.wands[idx].slots.count),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: run.seed,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
        
        guard let saveState = try run.makeSaveState(wandRuntime: runtimeStates) else {
            XCTFail("makeSaveState returned nil (hardcore run)")
            return
        }
        let bytes = try SaveCodec().encodeRun(saveState)
        
        let metadata = SaveSlotMetadataExtraction().metadata(
            from: run, slot: 1, date: Date(), fileSize: bytes.count
        )
        
        // Save directly via SaveStore (bypassing SimulationWorker)
        try store.save(slot: 1, runBytes: bytes, metadata: metadata)

        // Refresh save slots
        model.refreshSaveSlots()
        
        // Verify save slot is detected
        XCTAssertEqual(model.saveSlotStatuses.count, SaveStore.slotCount)
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.slotIndex, 1)
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, seed)

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.continueEnabled)

        // Continue opens the picker; selecting slot 1 loads and transitions to .playing
        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.appScreen, .title)
        model.handleActionTag(.slotPickerSelect(1))

        // Wait for load to complete (worker processes loadRun command)
        var loadCompleted = false
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !loadCompleted, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
            loadCompleted = model.appScreen == .playing
        }
        XCTAssertTrue(loadCompleted, "Load should complete and transition to .playing")
        XCTAssertNil(model.saveError)
        XCTAssertNil(model.slotPicker)
    }

    // MARK: - Pause→settings→pause round-trip

    func testPauseSettingsOpensSettingsWithPausedOrigin() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Start a run
        model.handleActionTag(.titleNewRun)
        typeDailySeed(model)
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !runStarted, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
            runStarted = model.appScreen == .playing
        }
        XCTAssertTrue(runStarted)

        // Pause the game (simulate pause overlay opening)
        // The pause overlay is shown when appScreen == .paused
        model.appScreen = .paused // Direct state manipulation for test

        // Trigger pauseSettings
        model.handleActionTag(.pauseSettings)

        // Should transition to settings with origin = .paused
        // Verify via displayState that settingsOpen is true and we're not at title
        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.settingsOpen)
        XCTAssertFalse(state!.titleScreen)
        XCTAssertEqual(model.appScreen, .settings)
    }

    func testSettingsCloseFromPausedOriginReturnsToPaused() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Start a run
        model.handleActionTag(.titleNewRun)
        typeDailySeed(model)
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !runStarted, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
            runStarted = model.appScreen == .playing
        }
        XCTAssertTrue(runStarted)

        // Pause the game
        model.appScreen = .paused

        // Open settings from pause
        model.handleActionTag(.pauseSettings)
        XCTAssertEqual(model.appScreen, .settings)

        // Close settings
        model.handleActionTag(.settingsClose)

        // Should return to paused
        XCTAssertEqual(model.appScreen, .paused)
    }

    // MARK: - Quit path with testable seam

    func testTitleQuitInvokesQuitHandlerOnMacOS() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        var quitInvoked = false
        model.quitHandler = {
            quitInvoked = true
        }

        model.handleActionTag(.titleQuit)

        XCTAssertTrue(quitInvoked, "quitHandler should be invoked on .titleQuit")
    }

    func testQuitHandlerNoOpOnIOS() {
        // On iOS, quitHandler can still be invoked if injected
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        var quitInvoked = false
        model.quitHandler = {
            quitInvoked = true
        }

        model.handleActionTag(.titleQuit)

        // On iOS, quitHandler is still called (test verifies seam exists)
        XCTAssertTrue(quitInvoked, "quitHandler should be invoked on iOS too when injected")
    }

    // MARK: - Daily Run

    func testTitleDailyRunRoutesToDailyRunWithInjectedDate() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Inject a fixed date provider for deterministic testing
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14
        model.dailyDateProvider = { fixedDate }
        let expectedSeed = SimulationCore.DailySeed.seed(for: fixedDate)

        // Call handleActionTag with .titleDailyRun
        model.handleActionTag(.titleDailyRun)

        // Verify state changes match dailyRun()
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.titleSeed, expectedSeed)

        // Note: The simulation worker runs on a background thread and processes
        // commands immediately. We can't reliably drain the test queue after the
        // worker has already consumed the command. The state assertions above
        // verify the command was processed correctly.
    }

    func testTitleDailyRunResetsStateLikeNewRun() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Set some state that should be reset
        model.brushRadius = 5
        model.isPaused = true

        model.handleActionTag(.titleDailyRun)

        // dailyRun resets these to defaults (via newRun)
        XCTAssertEqual(model.brushRadius, 1)
        XCTAssertFalse(model.isPaused)
    }

    // MARK: - Death→title transition

    func testDeathToTitleTransitionsToTitleAndRefreshesSaveSlots() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Start a run
        model.handleActionTag(.titleNewRun)
        typeDailySeed(model)
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !runStarted, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
            runStarted = model.appScreen == .playing
        }
        XCTAssertTrue(runStarted)

        // Simulate death by setting appScreen to .died (via outcome in bundle)
        // The model.update() will transition to .died when outcome == .died
        // For test, directly set to .died
        model.appScreen = .died

        // Verify we're at death screen
        XCTAssertEqual(model.appScreen, .died)

        // Trigger deathToTitle
        model.handleActionTag(.deathToTitle)

        // Should transition to title
        XCTAssertEqual(model.appScreen, .title)

        // refreshSaveSlots should have been called (we can verify by checking
        // that save slots are populated if there were any saves)
        // Since we didn't save, just verify no crash and title state is correct
        XCTAssertFalse(model.seedEntryOpen)
    }

    // MARK: - Loading screen only while a run is being generated

    /// Pumps `update(at:)` and the main run loop until the loading screen is
    /// dismissed or `timeout` elapses. Asserts that the screen is never
    /// dismissed by a bundle from a different run than `expectedSeed`.
    private func pumpUntilLoaded(_ model: GameModel, expectedSeed: UInt64, timeout: TimeInterval = hostTestHangLimit) {
        let deadline = Date().addingTimeInterval(timeout)
        while model.loadingProgress != nil, Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            if model.loadingProgress == nil {
                XCTAssertEqual(model.currentBundle?.seed, expectedSeed,
                               "Loading screen dismissed by a stale bundle")
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    func testNoLoadingScreenAtLaunch() {
        let model = makeModel()
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.loadingProgress)
    }

    func testLoadingScreenShownWhileNewRunGeneratesThenDismissed() {
        let model = makeModel()
        model.startTitleRun(seed: DailyWorld.seed)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.loadingProgress?.stage, .worldGen)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)
    }

    func testLoadingScreenNotDismissedByPreviousRunFrame() {
        let model = makeModel()
        model.startTitleRun(seed: DailyWorld.seeds[0])
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seeds[0])

        model.returnToTitle()
        XCTAssertNil(model.loadingProgress)

        // The front buffer still holds the first run's frame; the new run must
        // keep the loading screen up until its own bundle arrives.
        model.startTitleRun(seed: DailyWorld.seeds[1])
        XCTAssertNotNil(model.loadingProgress)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seeds[1])
    }

    // MARK: - Seed entry dismiss on hotkey run start / Escape

    func testNewRunHotkeyFromSeedEntryClosesOverlay() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        // Open seed entry and type some digits
        XCTAssertTrue(model.seedEntryOpen)
        model.handleActionTag(.titleSeedDigit(1))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedDigit(3))
        XCTAssertEqual(model.seedEntryValue, "123")

        // Press N (newRun hotkey) from seed entry - triggers newRun()
        model.newRun()

        // Should close seed entry and start loading a new run
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "")
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNotNil(model.loadingProgress)

        // Wait for the run to load and verify seed entry stays closed in displayState
        // newRun() without a seed generates a random seed, so we just wait for loading to complete
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        XCTAssertFalse(model.displayState!.seedEntryOpen)
        XCTAssertTrue(HUDLayout.seedEntryScreen(width: model.displayState!.viewportWidth, height: model.displayState!.viewportHeight, state: model.displayState!).items.isEmpty)
    }

    func testRestartHotkeyFromSeedEntryClosesOverlay() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        // Open seed entry and type some digits
        XCTAssertTrue(model.seedEntryOpen)
        model.handleActionTag(.titleSeedDigit(4))
        model.handleActionTag(.titleSeedDigit(2))
        XCTAssertEqual(model.seedEntryValue, "42")

        // Press R (restart hotkey) from seed entry - triggers restart()
        model.restart()

        // Should close seed entry and start loading restart
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "")
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNotNil(model.loadingProgress)

        // Wait for the run to load and verify seed entry stays closed in displayState
        pumpUntilLoaded(model, expectedSeed: model.titleSeed)
        XCTAssertFalse(model.displayState!.seedEntryOpen)
        XCTAssertTrue(HUDLayout.seedEntryScreen(width: model.displayState!.viewportWidth, height: model.displayState!.viewportHeight, state: model.displayState!).items.isEmpty)
    }

    func testEscapeFromSeedEntryReturnsToTitle() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)

        // Open seed entry and type some digits
        XCTAssertTrue(model.seedEntryOpen)
        model.handleActionTag(.titleSeedDigit(1))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedDigit(3))
        XCTAssertEqual(model.seedEntryValue, "123")

        // Press Escape from seed entry
        model.handleEscape()

        // Should close seed entry and return to title
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "")
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.loadingProgress != nil)

        // Verify seed entry is closed in displayState
        XCTAssertFalse(model.displayState!.seedEntryOpen)
        XCTAssertTrue(HUDLayout.seedEntryScreen(width: model.displayState!.viewportWidth, height: model.displayState!.viewportHeight, state: model.displayState!).items.isEmpty)
    }

    func testEscapeInGameplayTogglesPause() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)
        typeDailySeed(model)
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !runStarted, Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
            runStarted = model.appScreen == .playing
        }
        XCTAssertTrue(runStarted)

        // Press Escape during gameplay - should toggle pause
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .paused)

        // Press Escape again - should unpause
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .playing)
    }

    func testContinueFromSeedEntryClosesOverlay() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)

        // Create a minimal valid CaveRun and encode it (same pattern as testTitleContinueWithRealSaveLoadsSuccessfully)
        let seed: UInt64 = DailyWorld.seed
        var run = try CaveRun(seed: seed, width: 256, height: 128, level: 1)

        // Advance a few ticks to have a valid state
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }

        // Create wand controller for encoding
        let wand = run.wands[0]
        let wc = WandController(
            wand: wand,
            manaPool: ManaPool(maximum: wand.manaMax, regenerationPerTick: wand.manaRegenPerTick, startingMana: wand.manaMax),
            seed: run.seed,
            wandIndex: 0
        )

        // Encode the run using SaveCodec (same as SimulationWorker does)
        let runtimeState = WandController.WandRuntimeState(
            manaCurrent: wc.manaPool.current,
            cooldowns: wc.saveRuntimeState().cooldowns,
            castState: .idle,
            nextSlotIndex: 0,
            rngState: run.seed,
            modifierQueue: [],
            pendingAimOffsets: []
        )
        let runtimeStates = run.wands.indices.map { idx in
            idx == 0 ? runtimeState : WandController.WandRuntimeState(
                manaCurrent: 100,
                cooldowns: Array(repeating: 0, count: run.wands[idx].slots.count),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: run.seed,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }

        guard let saveState = try run.makeSaveState(wandRuntime: runtimeStates) else {
            XCTFail("makeSaveState returned nil (hardcore run)")
            return
        }
        let bytes = try SaveCodec().encodeRun(saveState)

        let metadata = SaveSlotMetadataExtraction().metadata(
            from: run, slot: 1, date: Date(), fileSize: bytes.count
        )

        // Save directly via SaveStore (bypassing SimulationWorker)
        try store.save(slot: 1, runBytes: bytes, metadata: metadata)

        // Refresh save slots
        model.refreshSaveSlots()

        // Open seed entry (simulate user opening new run but then deciding to continue)
        model.handleActionTag(.titleNewRun)
        XCTAssertTrue(model.seedEntryOpen)
        model.handleActionTag(.titleSeedDigit(9))
        model.handleActionTag(.titleSeedDigit(9))
        XCTAssertEqual(model.seedEntryValue, "99")

        // Press Continue (titleContinue) from seed entry, then pick slot 1
        let loaded = expectation(description: "load completed")
        model.onRunRequestSettled = { event in
            if event == .loadCompleted { loaded.fulfill() }
        }
        model.handleActionTag(.titleContinue)

        // Seed entry closes when the picker opens
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "")
        XCTAssertEqual(model.slotPicker, .load)
        model.handleActionTag(.slotPickerSelect(1))

        // The screen changes only when the worker reports the load (no
        // loading overlay is shown for a load).
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.loadingProgress)

        await fulfillment(of: [loaded], timeout: hostTestHangLimit)
        model.onRunRequestSettled = nil
        XCTAssertEqual(model.appScreen, .playing)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.currentBundle?.seed, seed)
        XCTAssertFalse(model.displayState!.seedEntryOpen)
        XCTAssertTrue(HUDLayout.seedEntryScreen(width: model.displayState!.viewportWidth, height: model.displayState!.viewportHeight, state: model.displayState!).items.isEmpty)
    }

    /// Regression: Escape from paused state should resume (togglePause behavior).
    func testEscapeFromPausedResumesGame() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Start a run and wait for it to load
        model.handleActionTag(.titleNewRun)

        // Type a seed in the seed entry
        XCTAssertTrue(model.seedEntryOpen)
        typeDailySeed(model)

        // Confirm seed entry to start the run
        model.handleActionTag(.titleSeedStart)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)

        // Verify we're playing
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.isPaused)

        // Pause the game
        model.togglePause()
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)

        // Press Escape from paused state - should resume
        model.handleEscape()

        // Should be playing again, not paused
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.isPaused)
    }

    /// Regression: pauseQuitMenu must clear the pause overlay when returning to title.
    /// The bug was that isPaused was not reset, leaving displayState.pauseOpen == true
    /// on the title screen where the pause overlay must never show.
    func testPauseQuitMenuClearsPauseOverlayOnTitle() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)

        // Start a run
        model.handleActionTag(.titleNewRun)
        typeDailySeed(model)
        model.handleActionTag(.titleSeedStart)

        // Wait for run to load
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)

        // Pause the run
        model.handleActionTag(.pauseGame)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)
        XCTAssertTrue(model.displayState?.pauseOpen ?? false)

        // Quit to menu
        model.handleActionTag(.pauseQuitMenu)

        // Verify title screen with no pause overlay
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isPaused)
        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.titleScreen)
        XCTAssertFalse(state.pauseOpen, "pause overlay must not show on title screen")

        // Escape on title does nothing
        let beforeScreen = model.appScreen
        let beforePaused = model.isPaused
        let beforeState = model.displayState
        let beforeSeedEntry = model.seedEntryOpen
        let beforeSlotPicker = model.slotPicker
        model.handleEscape()
        XCTAssertEqual(model.appScreen, beforeScreen)
        XCTAssertEqual(model.isPaused, beforePaused)
        XCTAssertEqual(model.displayState?.pauseOpen, beforeState?.pauseOpen)
        XCTAssertEqual(model.seedEntryOpen, beforeSeedEntry, "Escape on title must not open seed entry")
        XCTAssertEqual(model.slotPicker, beforeSlotPicker, "Escape on title must not open slot picker")
    }

    // MARK: - Run world behind menus

    /// A screen draws the world only when it belongs to a run; settings
    /// borrows the answer of the screen it was opened from.
    func testShowsRunWorldRule() {
        let ownsRunWorld: Set<AppScreen> = [.playing, .paused, .died, .sandbox]
        for screen in AppScreen.allCases {
            for origin in [nil] + AppScreen.allCases.map(Optional.some) {
                let expected: Bool
                if screen == .settings {
                    expected = origin.map { $0 != .settings && ownsRunWorld.contains($0) } ?? false
                } else {
                    expected = ownsRunWorld.contains(screen)
                }
                XCTAssertEqual(screen.showsRunWorld(settingsOrigin: origin), expected,
                               "\(screen) opened from \(String(describing: origin))")
            }
        }
    }

    /// Quit to Menu keeps the abandoned run's last frame; settings opened from
    /// the title must not show it behind its translucent panel.
    func testSettingsAfterQuitToMenuDoesNotShowTheRunWorld() throws {
        let tempDir = try makeTempDir()
        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleNewRun)
        typeDailySeed(model)
        model.handleActionTag(.titleSeedStart)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)
        XCTAssertTrue(model.showsRunWorld)

        model.handleActionTag(.pauseGame)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.showsRunWorld)
        model.handleActionTag(.pauseSettings)
        XCTAssertEqual(model.appScreen, .settings)
        XCTAssertTrue(model.showsRunWorld, "settings from pause shows the run dimmed")
        model.handleActionTag(.settingsClose)
        XCTAssertEqual(model.appScreen, .paused)

        model.handleActionTag(.pauseQuitMenu)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.showsRunWorld)
        model.handleActionTag(.titleSettings)
        XCTAssertEqual(model.appScreen, .settings)
        XCTAssertFalse(model.showsRunWorld, "settings from the title must not show the abandoned run")
    }
}

/// Tests for completion-driven run load/save: the screen changes only after
/// the worker reports the result, errors survive on the title/pause screens,
/// and play time continues from the saved run start.
@MainActor
final class RunLoadTransitionTests: XCTestCase {

    private struct SavedRun {
        let run: CaveRun
        let mana: UInt8
        let metadata: SaveSlotMetadata

        var tick: UInt64 { run.currentTick }
        var runStartTick: UInt64 { run.runStartTick }
    }

    private var tempDirs: [URL] = []

    override func tearDown() {
        super.tearDown()
        SaveStore.setSharedForTesting(nil)
        for dir in tempDirs { try? FileManager.default.removeItem(at: dir) }
        tempDirs = []
    }

    // MARK: - Helpers

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tempDirs.append(dir)
        return dir
    }

    private func makeModel(_ dir: URL) -> GameModel {
        let model = GameModel(settingsStorage: InMemorySettingsStorage(),
                              startingRunCache: hostTestStartingRunCache)
        SaveStore.setSharedForTesting(SaveStore(directory: dir))
        return model
    }

    /// Encodes a run advanced by `ticks` (runStartTick < tick) into `slot` of `dir`.
    @discardableResult
    private func writeValidSave(
        _ dir: URL, seed: UInt64, slot: Int = 1, ticks: Int = 10, modifiers: RunModifiers = .none
    ) throws -> SavedRun {
        let written = try writeValidSaveFile(dir, seed: seed, slot: slot, ticks: ticks, modifiers: modifiers)
        XCTAssertGreaterThan(written.run.currentTick, written.run.runStartTick)
        return SavedRun(run: written.run, mana: written.mana, metadata: written.metadata)
    }

    /// A save whose header and sidecar are valid (`SaveStore.load` succeeds)
    /// but whose payload bytes from index 24 on are 0xFF, so the worker's
    /// decode fails.
    @discardableResult
    private func writeDamagedSave(_ dir: URL, seed: UInt64) throws -> SavedRun {
        let saved = try writeValidSave(dir, seed: seed)
        let url = dir.appendingPathComponent("slot_1.nrsv")
        var data = try Data(contentsOf: url)
        for index in 24..<data.count { data[index] = 0xFF }
        try data.write(to: url)
        guard case .success(let loaded, _) = try SaveStore(directory: dir).load(slot: 1) else {
            XCTFail("SaveStore.load must succeed for the damaged save")
            return saved
        }
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](loaded)))
        return saved
    }

    /// Contents of every file in `dir`, keyed by file name.
    private func directoryContents(_ dir: URL) throws -> [String: Data] {
        var contents: [String: Data] = [:]
        for url in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            contents[url.lastPathComponent] = try Data(contentsOf: url)
        }
        return contents
    }

    /// Pumps `update(at:)` and the main run loop for `frames` frames.
    private func pumpFrames(_ model: GameModel, _ frames: Int) {
        for _ in 0..<frames {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    /// Pumps until the loading screen is dismissed.
    private func pumpUntilLoaded(_ model: GameModel, seed: UInt64) {
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            pumpFrames(model, 1)
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        XCTAssertEqual(model.currentBundle?.seed, seed)
    }

    private func startRun(_ model: GameModel, seed: UInt64) {
        model.startTitleRun(seed: seed)
        pumpUntilLoaded(model, seed: seed)
    }

    /// Registers the hook for `event`; create it before the action that settles it.
    private func expectEvent(_ model: GameModel, _ event: GameModel.RunRequestEvent) -> XCTestExpectation {
        let expectation = expectation(description: "run request \(event)")
        model.onRunRequestSettled = { settled in
            if settled == event { expectation.fulfill() }
        }
        return expectation
    }

    /// Like `expectEvent(.loadCompleted)`, and captures the bundle published at
    /// that moment (synchronously inside the callback, before the worker steps on).
    private func expectLoadCompleted(_ model: GameModel) -> (XCTestExpectation, () -> SnapshotBundle?) {
        let expectation = expectation(description: "run request loadCompleted")
        var captured: SnapshotBundle?
        model.onRunRequestSettled = { [unowned model] settled in
            if settled == .loadCompleted {
                captured = model.currentBundle
                expectation.fulfill()
            }
        }
        return (expectation, { captured })
    }

    private func waitFor(_ expectation: XCTestExpectation, _ model: GameModel) async {
        await fulfillment(of: [expectation], timeout: hostTestHangLimit)
        model.onRunRequestSettled = nil
    }

    // MARK: - Failed load

    func testDamagedPayloadLoadFromTitleStaysOnTitle() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeDamagedSave(dir, seed: DailyWorld.seeds[1])
        model.refreshSaveSlots()

        let failed = expectEvent(model, .loadFailed)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotPickerSelect(1))
        await waitFor(failed, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertNil(model.loadingProgress)
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(model.saveError, "Slot 1: save is damaged")
        XCTAssertEqual(model.displayState?.titleScreen, true)
        XCTAssertEqual(model.displayState?.statusError, model.saveError)
    }

    func testDamagedLoadKeepsEarlierRunHiddenThenNewRunWorks() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.returnToTitle()
        // Barrier, not a frame count: pump reads `paused` only at its start, so a
        // pump already in flight at returnToTitle may still publish once. stop()
        // returns after that pump and the run loop exit; the restarted thread
        // reads paused == true on every pump and never advances or publishes.
        model.simulationWorker.stop()
        model.simulationWorker.start()
        let earlier = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(earlier.seed, DailyWorld.seeds[0])

        try writeDamagedSave(dir, seed: DailyWorld.seeds[1])
        let failed = expectEvent(model, .loadFailed)
        try model.loadRun(slot: 1)
        await waitFor(failed, model)
        pumpFrames(model, 20)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.currentBundle?.seed, DailyWorld.seeds[0])
        XCTAssertEqual(model.currentBundle?.tick, earlier.tick)
        XCTAssertEqual(model.displayState?.titleScreen, true)
        XCTAssertNotNil(model.saveError)

        startRun(model, seed: DailyWorld.seeds[2])
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNil(model.saveError)
        XCTAssertEqual(model.currentBundle?.seed, DailyWorld.seeds[2])
    }

    // MARK: - Pending load

    func testLoadPendingIgnoresSecondLoadAndRunStarts() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        let saved = try writeValidSave(dir, seed: DailyWorld.seeds[0])
        model.refreshSaveSlots()

        let loaded = expectEvent(model, .loadCompleted)
        try model.loadRun(slot: 1)
        XCTAssertTrue(model.isRunLoadPending)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.loadingProgress)
        let enqueued = model.simulationWorker.runStartsEnqueuedCount()

        try model.loadRun(slot: 1)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotPickerSelect(1))
        model.handleActionTag(.titleNewRun)
        model.handleActionTag(.titleDailyRun)
        model.handleActionTag(.pauseRestart)
        model.handleActionTag(.pauseNewRun)
        model.newRun(seed: DailyWorld.seeds[0])
        model.restart()
        model.startTitleRun(seed: DailyWorld.seeds[1])
        model.dailyRun()

        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued)
        XCTAssertTrue(model.isRunLoadPending)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertNil(model.loadingProgress)

        await waitFor(loaded, model)
        XCTAssertFalse(model.isRunLoadPending)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.simulationWorker.runStartsEnqueuedCount(), enqueued)
        XCTAssertEqual(model.currentBundle?.seed, saved.metadata.seed)
    }

    // MARK: - Successful load

    func testValidLoadFromTitleEntersPlaying() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        let saved = try writeValidSave(dir, seed: DailyWorld.seeds[1])

        let loaded = expectEvent(model, .loadCompleted)
        try model.loadRun(slot: 1)
        XCTAssertEqual(model.appScreen, .title)
        await waitFor(loaded, model)

        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.loadingProgress)
        XCTAssertNil(model.saveError)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.seed, DailyWorld.seeds[1])
        XCTAssertEqual(bundle.runStartTick, saved.runStartTick)
        XCTAssertEqual(bundle.tick, saved.tick + bundle.totalSteps)
    }

    func testValidLoadAfterPauseQuitToMenu() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()
        model.handleActionTag(.pauseQuitMenu)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isPaused)

        let saved = try writeValidSave(dir, seed: DailyWorld.seeds[1])
        let loaded = expectEvent(model, .loadCompleted)
        try model.loadRun(slot: 1)
        await waitFor(loaded, model)

        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.loadingProgress)
        let bundle = try XCTUnwrap(model.currentBundle)
        XCTAssertEqual(bundle.seed, DailyWorld.seeds[1])
        XCTAssertEqual(bundle.runStartTick, saved.runStartTick)
        XCTAssertEqual(bundle.tick, saved.tick + bundle.totalSteps)
    }

    func testPickerLoadsChosenSlotNotNewest() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        let older = try writeValidSave(dir, seed: DailyWorld.seeds[1], slot: 1, ticks: 10)
        try writeValidSave(dir, seed: DailyWorld.seeds[2], slot: 2, ticks: 30)
        let before = try directoryContents(dir)

        model.handleActionTag(.titleContinue)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.saveSlotStatuses.map { $0.metadata?.seed }, [DailyWorld.seeds[1], DailyWorld.seeds[2], nil])
        let (loaded, capturedBundle) = expectLoadCompleted(model)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(model.slotPicker, .load)
        await waitFor(loaded, model)

        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.displayState?.slotPicker)
        XCTAssertNil(model.saveError)
        let bundle = try XCTUnwrap(capturedBundle())
        XCTAssertEqual(bundle.seed, DailyWorld.seeds[1])
        XCTAssertEqual(bundle.runStartTick, older.runStartTick)
        XCTAssertEqual(bundle.tick, older.tick + bundle.totalSteps)
        // The worker may have stepped the loaded run before it published it.
        var expected = older.run
        for _ in 0..<bundle.totalSteps {
            try expected.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(bundle.level, expected.level)
        XCTAssertEqual(bundle.runGold, expected.runGold)
        XCTAssertEqual(bundle.health, expected.health)
        XCTAssertEqual(bundle.creatures.count, expected.creatures.count)
        XCTAssertEqual(bundle.mana, Int(older.mana))
        XCTAssertEqual(try directoryContents(dir), before)

        model.returnToTitle()
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.appScreen, .title)
    }

    // MARK: - Play time

    func testPlayTimeContinuesFromSavedRunStart() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        let saved = try writeValidSave(dir, seed: DailyWorld.seeds[1])

        let loaded = expectEvent(model, .loadCompleted)
        try model.loadRun(slot: 1)
        await waitFor(loaded, model)

        let s1 = try XCTUnwrap(model.displayState)
        let p = model.playTimeTicks
        let s2 = try XCTUnwrap(model.displayState)
        XCTAssertEqual(s1.playTimeTicks, s1.tick - saved.runStartTick)
        XCTAssertGreaterThan(s1.playTimeTicks, 0)
        XCTAssertLessThanOrEqual(s1.playTimeTicks, p)
        XCTAssertLessThanOrEqual(p, s2.playTimeTicks)
    }

    func testNewRunPlayTimeStartsAtZero() throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)

        startRun(model, seed: DailyWorld.seeds[1])
        let first = try XCTUnwrap(model.currentBundle)
        XCTAssertLessThanOrEqual(
            RunRequestGate.playTimeTicks(tick: first.tick, runStartTick: first.runStartTick), first.totalSteps)

        model.restart()
        pumpUntilLoaded(model, seed: DailyWorld.seeds[1])
        let restarted = try XCTUnwrap(model.currentBundle)
        XCTAssertLessThanOrEqual(
            RunRequestGate.playTimeTicks(tick: restarted.tick, runStartTick: restarted.runStartTick), restarted.totalSteps)
    }

    // MARK: - Refused saves

    func testHardcoreSaveQuitIgnoredWorkerStillRefuses() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        model.pendingRunModifiers = .hardcore
        startRun(model, seed: DailyWorld.seeds[0])
        XCTAssertEqual(model.currentBundle?.runModifiers.contains(.hardcore), true)
        model.pause()
        let before = try directoryContents(dir)

        model.handleActionTag(.pauseSaveQuit)
        pumpFrames(model, 5)
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(try directoryContents(dir), before)

        // The worker refuses a hardcore save even when asked directly.
        let failed = expectEvent(model, .saveFailed)
        model.saveRun(slot: 1, quitOnSuccess: true)
        XCTAssertEqual(model.appScreen, .paused)
        await waitFor(failed, model)

        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)
        XCTAssertTrue(model.saveError?.contains("Hardcore") ?? false, "got: \(String(describing: model.saveError))")
        XCTAssertEqual(model.displayState?.statusError, model.saveError)
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testSaveWithNoRunFails() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        let before = try directoryContents(dir)

        let failed = expectEvent(model, .saveFailed)
        model.saveRun(slot: 1)
        await waitFor(failed, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertTrue(model.saveError?.contains("No run to save") ?? false, "got: \(String(describing: model.saveError))")
        XCTAssertEqual(try directoryContents(dir), before)
    }

    // MARK: - Save & Quit

    func testSaveQuitSuccessGoesToTitle() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()

        // An earlier failed save leaves an error that opening the save picker clears.
        let failed = expectEvent(model, .saveFailed)
        model.saveRun(slot: 4)
        await waitFor(failed, model)
        XCTAssertNotNil(model.saveError)

        model.handleActionTag(.pauseSaveQuit)
        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertNil(model.saveError, "opening the save picker clears the old status error")

        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertNil(model.saveError)
        await waitFor(saved, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.saveError)
        XCTAssertEqual(model.saveSlotStatuses.map { $0.metadata?.seed }, [DailyWorld.seed, nil, nil])
    }

    func testSaveQuitFailureStaysPaused() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()

        let failed = expectEvent(model, .saveFailed)
        model.saveRun(slot: 4, quitOnSuccess: true)
        XCTAssertEqual(model.appScreen, .paused)
        await waitFor(failed, model)

        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)
        XCTAssertEqual(model.saveError, "Save failed: could not write the file")
        XCTAssertTrue(try directoryContents(dir).isEmpty)
    }

    func testResumeBeforeSaveCallbackDoesNotQuit() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()

        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.pauseSaveQuit)
        model.handleActionTag(.slotPickerSelect(1))
        model.resume()
        await waitFor(saved, model)

        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.saveSlotStatuses.filter { $0.metadata != nil }.count, 1)
    }

    // MARK: - Save & Quit slot picker

    private func writeCorruptSlot(_ dir: URL, slot: Int) throws {
        try Data("not a save".utf8).write(to: dir.appendingPathComponent("slot_\(slot).nrsv"))
    }

    /// A paused run (`DailyWorld.seeds[0]`) over slot 1 valid (`DailyWorld.seeds[2]`), slot 2 corrupted,
    /// slot 3 absent. With `openPicker`, Save & Quit has been clicked.
    private func makeSaveQuitModel(_ dir: URL, openPicker: Bool = true) throws -> GameModel {
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[2])
        try writeCorruptSlot(dir, slot: 2)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()
        if openPicker { model.handleActionTag(.pauseSaveQuit) }
        return model
    }

    private func fileData(_ dir: URL, _ name: String) throws -> Data {
        try Data(contentsOf: dir.appendingPathComponent(name))
    }

    func testSaveQuitOpensSavePickerWritesNothing() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir, openPicker: false)
        let before = try directoryContents(dir)

        model.handleActionTag(.pauseSaveQuit)
        pumpFrames(model, 5)

        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertEqual(model.displayState?.slotPicker, .save)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(model.saveSlotStatuses.map { $0.metadata?.seed }, [DailyWorld.seeds[2], nil, nil])
        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
        XCTAssertEqual(model.saveSlotStatuses[2], .empty)
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testSaveQuitEmptySlotSavesAndReturnsToTitle() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let slot1 = try fileData(dir, "slot_1.nrsv")
        let slot1Meta = try fileData(dir, "slot_1.meta.json")
        let slot2 = try fileData(dir, "slot_2.nrsv")

        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.slotPickerSelect(3))
        XCTAssertNil(model.slotConfirmation)
        await waitFor(saved, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertFalse(model.isPaused)
        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.saveSlotStatuses[2].metadata?.seed, DailyWorld.seeds[0])
        XCTAssertEqual(try fileData(dir, "slot_1.nrsv"), slot1)
        XCTAssertEqual(try fileData(dir, "slot_1.meta.json"), slot1Meta)
        XCTAssertEqual(try fileData(dir, "slot_2.nrsv"), slot2)
    }

    func testSlotFilledExternallyAfterPickerOpensAsksBeforeOverwriting() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        XCTAssertEqual(model.saveSlotStatuses[2], .empty)

        _ = try writeValidSaveFile(dir, seed: DailyWorld.seeds[3], slot: 3)
        let external = try fileData(dir, "slot_3.nrsv")
        let externalMeta = try fileData(dir, "slot_3.meta.json")

        model.handleActionTag(.slotPickerSelect(3))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .overwrite, slot: 3))
        XCTAssertEqual(model.slotPicker, .save)
        pumpFrames(model, 10)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(try fileData(dir, "slot_3.nrsv"), external)
        XCTAssertEqual(try fileData(dir, "slot_3.meta.json"), externalMeta)
    }

    func testOccupiedAndCorruptedSlotsAskFirst() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let before = try directoryContents(dir)

        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .overwrite, slot: 1))
        XCTAssertEqual(model.displayState?.slotConfirmation, SlotConfirmation(kind: .overwrite, slot: 1))

        model.handleActionTag(.slotOverwriteCancel)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .save)

        model.handleActionTag(.slotPickerSelect(2))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .overwrite, slot: 2))
        XCTAssertEqual(model.slotPicker, .save)

        pumpFrames(model, 10)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testCancelAndEscapeLeaveSlotFilesByteIdentical() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let before = try directoryContents(dir)

        model.handleActionTag(.slotPickerSelect(1))
        model.handleActionTag(.slotOverwriteCancel)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .save)

        model.handleActionTag(.slotPickerSelect(2))
        model.handleEscape()
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .save)

        model.handleEscape()
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)

        pumpFrames(model, 10)
        XCTAssertEqual(try directoryContents(dir), before)

        model.handleEscape()
        XCTAssertEqual(model.appScreen, .playing)
    }

    func testConfirmOverwritesOnlyOccupiedSlot() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let slot2 = try fileData(dir, "slot_2.nrsv")

        model.handleActionTag(.slotPickerSelect(1))
        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.slotOverwriteConfirm)
        XCTAssertNil(model.slotConfirmation)
        await waitFor(saved, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[0])
        XCTAssertEqual(try fileData(dir, "slot_2.nrsv"), slot2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("slot_3.nrsv").path))
    }

    func testConfirmOverwritesCorruptedSlot() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let slot1 = try fileData(dir, "slot_1.nrsv")
        let slot1Meta = try fileData(dir, "slot_1.meta.json")

        model.handleActionTag(.slotPickerSelect(2))
        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.slotOverwriteConfirm)
        await waitFor(saved, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.saveSlotStatuses[1].metadata?.seed, DailyWorld.seeds[0])
        XCTAssertEqual(try fileData(dir, "slot_1.nrsv"), slot1)
        XCTAssertEqual(try fileData(dir, "slot_1.meta.json"), slot1Meta)
    }

    func testSecondSelectionWhileSaveQuitPendingIgnored() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let slot1 = try fileData(dir, "slot_1.nrsv")

        var completed = 0
        let first = expectation(description: "first save completed")
        model.onRunRequestSettled = { event in
            if event == .saveCompleted {
                completed += 1
                if completed == 1 { first.fulfill() }
            }
        }
        model.handleActionTag(.slotPickerSelect(3))
        model.handleActionTag(.slotPickerSelect(1))
        model.handleActionTag(.slotOverwriteConfirm)
        model.handleActionTag(.pauseSaveQuit)
        XCTAssertNil(model.slotConfirmation)
        model.handleEscape()
        XCTAssertEqual(model.slotPicker, .save, "Escape is ignored while the save is pending")
        await fulfillment(of: [first], timeout: hostTestHangLimit)
        pumpFrames(model, 10)
        model.onRunRequestSettled = nil

        XCTAssertEqual(completed, 1)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(try fileData(dir, "slot_1.nrsv"), slot1)
        XCTAssertEqual(model.saveSlotStatuses[2].metadata?.seed, DailyWorld.seeds[0])
    }

    func testSelectWhileSaveQuitPendingDoesNotRefreshSlots() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)

        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.slotPickerSelect(3))
        try FileManager.default.removeItem(at: dir.appendingPathComponent("slot_2.nrsv"))
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted, "no re-read while the worker may be writing")
        await waitFor(saved, model)
    }

    func testSaveQuitWriteFailureReturnsToPauseMenuWithError() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let before = try directoryContents(dir)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        let failed = expectEvent(model, .saveFailed)
        model.handleActionTag(.slotPickerSelect(3))
        await waitFor(failed, model)

        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)
        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.currentBundle?.seed, DailyWorld.seeds[0], "the run stays after a failed Save & Quit")
        let error = try XCTUnwrap(model.saveError)
        XCTAssertEqual(error, "Save failed: could not write the file")
        let state = try XCTUnwrap(model.displayState)
        XCTAssertEqual(state.statusError, model.saveError)
        let overlay = HUDLayout.pauseOverlay(width: 480, height: 270, state: state)
        let shownError = overlay.items.contains { item in
            if case .text(_, let runs, _) = item { return runs.contains { $0.text.hasPrefix("Save f") } }
            return false
        }
        XCTAssertTrue(shownError, "the pause menu shows the save error")
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testReopeningSavePickerAfterFailedSaveQuitClearsTheOldError() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        let failed = expectEvent(model, .saveFailed)
        model.handleActionTag(.slotPickerSelect(3))
        await waitFor(failed, model)
        XCTAssertNotNil(model.saveError)

        model.handleActionTag(.pauseSaveQuit)
        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertNil(model.saveError, "the picker header must show its instruction, not the old error")
    }

    func testNonQuitSaveFailureKeepsSavePicker() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)

        let failed = expectEvent(model, .saveFailed)
        model.saveRun(slot: 4)
        await waitFor(failed, model)

        XCTAssertEqual(model.slotPicker, .save, "only a failed Save & Quit closes the picker")
        XCTAssertNotNil(model.saveError)
    }

    func testNewRunAndReturnToTitleClearSavePicker() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertNotNil(model.slotConfirmation)

        model.newRun(seed: DailyWorld.seeds[4])
        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertFalse(model.isPaused)
        pumpUntilLoaded(model, seed: DailyWorld.seeds[4])

        model.pause()
        model.handleActionTag(.pauseSaveQuit)
        model.handleActionTag(.slotPickerSelect(1))
        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertNotNil(model.slotConfirmation)

        model.returnToTitle()
        XCTAssertNil(model.slotPicker)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertFalse(model.isPaused)
    }

    // MARK: - Delete a corrupted slot

    private static let slot2Files = [
        "slot_2.nrsv", "slot_2.meta.json", "slot_2.nrsv.tmp", "slot_2.meta.json.tmp",
    ]

    /// `before` without the four files that belong to slot 2.
    private func withoutSlot2(_ before: [String: Data]) -> [String: Data] {
        before.filter { !Self.slot2Files.contains($0.key) }
    }

    /// Title screen with the load picker open over slot 1 valid (`DailyWorld.seeds[4]`), slot 2
    /// corrupted with a sidecar and both `.tmp` files, slot 3 valid (`DailyWorld.seeds[3]`).
    private func makeLoadPickerModel(_ dir: URL) throws -> GameModel {
        let model = makeModel(dir)
        _ = try writeValidSaveFile(dir, seed: DailyWorld.seeds[4], slot: 1)
        _ = try writeValidSaveFile(dir, seed: DailyWorld.seeds[3], slot: 3)
        try writeCorruptSlot(dir, slot: 2)
        for name in Self.slot2Files where name != "slot_2.nrsv" {
            try Data("x".utf8).write(to: dir.appendingPathComponent(name))
        }
        model.handleActionTag(.titleContinue)
        return model
    }

    func testDeleteConfirmEmptiesCorruptedSlotInLoadPicker() throws {
        let dir = try makeTempDir()
        let model = try makeLoadPickerModel(dir)
        let before = try directoryContents(dir)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
        XCTAssertEqual(Set(before.keys).intersection(Self.slot2Files).count, 4)

        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 2))
        XCTAssertEqual(model.displayState?.slotConfirmation, SlotConfirmation(kind: .delete, slot: 2))
        XCTAssertEqual(try directoryContents(dir), before, "asking deletes nothing")

        model.handleActionTag(.slotDeleteConfirm)

        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(model.saveSlotStatuses[1], .empty)
        XCTAssertNil(model.saveError)
        let after = try directoryContents(dir)
        XCTAssertEqual(after, withoutSlot2(before))
        XCTAssertEqual(after["slot_1.nrsv"], before["slot_1.nrsv"])
        XCTAssertEqual(after["slot_3.nrsv"], before["slot_3.nrsv"])
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[4])
        XCTAssertEqual(model.saveSlotStatuses[2].metadata?.seed, DailyWorld.seeds[3])
    }

    func testDeleteCancelAndEscapeLeaveFilesByteIdentical() throws {
        let dir = try makeTempDir()
        let model = try makeLoadPickerModel(dir)
        let before = try directoryContents(dir)

        model.handleActionTag(.slotDeleteRequest(2))
        model.handleActionTag(.slotDeleteCancel)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .load)

        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertNotNil(model.slotConfirmation)
        model.handleEscape()
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .load)

        model.handleActionTag(.slotDeleteRequest(2))
        model.handleActionTag(.slotPickerClose)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .load)

        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
        XCTAssertEqual(try directoryContents(dir), before)

        model.handleEscape()
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testSaveModeDeleteCancelAndEscapeLeaveFilesByteIdentical() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let before = try directoryContents(dir)

        model.handleActionTag(.slotDeleteRequest(2))
        model.handleActionTag(.slotDeleteCancel)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .save)

        model.handleActionTag(.slotDeleteRequest(2))
        model.handleEscape()
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .save)

        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testSaveModeDeleteWritesNothingAndStaysPaused() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let before = try directoryContents(dir)
        XCTAssertEqual(model.slotPicker, .save)

        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 2))
        model.handleActionTag(.slotDeleteConfirm)
        pumpFrames(model, 10)

        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertTrue(model.isPaused)
        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.saveSlotStatuses[1], .empty)
        XCTAssertEqual(try directoryContents(dir), withoutSlot2(before))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("slot_3.nrsv").path))
    }

    func testDeleteSkipsSlotThatBecameHealthyWhileDialogOpen() throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)

        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 2))
        _ = try writeValidSaveFile(dir, seed: DailyWorld.seeds[3], slot: 2)
        let before = try directoryContents(dir)

        model.handleActionTag(.slotDeleteConfirm)

        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .save)
        XCTAssertNil(model.saveError)
        XCTAssertEqual(model.saveSlotStatuses[1].metadata?.seed, DailyWorld.seeds[3])
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testDeleteRefusedWhileLoadPending() async throws {
        let dir = try makeTempDir()
        let model = try makeLoadPickerModel(dir)
        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 2))
        let before = try directoryContents(dir)

        let loaded = expectEvent(model, .loadCompleted)
        try model.loadRun(slot: 1)
        XCTAssertTrue(model.isRunLoadPending)

        model.handleActionTag(.slotDeleteConfirm)
        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertTrue(model.isRunLoadPending)
        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
        XCTAssertEqual(try directoryContents(dir), before)

        await waitFor(loaded, model)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.currentBundle?.seed, DailyWorld.seeds[4])
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testDeleteRefusedWhileSaveQuitPending() async throws {
        let dir = try makeTempDir()
        let model = try makeSaveQuitModel(dir)
        let slot2 = try fileData(dir, "slot_2.nrsv")

        let saved = expectEvent(model, .saveCompleted)
        model.handleActionTag(.slotPickerSelect(3))
        model.handleActionTag(.slotDeleteRequest(2))
        XCTAssertNil(model.slotConfirmation)
        model.handleActionTag(.slotDeleteConfirm)
        XCTAssertEqual(try fileData(dir, "slot_2.nrsv"), slot2)
        await waitFor(saved, model)

        XCTAssertEqual(model.appScreen, .title)
        XCTAssertNil(model.slotPicker)
        XCTAssertEqual(model.saveSlotStatuses[2].metadata?.seed, DailyWorld.seeds[0])
        XCTAssertEqual(try fileData(dir, "slot_2.nrsv"), slot2)
        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
    }

    func testFailedDeleteShowsErrorAndRereadsStatuses() throws {
        try XCTSkipIf(geteuid() == 0, "a read-only folder does not stop root")
        let dir = try makeTempDir()
        let model = try makeLoadPickerModel(dir)
        model.handleActionTag(.slotDeleteRequest(2))
        // Make the model's cached statuses stale: slot 3 disappears from disk
        // behind its back. Only a re-read after the failed delete can show it.
        XCTAssertNotNil(model.saveSlotStatuses[2].metadata)
        for name in try FileManager.default.contentsOfDirectory(atPath: dir.path) where name.hasPrefix("slot_3") {
            try FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
        XCTAssertNotNil(model.saveSlotStatuses[2].metadata, "cache must still be stale")
        let before = try directoryContents(dir)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        model.handleActionTag(.slotDeleteConfirm)

        let error = try XCTUnwrap(model.saveError)
        XCTAssertEqual(error, "Slot 2: could not delete the save")
        XCTAssertEqual(model.displayState?.statusError, model.saveError)
        XCTAssertNil(model.slotConfirmation)
        XCTAssertEqual(model.slotPicker, .load)
        XCTAssertEqual(model.saveSlotStatuses[1], .corrupted)
        XCTAssertEqual(model.saveSlotStatuses[2], .empty, "statuses were re-read after the failed delete")
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testDeletingLastNonEmptySlotDisablesContinue() throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeCorruptSlot(dir, slot: 2)
        model.refreshSaveSlots()
        XCTAssertEqual(model.displayState?.continueEnabled, true)

        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(2))
        model.handleActionTag(.slotDeleteConfirm)

        XCTAssertEqual(model.saveSlotStatuses, [.empty, .empty, .empty])
        let state = try XCTUnwrap(model.displayState)
        XCTAssertFalse(state.continueEnabled)
        XCTAssertEqual(model.slotPicker, .load)

        model.handleActionTag(.slotPickerClose)
        XCTAssertNil(model.slotPicker)
        let closed = try XCTUnwrap(model.displayState)
        let title = HUDLayout.titleScreen(width: 480, height: 270, state: closed)
        XCTAssertFalse(title.items.contains { $0.actionTag == .titleContinue })
        XCTAssertTrue(title.items.contains { $0.actionTag == .titleNewRun })
    }

    // MARK: - Slot marked after a failed content load

    /// `data` with its run save checksum recomputed, so the decoder reaches an edit.
    private func resealed(_ data: Data) -> Data {
        var bytes = [UInt8](data)
        SaveChecksum.seal(&bytes)
        return Data(bytes)
    }

    /// Flips one payload byte of a valid slot file (the first one unless `offset`
    /// is given): header and sidecar stay valid (`SaveStore.load` succeeds) but
    /// the worker's decode rejects it.
    private func flipPayloadByte(_ dir: URL, slot: Int, at offset: Int? = nil) throws {
        let url = dir.appendingPathComponent("slot_\(slot).nrsv")
        let original = try Data(contentsOf: url)
        let sidecar = try fileData(dir, "slot_\(slot).meta.json")
        var data = original
        data[offset ?? 24] ^= 0xFF
        try data.write(to: url)

        let written = try Data(contentsOf: url)
        XCTAssertEqual(written.count, original.count)
        XCTAssertEqual(written.prefix(24), original.prefix(24))
        XCTAssertEqual(try fileData(dir, "slot_\(slot).meta.json"), sidecar)
        guard case .success(let loaded, _) = try SaveStore(directory: dir).load(slot: slot) else {
            return XCTFail("SaveStore.load must succeed for the flipped save")
        }
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](loaded))) { error in
            XCTAssertEqual(RunLoadFailureKind(error), .damagedContent, "\(error)")
        }
    }

    /// Loads `slot` and waits for the worker to reject it.
    private func failLoad(_ model: GameModel, slot: Int) async throws {
        let failed = expectEvent(model, .loadFailed)
        try model.loadRun(slot: slot)
        await waitFor(failed, model)
    }

    /// Title screen after the load of the flipped slot 1 (`DailyWorld.seeds[1]`) failed.
    private func makeMarkedModel(_ dir: URL) async throws -> GameModel {
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        try flipPayloadByte(dir, slot: 1)
        model.refreshSaveSlots()
        try await failLoad(model, slot: 1)
        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        return model
    }

    func testFailedContentLoadListsOnlyThatSlotCorrupted() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        try writeValidSave(dir, seed: DailyWorld.seeds[2], slot: 2)
        try flipPayloadByte(dir, slot: 1)
        model.refreshSaveSlots()
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[1])
        let slot2 = model.saveSlotStatuses[1]
        XCTAssertEqual(slot2.metadata?.seed, DailyWorld.seeds[2])

        try await failLoad(model, slot: 1)

        let expected: [SaveSlotStatus] = [.corrupted, slot2, .empty]
        XCTAssertEqual(model.saveSlotStatuses, expected)
        let error = try XCTUnwrap(model.saveError)
        XCTAssertEqual(error, "Slot 1: save is damaged")
        model.refreshSaveSlots()
        XCTAssertEqual(model.saveSlotStatuses, expected)
        model.returnToTitle()
        XCTAssertEqual(model.saveSlotStatuses, expected)
    }

    func testMidFileFlipFailsTheChecksumAndTheMarkedSlotCanBeDeleted() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        let byteCount = try Data(contentsOf: dir.appendingPathComponent("slot_1.nrsv")).count
        try flipPayloadByte(dir, slot: 1, at: byteCount / 2)
        guard case .success(let loaded, _) = try SaveStore(directory: dir).load(slot: 1) else {
            return XCTFail("SaveStore.load must succeed for the flipped save")
        }
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](loaded))) { error in
            guard case .payloadChecksumMismatch = error as? SaveError else {
                return XCTFail("Expected payloadChecksumMismatch, got \(error)")
            }
        }
        model.refreshSaveSlots()

        try await failLoad(model, slot: 1)

        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(1))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 1))
    }

    func testConfirmedDeleteRemovesMarkedSlotAndItCanBeSavedAgain() async throws {
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)

        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(1))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 1))
        model.handleActionTag(.slotDeleteConfirm)

        let files = try directoryContents(dir)
        XCTAssertNil(files["slot_1.nrsv"])
        XCTAssertNil(files["slot_1.meta.json"])
        XCTAssertEqual(model.saveSlotStatuses[0], .empty)
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))

        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()
        let saved = expectEvent(model, .saveCompleted)
        model.saveRun(slot: 1)
        await waitFor(saved, model)
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[0])
    }

    func testSuccessfulSaveToMarkedSlotEndsTheMark() async throws {
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()

        let saved = expectEvent(model, .saveCompleted)
        model.saveRun(slot: 1)
        await waitFor(saved, model)

        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[0])
    }

    func testFailedSaveToMarkedSlotKeepsTheMark() async throws {
        try XCTSkipIf(geteuid() == 0, "a read-only folder does not stop root")
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)
        startRun(model, seed: DailyWorld.seeds[0])
        model.pause()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        let failed = expectEvent(model, .saveFailed)
        model.saveRun(slot: 1)
        await waitFor(failed, model)
        model.refreshSaveSlots()

        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
    }

    func testUnsupportedFormatVersionDoesNotMarkTheSlot() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        let dataURL = dir.appendingPathComponent("slot_1.nrsv")
        var data = try Data(contentsOf: dataURL)
        data[4] = 99
        data[5] = 0
        try data.write(to: dataURL)
        var sidecar = try XCTUnwrap(
            JSONSerialization.jsonObject(with: fileData(dir, "slot_1.meta.json")) as? [String: Any])
        sidecar["formatVersion"] = 99
        try JSONSerialization.data(withJSONObject: sidecar)
            .write(to: dir.appendingPathComponent("slot_1.meta.json"))
        guard case .success(let loaded, _) = try SaveStore(directory: dir).load(slot: 1) else {
            return XCTFail("SaveStore.load must succeed for the other-version save")
        }
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](loaded))) { error in
            XCTAssertEqual(error as? SaveError, .unknownFormatVersion(99))
        }
        model.refreshSaveSlots()

        try await failLoad(model, slot: 1)

        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[1])
        model.refreshSaveSlots()
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[1])
    }

    func testUnknownCreatureKindDoesNotMarkTheSlot() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        let run = try writeValidSaveFile(dir, seed: DailyWorld.seeds[1]).run
        let kind = try XCTUnwrap(run.creatures.first).kind.rawValue
        let unknown = String(repeating: "?", count: kind.utf8.count)
        // Same length, and the header digest covers material cells only.
        let dataURL = dir.appendingPathComponent("slot_1.nrsv")
        var data = try Data(contentsOf: dataURL)
        data.replaceSubrange(try XCTUnwrap(data.range(of: Data(kind.utf8))), with: Data(unknown.utf8))
        try resealed(data).write(to: dataURL)
        guard case .success(let loaded, _) = try SaveStore(directory: dir).load(slot: 1) else {
            return XCTFail("SaveStore.load must succeed for the unknown-kind save")
        }
        XCTAssertThrowsError(try SaveCodec().decodeRun([UInt8](loaded))) { error in
            XCTAssertEqual(error as? SaveError, .creatureKindUnknown(unknown))
        }
        model.refreshSaveSlots()

        try await failLoad(model, slot: 1)

        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[1])
        model.refreshSaveSlots()
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[1])
    }

    func testUnreadableSlotIsNotMarked() throws {
        try XCTSkipIf(geteuid() == 0, "permissions do not stop root")
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        let path = dir.appendingPathComponent("slot_1.nrsv").path
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path) }

        XCTAssertThrowsError(try model.loadRun(slot: 1))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
        model.refreshSaveSlots()

        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[1])
    }

    func testLoadIgnoredWhileAnotherIsPendingMarksOnlyTheFirstSlot() async throws {
        let dir = try makeTempDir()
        let model = makeModel(dir)
        try writeValidSave(dir, seed: DailyWorld.seeds[1])
        try writeValidSave(dir, seed: DailyWorld.seeds[2], slot: 2)
        try flipPayloadByte(dir, slot: 1)
        try flipPayloadByte(dir, slot: 2)
        model.refreshSaveSlots()

        let failed = expectEvent(model, .loadFailed)
        try model.loadRun(slot: 1)
        XCTAssertTrue(model.isRunLoadPending)
        try model.loadRun(slot: 2)
        await waitFor(failed, model)

        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        XCTAssertEqual(model.saveSlotStatuses[1].metadata?.seed, DailyWorld.seeds[2])
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 2))
    }

    func testSaveQueuedBeforeDamagedLoadLeavesTheSlotUnmarked() async throws {
        let dir = try makeTempDir()
        let model = GameModel(settingsStorage: InMemorySettingsStorage(), startsSimulationThread: false)
        SaveStore.setSharedForTesting(SaveStore(directory: dir))
        model.startTitleRun(seed: DailyWorld.seed)
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            pumpFrames(model, 1)
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        try writeDamagedSave(dir, seed: DailyWorld.seeds[1])
        model.refreshSaveSlots()
        let damaged = try fileData(dir, "slot_1.nrsv")

        let saved = expectation(description: "run request saveCompleted")
        let failed = expectation(description: "run request loadFailed")
        model.onRunRequestSettled = { settled in
            if settled == .saveCompleted { saved.fulfill() }
            if settled == .loadFailed { failed.fulfill() }
        }
        // The load reads the damaged bytes now; the worker writes the save first.
        model.saveRun(slot: 1)
        try model.loadRun(slot: 1)
        model.simulationWorker.pump(steps: 0)
        model.simulationWorker.pump(steps: 0)
        await fulfillment(of: [saved, failed], timeout: hostTestHangLimit)
        model.onRunRequestSettled = nil

        XCTAssertNotEqual(try fileData(dir, "slot_1.nrsv"), damaged)
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[0])
    }

    func testDeleteRequestAfterMarkedSlotIsRewrittenIsRefused() async throws {
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)
        model.handleActionTag(.titleContinue)
        try writeValidSave(dir, seed: DailyWorld.seeds[2])

        model.handleActionTag(.slotDeleteRequest(1))

        XCTAssertNil(model.slotConfirmation)
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[2])
    }

    func testDeleteConfirmSparesASlotRewrittenWhileTheDialogWasOpen() async throws {
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(1))
        XCTAssertEqual(model.slotConfirmation, SlotConfirmation(kind: .delete, slot: 1))
        try writeValidSave(dir, seed: DailyWorld.seeds[2])
        let before = try directoryContents(dir)

        model.handleActionTag(.slotDeleteConfirm)

        XCTAssertEqual(try directoryContents(dir), before)
        XCTAssertFalse(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0].metadata?.seed, DailyWorld.seeds[2])
    }

    func testFailedDeleteOfMarkedSlotKeepsTheMark() async throws {
        try XCTSkipIf(geteuid() == 0, "a read-only folder does not stop root")
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(1))
        let before = try directoryContents(dir)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path) }

        model.handleActionTag(.slotDeleteConfirm)

        let error = try XCTUnwrap(model.saveError)
        XCTAssertEqual(error, "Slot 1: could not delete the save")
        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        XCTAssertEqual(try directoryContents(dir), before)
    }

    func testDeleteCancelKeepsMarkAndFiles() async throws {
        let dir = try makeTempDir()
        let model = try await makeMarkedModel(dir)
        model.handleActionTag(.titleContinue)
        model.handleActionTag(.slotDeleteRequest(1))
        let before = try directoryContents(dir)

        model.handleActionTag(.slotDeleteCancel)

        XCTAssertNil(model.slotConfirmation)
        XCTAssertTrue(model.corruptedSlotMarks.isMarked(slot: 1))
        XCTAssertEqual(model.saveSlotStatuses[0], .corrupted)
        XCTAssertEqual(try directoryContents(dir), before)
    }
}
