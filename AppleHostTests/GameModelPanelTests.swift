import XCTest
import GamePresentation
@testable import Noirpx

/// Tests for the in-game panel toggles on GameModel: each panel opens on its
/// own trigger, Tab with the world map open swaps the map for the inventory,
/// and the toggles do nothing outside a played run.
@MainActor
final class GameModelPanelTests: XCTestCase {

    private func makePlayingModel() -> GameModel {
        let model = GameModel(settingsStorage: InMemorySettingsStorage())
        model.appScreen = .playing
        return model
    }

    func testPanelsStartClosed() {
        let model = makePlayingModel()
        XCTAssertFalse(model.inventoryOpen)
        XCTAssertFalse(model.materialPickerOpen)
        XCTAssertFalse(model.debugPanelOpen)
        XCTAssertFalse(model.showWorldMap)
    }

    func testTabTogglesOnlyTheInventory() {
        let model = makePlayingModel()
        model.toggleInventory()
        XCTAssertTrue(model.inventoryOpen)
        XCTAssertFalse(model.showWorldMap)
        XCTAssertFalse(model.materialPickerOpen)
        XCTAssertFalse(model.debugPanelOpen)
        model.toggleInventory()
        XCTAssertFalse(model.inventoryOpen)
    }

    func testTabWithTheMapOpenClosesTheMapAndOpensTheInventory() {
        let model = makePlayingModel()
        model.toggleWorldMap()
        XCTAssertTrue(model.showWorldMap)
        model.handleActionTag(.toggleInventory)
        XCTAssertFalse(model.showWorldMap, "Tab closes the map")
        XCTAssertTrue(model.inventoryOpen, "and opens the inventory")

        // With the inventory already open, the map still swaps for it (stays open).
        model.toggleWorldMap()
        model.toggleInventory()
        XCTAssertFalse(model.showWorldMap)
        XCTAssertTrue(model.inventoryOpen)
    }

    func testMapTogglesRegardlessOfTheInventory() {
        let model = makePlayingModel()
        model.toggleInventory()
        model.handleActionTag(.toggleWorldMap)
        XCTAssertTrue(model.showWorldMap)
        XCTAssertTrue(model.inventoryOpen, "M does not touch the inventory")
        model.handleActionTag(.toggleWorldMap)
        XCTAssertFalse(model.showWorldMap)
        XCTAssertTrue(model.inventoryOpen)
    }

    func testPickerAndDebugToggleIndependently() {
        let model = makePlayingModel()
        model.handleActionTag(.toggleMaterialPicker)
        XCTAssertTrue(model.materialPickerOpen)
        XCTAssertFalse(model.debugPanelOpen)
        model.handleActionTag(.toggleDebugPanel)
        XCTAssertTrue(model.debugPanelOpen)
        XCTAssertTrue(model.materialPickerOpen)
        XCTAssertFalse(model.inventoryOpen)
        model.toggleMaterialPicker()
        model.toggleDebugPanel()
        XCTAssertFalse(model.materialPickerOpen)
        XCTAssertFalse(model.debugPanelOpen)
    }

    func testPanelTogglesDoNothingOutsideAPlayedRun() {
        let model = GameModel(settingsStorage: InMemorySettingsStorage())
        for screen in [AppScreen.title, .paused, .settings, .died] {
            model.appScreen = screen
            model.toggleInventory()
            model.toggleMaterialPicker()
            model.toggleDebugPanel()
            XCTAssertFalse(model.inventoryOpen, "\(screen)")
            XCTAssertFalse(model.materialPickerOpen, "\(screen)")
            XCTAssertFalse(model.debugPanelOpen, "\(screen)")
        }
    }

    func testNewRunClosesEveryPanel() {
        let model = makePlayingModel()
        model.toggleInventory()
        model.toggleMaterialPicker()
        model.toggleDebugPanel()
        model.toggleWorldMap()
        model.newRun(seed: DailyWorld.seed)
        XCTAssertFalse(model.inventoryOpen)
        XCTAssertFalse(model.materialPickerOpen)
        XCTAssertFalse(model.debugPanelOpen)
        XCTAssertFalse(model.showWorldMap)
    }
}
