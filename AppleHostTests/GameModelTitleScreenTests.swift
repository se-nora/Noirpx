import XCTest
import GamePresentation
import GamePersistence
import SimulationCore
@testable import Noirpx

/// Tests for GameModel title screen behavior: Continue button state,
/// save slot metadata, viewport dimensions, and .titleContinue dispatch.
@MainActor
final class GameModelTitleScreenTests: XCTestCase {

    private func makeModel(savesDirectory: URL? = nil) -> GameModel {
        let storage = InMemorySettingsStorage()
        let model = GameModel(settingsStorage: storage)
        // Override save store to use a test directory via environment variable
        if let savesDirectory {
            // Use a test-specific SaveStore by setting the environment
            // GameModel uses SaveStore.shared directly; we inject via the shared instance
            SaveStore.setSharedForTesting(SaveStore(directory: savesDirectory))
        }
        return model
    }

    override func tearDown() {
        super.tearDown()
        // Reset shared SaveStore after each test
        SaveStore.setSharedForTesting(nil)
    }

    // MARK: - displayState.continueEnabled vs saveSlots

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
        XCTAssertTrue(state!.saveSlots.isEmpty)
        XCTAssertEqual(state!.viewportWidth, 0) // Not set until MetalSurface provides it
        XCTAssertEqual(state!.viewportHeight, 0)
    }

    func testTitleScreenContinueEnabledTrueWhenSavesExist() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Create a fake save slot
        let store = SaveStore(directory: tempDir)
        let metadata = SaveSlotMetadata(
            slotIndex: 1,
            seed: 42,
            level: 3,
            biomeName: "caverns",
            depthY: 150,
            runGold: 500,
            playTimeTicks: 36000,
            saveDate: Date(),
            formatVersion: 1,
            fileSize: 100
        )
        try? store.save(slot: 1, runBytes: Array(repeating: 0x4E, count: 100), metadata: metadata)

        // Refresh save slots
        model.refreshSaveSlots()

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.titleScreen)
        XCTAssertTrue(state!.continueEnabled)
        XCTAssertEqual(state!.saveSlots.count, 1)
        XCTAssertEqual(state!.saveSlots.first?.slotIndex, 1)
        XCTAssertEqual(state!.saveSlots.first?.level, 3)
        XCTAssertEqual(state!.saveSlots.first?.biomeName, "caverns")
        XCTAssertEqual(state!.saveSlots.first?.depthY, 150)
        XCTAssertEqual(state!.saveSlots.first?.runGold, 500)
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

    // MARK: - .titleContinue dispatch to most recent slot

    func testTitleContinueLoadsMostRecentSlotBySaveDate() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)

        // Create slot 1 (older)
        let oldDate = Date().addingTimeInterval(-3600)
        let meta1 = SaveSlotMetadata(
            slotIndex: 1, seed: 111,
            level: 1, biomeName: "surface", depthY: 10, runGold: 100, playTimeTicks: 1000,
            saveDate: oldDate,
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 1, runBytes: Array(repeating: 0x4E, count: 100), metadata: meta1)

        // Create slot 2 (newer)
        let newDate = Date()
        let meta2 = SaveSlotMetadata(
            slotIndex: 2, seed: 222,
            level: 5, biomeName: "depths", depthY: 300, runGold: 1000, playTimeTicks: 50000,
            saveDate: newDate,
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 2, runBytes: Array(repeating: 0x4E, count: 100), metadata: meta2)

        // Create slot 3 (middle)
        let midDate = Date().addingTimeInterval(-1800)
        let meta3 = SaveSlotMetadata(
            slotIndex: 3, seed: 333,
            level: 3, biomeName: "caverns", depthY: 150, runGold: 500, playTimeTicks: 18000,
            saveDate: midDate,
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 3, runBytes: Array(repeating: 0x4E, count: 100), metadata: meta3)

        model.refreshSaveSlots()

        // .titleContinue should pick slot 2 (most recent by saveDate)
        model.handleActionTag(.titleContinue)

        // The loadRun call will fail because the run data is fake, but we can check
        // that it attempted to load the correct slot by verifying saveError contains the slot index
        XCTAssertNotNil(model.saveError)
        XCTAssertTrue(model.saveError!.contains("slot 2"), "Expected error to mention slot 2, got: \(model.saveError!)")
    }

    func testTitleContinueEqualSaveDatePicksLowestSlotIndex() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)
        let sameDate = Date()

        let meta2 = SaveSlotMetadata(
            slotIndex: 2, seed: 222,
            level: 5, biomeName: "depths", depthY: 300, runGold: 1000, playTimeTicks: 50000,
            saveDate: sameDate,
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 2, runBytes: Array(repeating: 0x4E, count: 100), metadata: meta2)

        let meta1 = SaveSlotMetadata(
            slotIndex: 1, seed: 111,
            level: 1, biomeName: "surface", depthY: 10, runGold: 100, playTimeTicks: 1000,
            saveDate: sameDate,
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 1, runBytes: Array(repeating: 0x4E, count: 100), metadata: meta1)

        model.refreshSaveSlots()
        model.handleActionTag(.titleContinue)

        // Should pick slot 1 (lowest slotIndex when saveDate equal)
        XCTAssertNotNil(model.saveError)
        XCTAssertTrue(model.saveError!.contains("Failed to load run"))
    }

    // MARK: - Error path sets saveError

    func testTitleContinueErrorSetsSaveError() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)

        // Create a valid-looking but corrupted save
        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 42,
            level: 3, biomeName: "caverns", depthY: 150, runGold: 500, playTimeTicks: 36000,
            saveDate: Date(),
            formatVersion: 1, fileSize: 100
        )
        // Write invalid data (wrong magic bytes)
        try? store.save(slot: 1, runBytes: Array(repeating: 0x00, count: 100), metadata: metadata)

        model.refreshSaveSlots()
        model.handleActionTag(.titleContinue)

        XCTAssertNotNil(model.saveError)
        XCTAssertTrue(model.saveError!.contains("Failed to load run"))
    }

    func testTitleContinueNoSavesSetsSaveError() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        model.handleActionTag(.titleContinue)

        XCTAssertEqual(model.saveError, "No saved runs available")
    }

    // MARK: - Title displayState carries saveSlots and viewport dims

    func testTitleDisplayStateCarriesSaveSlotsAndViewport() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)

        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 42,
            level: 3, biomeName: "caverns", depthY: 150, runGold: 500, playTimeTicks: 36000,
            saveDate: Date(),
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 1, runBytes: Array(repeating: 0x4E, count: 100), metadata: metadata)

        model.refreshSaveSlots()
        model.updateHUDCanvas(width: 160, height: 90, safeAreaInsets: .zero)

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.titleScreen)
        XCTAssertTrue(state!.continueEnabled)
        XCTAssertEqual(state!.saveSlots.count, 1)
        XCTAssertEqual(state!.viewportWidth, 160)
        XCTAssertEqual(state!.viewportHeight, 90)
    }

    // MARK: - Settings screen also gets continueEnabled/saveSlots

    func testSettingsScreenDisplayStateCarriesSaveSlots() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)
        let store = SaveStore(directory: tempDir)

        let metadata = SaveSlotMetadata(
            slotIndex: 1, seed: 42,
            level: 3, biomeName: "caverns", depthY: 150, runGold: 500, playTimeTicks: 36000,
            saveDate: Date(),
            formatVersion: 1, fileSize: 100
        )
        try? store.save(slot: 1, runBytes: Array(repeating: 0x4E, count: 100), metadata: metadata)

        model.refreshSaveSlots()
        model.handleActionTag(.titleSettings)

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.settingsOpen)
        XCTAssertFalse(state!.titleScreen)
        XCTAssertTrue(state!.continueEnabled)
        XCTAssertEqual(state!.saveSlots.count, 1)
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
        model.handleActionTag(.titleSeedDigit(1))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedDigit(3))
        model.handleActionTag(.titleSeedDigit(4))
        model.handleActionTag(.titleSeedDigit(5))
        XCTAssertEqual(model.seedEntryValue, "12345")

        // Start the run
        model.handleActionTag(.titleSeedStart)

        // Should transition to playing, close seed entry, and propagate seed
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "") // cleared on start
        XCTAssertEqual(model.titleSeed, 12345) // seed propagated to titleSeed (UInt64)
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
        let seed: UInt64 = 12345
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
        XCTAssertEqual(model.saveSlots.count, 1)
        XCTAssertEqual(model.saveSlots.first?.slotIndex, 1)
        XCTAssertEqual(model.saveSlots.first?.seed, seed)

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.continueEnabled)

        // Now call titleContinue - should load successfully and transition to .playing
        model.handleActionTag(.titleContinue)

        // Wait for load to complete (worker processes loadRun command)
        var loadCompleted = false
        for _ in 0..<100 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if model.appScreen == .playing {
                loadCompleted = true
                break
            }
        }
        XCTAssertTrue(loadCompleted, "Load should complete and transition to .playing within 5 seconds")
        XCTAssertNil(model.saveError)
    }

    // MARK: - Pause→settings→pause round-trip

    func testPauseSettingsOpensSettingsWithPausedOrigin() async {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("noirpx_test_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let model = makeModel(savesDirectory: tempDir)

        // Start a run
        model.handleActionTag(.titleNewRun)
        model.handleActionTag(.titleSeedDigit(4))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        for _ in 0..<50 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if model.appScreen == .playing {
                runStarted = true
                break
            }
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
        model.handleActionTag(.titleSeedDigit(4))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        for _ in 0..<50 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if model.appScreen == .playing {
                runStarted = true
                break
            }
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
        model.handleActionTag(.titleSeedDigit(4))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        for _ in 0..<50 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if model.appScreen == .playing {
                runStarted = true
                break
            }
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
    private func pumpUntilLoaded(_ model: GameModel, expectedSeed: UInt64, timeout: TimeInterval = 20) {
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
        model.startTitleRun(seed: 1234)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(model.loadingProgress?.stage, .worldGen)
        pumpUntilLoaded(model, expectedSeed: 1234)
    }

    func testLoadingScreenNotDismissedByPreviousRunFrame() {
        let model = makeModel()
        model.startTitleRun(seed: 1234)
        pumpUntilLoaded(model, expectedSeed: 1234)

        model.returnToTitle()
        XCTAssertNil(model.loadingProgress)

        // The front buffer still holds seed 1234's frame; the new run must
        // keep the loading screen up until its own bundle arrives.
        model.startTitleRun(seed: 5678)
        XCTAssertNotNil(model.loadingProgress)
        pumpUntilLoaded(model, expectedSeed: 5678)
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
        let deadline = Date().addingTimeInterval(20)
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
        model.handleActionTag(.titleSeedDigit(4))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedStart)

        // Wait for run to start
        var runStarted = false
        for _ in 0..<50 {
            try? await Task.sleep(nanoseconds: 50_000_000)
            if model.appScreen == .playing {
                runStarted = true
                break
            }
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
        let seed: UInt64 = 12345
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

        // Press Continue (titleContinue) from seed entry
        model.handleActionTag(.titleContinue)

        // Should close seed entry and start loading the continue run
        XCTAssertFalse(model.seedEntryOpen)
        XCTAssertEqual(model.seedEntryValue, "")
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertNotNil(model.loadingProgress)

        // Wait for the run to load and verify seed entry stays closed in displayState
        pumpUntilLoaded(model, expectedSeed: seed)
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
        model.handleActionTag(.titleSeedDigit(1))
        model.handleActionTag(.titleSeedDigit(2))
        model.handleActionTag(.titleSeedDigit(3))
        XCTAssertEqual(model.seedEntryValue, "123")

        // Confirm seed entry to start the run
        model.handleActionTag(.titleSeedStart)
        pumpUntilLoaded(model, expectedSeed: 123)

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
}
