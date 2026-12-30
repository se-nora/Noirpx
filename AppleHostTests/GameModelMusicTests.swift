import GamePersistence
import SimulationCore
import XCTest
@testable import Noirpx

/// The music `GameModel` asks of a `.skipped` engine, which runs no crossfade
/// timer, so every step is driven by the test.
@MainActor
final class GameModelMusicTests: XCTestCase {

    private static let title = "title/main_theme"
    private static let loading = "loading/descent_hum"
    /// Level-1 variants differ between these seeds, so a frame of one run is
    /// visible in the other's log. One of the two is the day's seed.
    private static let alternateSeed = firstSeed(alternateOnLevel1: true)
    private static let primarySeed = firstSeed(alternateOnLevel1: false)

    private static func firstSeed(alternateOnLevel1: Bool) -> UInt64 {
        var seed = DailyWorld.seed
        while MusicVariant.usesAlternate(seed: seed, level: 1) != alternateOnLevel1 { seed &+= 1 }
        return seed
    }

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

    private func makeModel(settings: InMemorySettingsStorage = InMemorySettingsStorage(),
                           audio: InMemoryAudioSettingsStorage = InMemoryAudioSettingsStorage(),
                           startsSimulationThread: Bool = false) -> (model: GameModel, engine: AudioEngine) {
        let engine = AudioEngine(router: AudioRouter(storage: audio), engineStartMode: .skipped)
        let model = GameModel(settingsStorage: settings, audioEngine: engine,
                              startsSimulationThread: startsSimulationThread)
        return (model, engine)
    }

    private func log(_ engine: AudioEngine) -> [String] {
        engine.flushMusicForTesting()
        return engine.musicChangeLogForTesting
    }

    private func baseVolume(_ engine: AudioEngine, _ key: String) -> Float? {
        engine.flushMusicForTesting()
        return engine.musicLayerState(forKey: key)?.first?.volume
    }

    private func input(seed: UInt64, level: Int, inSanctuary: Bool = false) -> MusicBundleInput {
        MusicBundleInput(seed: seed, level: level,
                         biomeName: CaveBiomeRoster.biomeName(forLevel: level),
                         inSanctuary: inSanctuary, isStreamed: false)
    }

    /// The newest cue is `key`, at the start of a 120-step crossfade that this runs.
    private func assertCrossfades(_ engine: AudioEngine, to key: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(log(engine).last, key, file: file, line: line)
        XCTAssertEqual(engine.crossfadeState().targetKey, key, file: file, line: line)
        XCTAssertEqual(engine.crossfadeState().step, 0, file: file, line: line)
        for _ in 0..<119 { engine.advanceCrossfadeForTesting() }
        XCTAssertEqual(engine.crossfadeState().targetKey, key, file: file, line: line)
        engine.advanceCrossfadeForTesting()
        XCTAssertNil(engine.crossfadeState().targetKey, file: file, line: line)
    }

    /// Pumps `update(at:)` and the main run loop until the loading screen is
    /// dismissed. Only the loading track may play while it is up.
    private func pumpUntilLoaded(_ model: GameModel, _ engine: AudioEngine, timeout: TimeInterval = hostTestHangLimit) {
        let deadline = Date().addingTimeInterval(timeout)
        while model.loadingProgress != nil, Date() < deadline {
            model.update(at: ProcessInfo.processInfo.systemUptime)
            if model.loadingProgress != nil {
                XCTAssertEqual(log(engine).last, Self.loading)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertNil(model.loadingProgress, "Loading screen never dismissed")
    }

    // MARK: - Launch

    func testTitleCueLoggedAtInit() {
        let (model, engine) = makeModel()
        XCTAssertEqual(model.appScreen, .title)
        XCTAssertEqual(log(engine), [Self.title])
    }

    func testTitleTrackAlternatesBetweenLaunches() {
        let settings = InMemorySettingsStorage()
        let launches = (0..<3).map { _ in log(makeModel(settings: settings).engine) }
        XCTAssertEqual(launches, [[Self.title], ["title/nocturne"], [Self.title]])
    }

    /// The app these tests run inside builds its window's model silent and
    /// leaving the stored title track alone, see `HostView`.
    func testHostedAppIsRecognisedAsXCTestHost() {
        XCTAssertTrue(HostView.isXCTestHost)

        let settings = InMemorySettingsStorage()
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .disabled)
        _ = GameModel(settingsStorage: settings, audioEngine: engine,
                      startsSimulationThread: false, advancesTitleTrack: false)
        XCTAssertEqual(settings.integer(forKey: "music.titleTrackIndex"), 0)
        XCTAssertEqual(log(engine), [])
    }

    func testPersistedMusicVolumeAtLaunch() throws {
        for (isMuted, expected) in [(false, Float(0.2)), (true, Float(0))] {
            let audio = InMemoryAudioSettingsStorage()
            let previousLaunch = AudioRouter(storage: audio)
            previousLaunch.setMusicVolume(0.2)
            previousLaunch.setMuted(isMuted)

            let (model, engine) = makeModel(audio: audio)
            XCTAssertEqual(log(engine), [Self.title])
            for _ in 0..<120 { engine.advanceCrossfadeForTesting() }

            let volume = try XCTUnwrap(baseVolume(engine, Self.title))
            XCTAssertEqual(volume, expected, accuracy: 0.001, "muted: \(isMuted)")
            XCTAssertEqual(model.isMuted, isMuted)
        }
    }

    func testMusicVolumeSettingChangesLiveVolume() throws {
        let (model, engine) = makeModel()
        assertCrossfades(engine, to: Self.title)
        model.openSettings()

        model.musicVolume = 0.3
        XCTAssertEqual(try XCTUnwrap(baseVolume(engine, Self.title)), 0.3, accuracy: 0.001)

        model.isMuted = true
        XCTAssertEqual(try XCTUnwrap(baseVolume(engine, Self.title)), 0, accuracy: 0.001)
    }

    // MARK: - Screens and run frames

    func testSanctuaryEntryAndExitCrossfade() {
        let seed: UInt64 = DailyWorld.seed
        func explore(_ slug: String, level: Int) -> String {
            "biome/\(slug)/explore_" + (MusicVariant.usesAlternate(seed: seed, level: level) ? "b" : "a")
        }
        let surface = explore("surface", level: 1)
        let mine = explore("mine", level: 2)
        let (model, engine) = makeModel()
        assertCrossfades(engine, to: Self.title)

        model.startTitleRun(seed: seed)
        assertCrossfades(engine, to: Self.loading)

        model.acceptRunFrameForTesting(input(seed: seed, level: 1))
        XCTAssertNil(model.loadingProgress)
        assertCrossfades(engine, to: surface)

        model.acceptRunFrameForTesting(input(seed: seed, level: 1, inSanctuary: true))
        assertCrossfades(engine, to: "sanctuary/hearth")

        model.acceptRunFrameForTesting(input(seed: seed, level: 2))
        assertCrossfades(engine, to: mine)

        XCTAssertEqual(log(engine), [Self.title, Self.loading, surface, "sanctuary/hearth", mine])
    }

    func testPauseResumeKeepsCue() {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: Self.primarySeed)
        model.acceptRunFrameForTesting(input(seed: Self.primarySeed, level: 1))
        let expected = [Self.title, Self.loading, "biome/surface/explore_a"]
        XCTAssertEqual(log(engine), expected)

        model.pause()
        XCTAssertEqual(log(engine), expected)
        model.openSettings()
        XCTAssertEqual(log(engine), expected)
        model.closeSettings()
        XCTAssertEqual(log(engine), expected)
        model.resume()
        XCTAssertEqual(log(engine), expected)
    }

    func testSandboxVisitsAlternateTracks() {
        let (model, engine) = makeModel()
        assertCrossfades(engine, to: Self.title)

        model.openSandboxList()
        assertCrossfades(engine, to: "sandbox/workshop_a")
        model.startSandbox(index: 0)
        XCTAssertEqual(model.appScreen, .sandbox)
        XCTAssertNotNil(model.loadingProgress)
        XCTAssertEqual(log(engine), [Self.title, "sandbox/workshop_a"])

        model.handleActionTag(.sandboxToTitle)
        assertCrossfades(engine, to: Self.title)
        model.openSandboxList()
        assertCrossfades(engine, to: "sandbox/workshop_b")
    }

    // MARK: - Ambience bed

    func testBedFollowsTheBiomeAndStopsOutsideARun() {
        let seed: UInt64 = DailyWorld.seed
        let (model, engine) = makeModel()
        func bedKey() -> String? { engine.ambienceBedStateForTesting.key }
        XCTAssertNil(bedKey(), "title")

        model.startTitleRun(seed: seed)
        XCTAssertNil(bedKey(), "loading")
        model.acceptRunFrameForTesting(input(seed: seed, level: 1))
        XCTAssertEqual(bedKey(), "ambientBed-surface")
        model.pause()
        model.openSettings()
        XCTAssertEqual(bedKey(), "ambientBed-surface", "settings over a pause")
        model.closeSettings()
        model.resume()

        model.acceptRunFrameForTesting(input(seed: seed, level: 2))
        XCTAssertEqual(bedKey(), "ambientBed-mine")
        model.acceptRunFrameForTesting(input(seed: seed, level: 2, inSanctuary: true))
        XCTAssertNil(bedKey(), "sanctuary")

        model.acceptRunFrameForTesting(input(seed: seed, level: 3))
        XCTAssertEqual(bedKey(), "ambientBed-coal")
        model.returnToTitle()
        XCTAssertNil(bedKey(), "title after a run")

        model.startTitleRun(seed: seed)
        model.acceptRunFrameForTesting(input(seed: seed, level: 1))
        XCTAssertEqual(bedKey(), "ambientBed-surface")
        model.appScreen = .died
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(bedKey(), "death screen")
    }

    // MARK: - Frames from the worker

    func testNewRunFromTitleIgnoresOldBundle() {
        let (model, engine) = makeModel(startsSimulationThread: true)
        model.startTitleRun(seed: Self.alternateSeed)
        pumpUntilLoaded(model, engine)
        XCTAssertEqual(log(engine), [Self.title, Self.loading, "biome/surface/explore_b"])

        model.returnToTitle()
        XCTAssertEqual(log(engine).last, Self.title)
        let count = log(engine).count

        model.newRun(seed: Self.primarySeed)
        pumpUntilLoaded(model, engine)
        XCTAssertEqual(Array(log(engine).dropFirst(count)), [Self.loading, "biome/surface/explore_a"])
    }

    /// A load shows no loading screen, and the front buffer holds the previous
    /// run's frame until the worker applies it: the title track stays until a
    /// frame of the loaded run is accepted.
    func testLoadFromTitleIgnoresOldBundle() async throws {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: Self.primarySeed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(model.loadingProgress)

        let saved = expectation(description: "save completed")
        model.onRunRequestSettled = { if $0 == .saveCompleted { saved.fulfill() } }
        model.saveRun(slot: 1)
        model.simulationWorker.pump(steps: 0)
        await fulfillment(of: [saved], timeout: hostTestHangLimit)
        model.returnToTitle()

        model.startTitleRun(seed: Self.alternateSeed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(log(engine).last, "biome/surface/explore_b")
        model.returnToTitle()
        XCTAssertEqual(log(engine).last, Self.title)
        let count = log(engine).count

        let loaded = expectation(description: "load completed")
        model.onRunRequestSettled = { if $0 == .loadCompleted { loaded.fulfill() } }
        try model.loadRun(slot: 1)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.currentBundle?.seed, Self.alternateSeed, "the old run's frame is still published")
        XCTAssertEqual(Array(log(engine).dropFirst(count)), [])

        model.simulationWorker.pump(steps: 0)
        await fulfillment(of: [loaded], timeout: hostTestHangLimit)
        model.onRunRequestSettled = nil
        XCTAssertEqual(model.appScreen, .playing)
        XCTAssertEqual(Array(log(engine).dropFirst(count)), [])

        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertEqual(model.currentBundle?.seed, Self.primarySeed)
        XCTAssertEqual(Array(log(engine).dropFirst(count)), ["biome/surface/explore_a"])
    }

    /// The restarted run has the dead run's seed and level, so its cue cannot
    /// tell their frames apart: the worker is pumped by hand to hold the dead
    /// run's frame in the front buffer across an `update(at:)`.
    func testRestartFromDeathIgnoresOldBundle() {
        let (model, engine) = makeModel()
        model.startTitleRun(seed: Self.alternateSeed)
        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(model.loadingProgress)

        model.appScreen = .died
        model.update(at: ProcessInfo.processInfo.systemUptime)
        assertCrossfades(engine, to: "run_summary/aftermath")
        let count = log(engine).count

        model.restart()
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNotNil(model.loadingProgress, "The dead run's frame ended the restart's loading screen")
        XCTAssertEqual(Array(log(engine).dropFirst(count)), [Self.loading])

        model.simulationWorker.pump(steps: 0)
        model.update(at: ProcessInfo.processInfo.systemUptime)
        XCTAssertNil(model.loadingProgress)
        XCTAssertEqual(Array(log(engine).dropFirst(count)), [Self.loading, "biome/surface/explore_b"])

        model.returnToTitle()
        XCTAssertEqual(log(engine).last, Self.title)
    }
}
