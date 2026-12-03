import XCTest
import GamePresentation
@testable import Noirpx

/// Tests for GameModel settings dispatch and origin tracking.
/// Validates that .titleSettings opens settings, close returns to origin,
/// and displayState reflects settingsOpen correctly without an active run.
@MainActor
final class GameModelSettingsDispatchTests: XCTestCase {

    private func makeModel() -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage())
    }

    // MARK: - Title → Settings → Title

    func testTitleSettingsOpensSettingsScreen() {
        let model = makeModel()
        XCTAssertEqual(model.appScreen, .title)

        model.handleActionTag(.titleSettings)

        XCTAssertEqual(model.appScreen, .settings)
        XCTAssertNotNil(model.displayState)
        XCTAssertTrue(model.displayState!.settingsOpen)
        XCTAssertEqual(model.displayState!.settingsTab, .audio)
        XCTAssertEqual(model.displayState!.masterVolume, 1.0)
        XCTAssertEqual(model.displayState!.sfxVolume, 1.0)
        XCTAssertEqual(model.displayState!.musicVolume, 1.0)
        XCTAssertFalse(model.displayState!.isMuted)
    }

    func testCloseSettingsFromTitleReturnsToTitle() {
        let model = makeModel()
        model.handleActionTag(.titleSettings)
        XCTAssertEqual(model.appScreen, .settings)

        model.handleActionTag(.settingsClose)

        XCTAssertEqual(model.appScreen, .title)
    }

    // MARK: - Pause → Settings → Pause (regression guard)

    func testPauseSettingsOpensSettingsScreen() {
        let model = makeModel()
        model.appScreen = .paused

        model.handleActionTag(.pauseSettings)

        XCTAssertEqual(model.appScreen, .settings)
        XCTAssertTrue(model.displayState!.settingsOpen)
    }

    func testCloseSettingsFromPauseReturnsToPause() {
        let model = makeModel()
        model.appScreen = .paused
        model.handleActionTag(.pauseSettings)
        XCTAssertEqual(model.appScreen, .settings)

        model.handleActionTag(.settingsClose)

        XCTAssertEqual(model.appScreen, .paused)
    }

    // MARK: - displayState without bundle (title/settings screens)

    func testDisplayStateSettingsFieldsWhenOpen() {
        let model = makeModel()
        model.handleActionTag(.titleSettings)

        model.handleActionTag(.setMasterVolume(1.0))
        model.handleActionTag(.setSfxVolume(1.0))
        model.handleActionTag(.setMusicVolume(1.0))

        let state = model.displayState
        XCTAssertNotNil(state)
        XCTAssertTrue(state!.settingsOpen)
        XCTAssertEqual(state!.settingsTab, .audio)
        XCTAssertEqual(state!.masterVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(state!.sfxVolume, 1.0, accuracy: 0.001)
        XCTAssertEqual(state!.musicVolume, 1.0, accuracy: 0.001)
        XCTAssertFalse(state!.isMuted)
        XCTAssertEqual(state!.textScale, 1.0, accuracy: 0.001)
        XCTAssertFalse(state!.reducedMotion)
        XCTAssertFalse(state!.highContrast)
        XCTAssertEqual(state!.colorblindMode, "none")
    }

    func testDisplayStateTitleScreenFlag() {
        let model = makeModel()
        // On title, titleScreen should be true
        XCTAssertTrue(model.displayState!.titleScreen)
        XCTAssertFalse(model.displayState!.settingsOpen)

        model.handleActionTag(.titleSettings)
        XCTAssertTrue(model.displayState!.settingsOpen)
        XCTAssertFalse(model.displayState!.titleScreen)

        model.handleActionTag(.settingsClose)
        XCTAssertTrue(model.displayState!.titleScreen)
        XCTAssertFalse(model.displayState!.settingsOpen)
    }

    // MARK: - Volume changes persist to displayState

    func testVolumeChangesReflectInDisplayState() {
        let model = makeModel()
        model.handleActionTag(.titleSettings)

        model.handleActionTag(.setMasterVolume(0.5))
        model.handleActionTag(.setSfxVolume(0.3))
        model.handleActionTag(.setMusicVolume(0.7))

        XCTAssertEqual(model.displayState!.masterVolume, 0.5, accuracy: 0.001)
        XCTAssertEqual(model.displayState!.sfxVolume, 0.3, accuracy: 0.001)
        XCTAssertEqual(model.displayState!.musicVolume, 0.7, accuracy: 0.001)
    }

    // MARK: - Settings tab switching

    func testSettingsTabSwitchReflectsInDisplayState() {
        let model = makeModel()
        model.handleActionTag(.titleSettings)

        model.handleActionTag(.settingsTab(.graphics))
        XCTAssertEqual(model.displayState!.settingsTab, .graphics)

        model.handleActionTag(.settingsTab(.accessibility))
        XCTAssertEqual(model.displayState!.settingsTab, .accessibility)
    }
}