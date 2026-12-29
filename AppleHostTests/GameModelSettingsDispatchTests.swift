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

        for tag in sliderTags(percent: 100) {
            model.handleActionTag(tag)
        }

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

        for (slider, percent) in [50, 30, 70].enumerated() {
            model.handleActionTag(sliderTags(percent: percent)[slider])
        }

        XCTAssertEqual(model.displayState!.masterVolume, 0.5, accuracy: 0.001)
        XCTAssertEqual(model.displayState!.sfxVolume, 0.3, accuracy: 0.001)
        XCTAssertEqual(model.displayState!.musicVolume, 0.7, accuracy: 0.001)
    }

    // MARK: - Volume sliders

    private func makeModel(audioStorage: AudioRouter.AudioSettingsStorage) -> GameModel {
        GameModel(settingsStorage: InMemorySettingsStorage(),
                  audioEngine: AudioEngine(router: AudioRouter(storage: audioStorage),
                                           engineStartMode: .disabled))
    }

    /// The Master, SFX and Music slider tags as a press at `percent` sends them.
    private func sliderTags(percent: Int) -> [DisplayActionTag] {
        [.adjustMasterVolume(trackX: 0, trackY: 0, trackW: 100, trackH: 8, thumbSize: 10, progress: percent),
         .adjustSfxVolume(trackX: 0, trackY: 0, trackW: 100, trackH: 8, thumbSize: 10, progress: percent),
         .adjustMusicVolume(trackX: 0, trackY: 0, trackW: 100, trackH: 8, thumbSize: 10, progress: percent)]
    }

    private func volumes(of model: GameModel) -> [Float] {
        [model.masterVolume, model.sfxVolume, model.musicVolume]
    }

    func testEachSliderSetsOnlyItsOwnVolume() {
        let model = makeModel(audioStorage: InMemoryAudioSettingsStorage())
        for percent in [0, 25, 50, 75, 100] {
            for (slider, tag) in sliderTags(percent: percent).enumerated() {
                var expected = volumes(of: model)
                expected[slider] = Float(percent) / 100
                model.handleActionTag(tag)
                XCTAssertEqual(volumes(of: model), expected, tag.jsonString)
            }
        }
    }

    func testSliderVolumesPersistToANewRouterAndModel() throws {
        let suite = "noirpx-slider-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let writer = makeModel(audioStorage: UserDefaultsStorage(defaults))
        for (slider, percent) in [25, 53, 75].enumerated() {
            writer.handleActionTag(sliderTags(percent: percent)[slider])
        }

        let reader = makeModel(audioStorage: UserDefaultsStorage(defaults))
        XCTAssertEqual(volumes(of: reader), [0.25, 0.53, 0.75])
    }

    func testSlidersAreAccessibleWithLabelHintAndValue() throws {
        let model = makeModel(audioStorage: InMemoryAudioSettingsStorage())
        model.handleActionTag(.titleSettings)
        for (slider, percent) in [25, 53, 75].enumerated() {
            model.handleActionTag(sliderTags(percent: percent)[slider])
        }
        let state = try XCTUnwrap(model.displayState)

        let regions = HUDLayout.settingsScreen(width: 480, height: 270, state: state).items.compactMap { item -> HitRegion? in
            if case .hitRegion(let rect, let tag) = item, tag.isSliderDrag { return HitRegion(rect: rect, tag: tag) }
            return nil
        }
        let specs = HUDAccessibility.elementSpecs(for: regions, state: state)

        XCTAssertEqual(specs.map(\.label), ["Master volume", "Sound effects volume", "Music volume"])
        XCTAssertEqual(specs.map(\.hint), ["Adjusts master volume", "Adjusts sound effects volume", "Adjusts music volume"])
        XCTAssertEqual(specs.map(\.value), ["25%", "53%", "75%"])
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

    // MARK: - Escape key handling

    func testEscapeFromSettingsOverPauseReturnsToPause() {
        // No worker thread: ticks happen only through `pump`, so they can be counted.
        let model = GameModel(settingsStorage: InMemorySettingsStorage(),
                              startsSimulationThread: false)
        func step(_ steps: Int) {
            model.simulationWorker.pump(steps: steps)
            model.update(at: 0)
        }
        model.newRun()
        step(0)
        step(2)
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertGreaterThan(model.simulationWorker.readFront().totalSteps, 0, "the run advances while playing")

        model.pause()
        let stepsAtPause = model.simulationWorker.readFront().totalSteps
        model.handleActionTag(.pauseSettings)
        XCTAssertEqual(model.appScreen, .settings)
        step(4)

        model.handleEscape()

        XCTAssertEqual(model.appScreen, .paused, "Escape from settings over pause returns to pause")
        XCTAssertTrue(model.isPaused, "the run stays paused")
        step(4)
        XCTAssertEqual(model.appScreen, .paused)
        XCTAssertEqual(model.simulationWorker.readFront().totalSteps, stepsAtPause,
                       "no tick runs in Settings or after Escape")

        // A second Escape resumes, so the count above could have moved.
        model.handleEscape()
        XCTAssertEqual(model.appScreen, .playing)
        step(2)
        XCTAssertGreaterThan(model.simulationWorker.readFront().totalSteps, stepsAtPause)
    }

    func testEscapeFromSettingsOverTitleReturnsToTitle() {
        let model = makeModel()
        model.handleActionTag(.titleSettings)
        XCTAssertEqual(model.appScreen, .settings)

        model.handleEscape()

        XCTAssertEqual(model.appScreen, .title, "Escape from settings over title returns to title")
    }

    // MARK: - Settings dismiss: the scrim closes settings, empty panel space does not

    /// The Settings screen `model` is showing, on a 480x270 canvas.
    private func settingsScreen(of model: GameModel) throws -> DisplayList {
        HUDLayout.settingsScreen(width: 480, height: 270, state: try XCTUnwrap(model.displayState))
    }

    /// The tag a press on empty panel space, below the tab's content, hits.
    private func emptyPanelSpaceTag(of model: GameModel) throws -> DisplayActionTag {
        let list = try settingsScreen(of: model)
        let panel = try XCTUnwrap(list.items.compactMap { item -> DisplayRect? in
            if case .hitRegion(let rect, let tag) = item, tag == .hudPanel { return rect }
            return nil
        }.first)
        return try XCTUnwrap(list.hitTest(x: panel.x + panel.width / 2, y: panel.y + panel.height - 10))
    }

    func testPressOnTheScrimClosesSettingsToTitle() throws {
        let model = makeModel()
        model.handleActionTag(.titleSettings)

        let tag = try XCTUnwrap(try settingsScreen(of: model).hitTest(x: 0, y: 0))
        XCTAssertEqual(tag, .settingsScrim)
        model.handleActionTag(tag)

        XCTAssertEqual(model.appScreen, .title)
    }

    func testPressOnTheScrimClosesSettingsToPause() throws {
        let model = makeModel()
        model.appScreen = .paused
        model.handleActionTag(.pauseSettings)

        let tag = try XCTUnwrap(try settingsScreen(of: model).hitTest(x: 0, y: 0))
        XCTAssertEqual(tag, .settingsScrim)
        model.handleActionTag(tag)

        XCTAssertEqual(model.appScreen, .paused)
    }

    func testHudPanelDispatchDoesNotCloseSettings() throws {
        let model = makeModel()
        model.handleActionTag(.titleSettings)
        XCTAssertEqual(model.appScreen, .settings)

        // .hudPanel is the panel background hit region; dispatching it should be a no-op
        let tag = try emptyPanelSpaceTag(of: model)
        XCTAssertEqual(tag, .hudPanel)
        model.handleActionTag(tag)

        XCTAssertEqual(model.appScreen, .settings, "Dispatching .hudPanel while settings is open must not close settings")
    }

    func testHudPanelDispatchDoesNotCloseSettings_PauseOrigin() throws {
        let model = makeModel()
        model.appScreen = .paused
        model.handleActionTag(.pauseSettings)
        XCTAssertEqual(model.appScreen, .settings)

        // .hudPanel is the panel background hit region; dispatching it should be a no-op
        let tag = try emptyPanelSpaceTag(of: model)
        XCTAssertEqual(tag, .hudPanel)
        model.handleActionTag(tag)

        XCTAssertEqual(model.appScreen, .settings, "Dispatching .hudPanel while settings is open (pause origin) must not close settings")
    }
}
