import AVFoundation
import XCTest
@testable import Noirpx

/// The ambience bed on `.skipped` engines with the bundled catalog and files.
final class AmbienceBedTests: XCTestCase {

    private let catalog = SoundCatalog.load(from: .main)

    // MARK: - Bundled beds

    func testEveryBiomeHasABedThatFitsItsFile() throws {
        XCTAssertEqual(MusicDirector.biomeSlugs.count, 8)
        let loader = AudioAssetLoader()
        for (biome, slug) in MusicDirector.biomeSlugs {
            let bed = try XCTUnwrap(catalog.beds["ambientBed-\(slug)"], biome)
            let url = try XCTUnwrap(loader.url(forResource: bed.resource), bed.resource)
            let file = try AVAudioFile(forReading: url)
            XCTAssertLessThanOrEqual(bed.region.startFrame + AVAudioFramePosition(bed.region.frameCount),
                                     file.length, bed.resource)
        }
    }

    // MARK: - Playback

    func testTwoRealBedsSwitch() throws {
        let engine = makeEngine()
        let lines = LineCollector()
        engine.setBedLogSinkForTesting { lines.append($0) }

        for slug in ["surface", "mine"] {
            engine.setAmbienceBed(slug)
            let bed = try XCTUnwrap(catalog.beds["ambientBed-\(slug)"])
            let state = engine.ambienceBedStateForTesting
            XCTAssertEqual(state.key, "ambientBed-\(slug)")
            XCTAssertEqual(state.scheduledSegments, 2, "two queued segments of the new stream")
            XCTAssertEqual(engine.ambienceBedRegionForTesting, bed.region)
            let url = try XCTUnwrap(AudioAssetLoader().url(forResource: bed.resource))
            XCTAssertLessThan(AVAudioFramePosition(bed.region.frameCount),
                              try AVAudioFile(forReading: url).length, "the loop is not the whole file")
        }
        engine.setAmbienceBed("mine")
        XCTAssertEqual(engine.ambienceBedStateForTesting.scheduledSegments, 2, "the same bed plays on")

        engine.setAmbienceBed(nil)
        engine.setAmbienceBed(nil)
        XCTAssertNil(engine.ambienceBedStateForTesting.key)
        XCTAssertNil(engine.ambienceBedRegionForTesting)
        XCTAssertEqual(lines.all, [
            "bed start ambientBed-surface", "bed switch ambientBed-mine", "bed stop ambientBed-mine",
        ])
    }

    func testUnknownBiomeStopsTheBedAndStaysSilent() {
        let engine = makeEngine()
        engine.setAmbienceBed("surface")
        engine.setAmbienceBed("no_such_biome")
        XCTAssertNil(engine.ambienceBedStateForTesting.key)
        XCTAssertNil(engine.ambienceBedRegionForTesting)
    }

    func testVolumeIsMasterTimesMusicTimesGainAndFollowsTheRouter() throws {
        let gain = try XCTUnwrap(catalog.beds["ambientBed-surface"]?.gain)
        let engine = makeEngine()
        engine.router.setMasterVolume(0.5)
        engine.router.setMusicVolume(0.8)
        engine.router.setAmbientVolume(0.1)
        engine.setAmbienceBed("surface")
        XCTAssertEqual(engine.ambienceBedStateForTesting.volume, 0.4 * gain, accuracy: 0.001)

        engine.router.setMusicVolume(0.6)
        XCTAssertEqual(engine.ambienceBedStateForTesting.volume, 0.3 * gain, accuracy: 0.001)
        engine.router.setMasterVolume(1)
        XCTAssertEqual(engine.ambienceBedStateForTesting.volume, 0.6 * gain, accuracy: 0.001)
        engine.router.setMuted(true)
        XCTAssertEqual(engine.ambienceBedStateForTesting.volume, 0)
        engine.setAmbienceBed("mine")
        XCTAssertEqual(engine.ambienceBedStateForTesting.volume, 0, "a new bed starts muted")
        engine.router.setMuted(false)
        let mineGain = try XCTUnwrap(catalog.beds["ambientBed-mine"]?.gain)
        XCTAssertEqual(engine.ambienceBedStateForTesting.volume, 0.6 * mineGain, accuracy: 0.001)
    }

    // MARK: - Interruption

    func testInterruptionRestartsTheLoop() throws {
        let gain = try XCTUnwrap(catalog.beds["ambientBed-surface"]?.gain)
        let engine = makeEngine()
        engine.router.setMusicVolume(0.5)
        engine.setAmbienceBed("surface")
        XCTAssertEqual(engine.ambienceBedStateForTesting.scheduledSegments, 2)

        engine.simulateInterruptionForTesting(began: true)
        engine.simulateInterruptionForTesting(began: false)

        let state = engine.ambienceBedStateForTesting
        XCTAssertEqual(state.scheduledSegments, 4)
        XCTAssertEqual(state.volume, 0.5 * gain, accuracy: 0.001)
    }

    /// The engine has not started yet when the bed is chosen.
    func testBedChosenDuringAnInterruptionStartsWhenItEnds() {
        let engine = makeEngine()
        engine.simulateInterruptionForTesting(began: true)
        engine.setAmbienceBed("surface")
        XCTAssertEqual(engine.ambienceBedStateForTesting.scheduledSegments, 0)
        XCTAssertFalse(engine.isEngineRunningForTesting)

        engine.simulateInterruptionForTesting(began: false)
        XCTAssertEqual(engine.ambienceBedStateForTesting.scheduledSegments, 2)
    }

    // MARK: - Modes without output

    func testDeterministicEngineRecordsTheBedAndRendersNothing() {
        let engine = makeEngine(mode: .deterministic)
        engine.setAmbienceBed("surface")
        XCTAssertEqual(engine.ambienceBedStateForTesting.key, "ambientBed-surface")
        XCTAssertEqual(engine.ambienceBedStateForTesting.scheduledSegments, 0)
        XCTAssertEqual(engine.renderDeterministicBuffer()?.frameLength, 0)
    }

    func testDisabledEngineHasNoBed() {
        let engine = makeEngine(mode: .disabled)
        engine.setAmbienceBed("surface")
        XCTAssertNil(engine.ambienceBedStateForTesting.key)
    }

    // MARK: - Helpers

    private func makeEngine(mode: AudioEngine.EngineStartMode = .skipped) -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: mode)
    }
}

/// Thread-safe collector for bed transition lines.
private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func append(_ line: String) { lock.withLock { lines.append(line) } }
}
