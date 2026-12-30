import XCTest
import GamePresentation
import GamePersistence
import SimulationCore
import SandboxScenarios
@testable import Noirpx

/// `GameModel.displayState` must expose `.playing` for an active run, which
/// `WandSlotStrip` requires, and must not on menus or in sandbox playback.
@MainActor
final class GameModelDisplayStateTests: XCTestCase {

    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("noirpx_gmds_\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        SaveStore.setSharedForTesting(nil)
        try? FileManager.default.removeItem(at: tempDir)
        tempDir = nil
        super.tearDown()
    }

    /// Creates a GameModel with a never-started worker (synchronous pump)
    /// and a temporary save store; `craftAnywhere` grants the perk of that name.
    private func makeModel(catalog: [SandboxScenario] = SandboxCatalog.appPlayable,
                           craftAnywhere: Bool = false) -> GameModel {
        SaveStore.setSharedForTesting(SaveStore(directory: tempDir))
        return GameModel(
            settingsStorage: InMemorySettingsStorage(),
            sandboxCatalog: catalog,
            startsSimulationThread: false,
            craftAnywhere: craftAnywhere
        )
    }

    /// Pumps `update(at:)` and the main run loop for `frames` frames.
    private func pumpFrames(_ model: GameModel, _ frames: Int) {
        for _ in 0..<frames {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    /// Pumps the simulation worker and model until `loadingProgress == nil` and a
    /// non-empty bundle with the expected seed arrives, or timeout.
    private func pumpUntilLoaded(_ model: GameModel, expectedSeed: UInt64, timeout: TimeInterval = hostTestHangLimit) {
        let deadline = Date().addingTimeInterval(timeout)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            pumpFrames(model, 1)
            if model.loadingProgress == nil {
                XCTAssertEqual(model.currentBundle?.seed, expectedSeed,
                               "Loading screen dismissed by a stale bundle")
            }
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    /// Renders the standard HUD tree for the given state and returns the GameUI
    /// (whose children include the WandSlotStrip with its updated frame).
    private func renderStandardHUD(state: DisplayListState, width: Int, height: Int) -> GameUI {
        let canvas = HUDCanvas(destinationWidth: width, destinationHeight: height)!
        var ui = GameUI.standard(canvas: canvas)
        _ = ui.displayList(state: state)
        return ui
    }

    private func wandStrip(from ui: GameUI) throws -> WandSlotStrip {
        try XCTUnwrap(ui.children.compactMap { $0 as? WandSlotStrip }.first)
    }

    // MARK: - Core regression test: active run (playing)

    func testDisplayStateOutcomeIsPlayingForActiveRun() throws {
        let model = makeModel()
        model.startTitleRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)

        // Provide HUD canvas size so displayState is non-nil
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState, "displayState must be non-nil for a loaded run")
        XCTAssertEqual(state.outcome, .playing, "Active run must map to .playing")
        XCTAssertFalse(state.runEnded, "runEnded must be false while playing")
        XCTAssertNil(state.sandboxPlayback, "Active run must not be sandbox playback")
    }

    func testDisplayStateCarriesTheRunsPerks() throws {
        let plain = makeModel()
        plain.startTitleRun(seed: DailyWorld.seed)
        pumpUntilLoaded(plain, expectedSeed: DailyWorld.seed)
        plain.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)
        XCTAssertEqual(try XCTUnwrap(plain.displayState).activePerks, [])

        let granted = makeModel(craftAnywhere: true)
        granted.startTitleRun(seed: DailyWorld.seed)
        pumpUntilLoaded(granted, expectedSeed: DailyWorld.seed)
        granted.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)
        XCTAssertEqual(try XCTUnwrap(granted.displayState).activePerks, [.craftAnywhere])
    }

    func testWandSlotStripRendersNonEmptyFromActiveRunDisplayState() throws {
        let model = makeModel()
        model.startTitleRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        // The wand in a fresh run has capacity > 0 and at least one spell in slot 0
        XCTAssertGreaterThan(state.wand.capacity, 0, "Fresh run wand must have capacity > 0")
        XCTAssertNotNil(state.wand.slots[0], "Slot 0 must have a spell")

        // Render the standard HUD tree and check WandSlotStrip produces a non-empty frame
        let ui = renderStandardHUD(state: state, width: 480, height: 270)
        let strip = try wandStrip(from: ui)
        XCTAssertGreaterThan(strip.frame.size.width, 0, "WandSlotStrip frame width must be > 0")
        XCTAssertGreaterThan(strip.frame.size.height, 0, "WandSlotStrip frame height must be > 0")
    }

    // MARK: - Brush

    func testOneUpdateClearsThePaintPress() {
        let model = makeModel()
        model.startTitleRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)
        model.setPaintHeld(true, cell: CellPosition(x: 1, y: 2))
        XCTAssertTrue(model.heldInput.paintPressed)

        model.update(at: ProcessInfo.processInfo.systemUptime)

        XCTAssertFalse(model.heldInput.paintPressed, "the press goes to the worker once")
        XCTAssertTrue(model.heldInput.paintHeld)
    }

    func testPickingAMaterialLeavesTheExplosionBrushInTheDisplayState() throws {
        let model = makeModel()
        model.startTitleRun(seed: DailyWorld.seed)
        pumpUntilLoaded(model, expectedSeed: DailyWorld.seed)
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        model.handleActionTag(.selectExplosion)
        XCTAssertTrue(try XCTUnwrap(model.displayState).explosionBrushSelected)
        model.handleActionTag(.selectErase)
        XCTAssertFalse(try XCTUnwrap(model.displayState).explosionBrushSelected)
    }

    // MARK: - Menu screens (title, settings) - verify they correctly show nil outcome

    func testDisplayStateOutcomeIsNilOnTitleScreen() throws {
        let model = makeModel()
        XCTAssertEqual(model.appScreen, .title)
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.titleScreen)
        XCTAssertNil(state.outcome, "Title screen must have outcome == nil")
        XCTAssertNil(state.sandboxPlayback)
    }

    func testWandSlotStripRendersEmptyOnTitleScreen() throws {
        let model = makeModel()
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        let ui = renderStandardHUD(state: state, width: 480, height: 270)
        let strip = try wandStrip(from: ui)
        // On title screen, outcome is nil, so WandSlotStrip.guard fails and frame stays empty
        XCTAssertEqual(strip.frame.size.width, 0, "WandSlotStrip frame must be empty on title screen")
        XCTAssertEqual(strip.frame.size.height, 0)
    }

    func testDisplayStateOutcomeIsNilOnSettingsScreen() throws {
        let model = makeModel()
        model.handleActionTag(.titleSettings)
        XCTAssertEqual(model.appScreen, .settings)
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        XCTAssertTrue(state.settingsOpen)
        XCTAssertNil(state.outcome, "Settings screen must have outcome == nil")
        XCTAssertNil(state.sandboxPlayback)
    }

    func testWandSlotStripRendersEmptyOnSettingsScreen() throws {
        let model = makeModel()
        model.handleActionTag(.titleSettings)
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        let ui = renderStandardHUD(state: state, width: 480, height: 270)
        let strip = try wandStrip(from: ui)
        XCTAssertEqual(strip.frame.size.width, 0)
        XCTAssertEqual(strip.frame.size.height, 0)
    }

    // MARK: - Sandbox playback

    func testWandSlotStripRendersEmptyDuringSandboxPlayback() throws {
        let model = makeModel()
        model.openSandboxList()
        model.startSandbox(index: 0)
        XCTAssertEqual(model.appScreen, .sandbox)
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while model.loadingProgress != nil, Date() < deadline {
            model.simulationWorker.pump(steps: 1)
            pumpFrames(model, 1)
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
        model.updateHUDCanvas(width: 480, height: 270, safeAreaInsets: .zero)

        let state = try XCTUnwrap(model.displayState)
        XCTAssertNotNil(state.sandboxPlayback)
        let strip = try wandStrip(from: renderStandardHUD(state: state, width: 480, height: 270))
        XCTAssertEqual(strip.frame.size.width, 0)
        XCTAssertEqual(strip.frame.size.height, 0)
    }
}
