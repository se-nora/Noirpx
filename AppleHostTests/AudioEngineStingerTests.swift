import AVFoundation
import XCTest
@testable import Noirpx

/// Stingers on `AudioEngine` with the bundled catalog and files. `.skipped`
/// engines run no step timer, so every crossfade and duck step is driven here.
final class AudioEngineStingerTests: XCTestCase {

    private let death = "sting/death"
    private let newBest = "sting/new_best"
    private let titleA = MusicCue(key: "title/a", baseAsset: "music-title-a", layerAsset: nil)
    private let coal = MusicCue(key: "biome/coal/explore_a",
                                baseAsset: "music-coal-base", layerAsset: "music-coal-layer1")
    private let mine = MusicCue(key: "biome/mine/explore_a",
                                baseAsset: "music-mine-base", layerAsset: "music-mine-layer1")
    private let frozen = MusicCue(key: "biome/frozen/explore_a",
                                  baseAsset: "music-frozen-base", layerAsset: "music-frozen-layer1")

    // MARK: - Helpers

    private func makeEngine(router: AudioRouter = AudioRouter(storage: InMemoryAudioSettingsStorage()),
                            mode: AudioEngine.EngineStartMode = .skipped) -> AudioEngine {
        AudioEngine(router: router, engineStartMode: mode)
    }

    private func makeLoggedEngine(mode: AudioEngine.EngineStartMode = .skipped) -> (AudioEngine, LineCollector) {
        let engine = makeEngine(mode: mode)
        let lines = LineCollector()
        engine.setStingerLogSinkForTesting { lines.append($0) }
        return (engine, lines)
    }

    private func advance(_ engine: AudioEngine, steps: Int = 120) {
        for _ in 0..<steps { engine.advanceCrossfadeForTesting() }
    }

    private func settle(_ engine: AudioEngine, on cue: MusicCue) {
        engine.setMusicCue(cue)
        advance(engine)
    }

    // MARK: - Start, replace, end

    func testStingerRecordsOneStartAndLeavesTheMusicCueAlone() throws {
        let (engine, lines) = makeLoggedEngine()
        settle(engine, on: titleA)
        let keys = engine.musicCueKeysForTesting()
        let log = engine.musicChangeLogForTesting

        engine.playStinger(death)

        let state = try XCTUnwrap(engine.stingerStateForTesting())
        XCTAssertEqual(state.key, death)
        XCTAssertTrue(state.isPlaying)
        XCTAssertEqual(lines.all, ["stinger start \(death)"])
        XCTAssertTrue(engine.musicCueKeysForTesting() == keys, "no cue state is written")
        XCTAssertEqual(engine.musicChangeLogForTesting, log)
        XCTAssertNil(engine.crossfadeState().targetKey, "no crossfade starts")
        XCTAssertEqual(engine.openMusicFileCountForTesting, 2, "the track and the stinger")
    }

    func testSecondStingerReplacesTheFirst() {
        let (engine, lines) = makeLoggedEngine()
        let before = engine.openMusicFileCountForTesting

        engine.playStinger(death)
        engine.playStinger(newBest)
        engine.flushMusicForTesting()

        XCTAssertEqual(lines.all, ["stinger start \(death)", "stinger replace \(newBest)"])
        XCTAssertEqual(engine.stingerStateForTesting()?.key, newBest)
        XCTAssertEqual(engine.openMusicFileCountForTesting, before + 1)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, before + 1)
    }

    func testFinishedOrReplacedStingerClosesItsFile() {
        let (engine, lines) = makeLoggedEngine()
        settle(engine, on: titleA)
        let base = engine.openMusicFileCountForTesting

        engine.playStinger(death)
        XCTAssertEqual(engine.openMusicFileCountForTesting, base + 1)
        engine.finishStingerForTesting()
        XCTAssertEqual(engine.openMusicFileCountForTesting, base)
        XCTAssertNil(engine.stingerStateForTesting())
        XCTAssertEqual(lines.all.last, "stinger end \(death)")

        let logged = lines.all
        engine.finishStingerForTesting()
        XCTAssertEqual(lines.all, logged, "a second end changes nothing")
        XCTAssertEqual(engine.openMusicFileCountForTesting, base)

        engine.playStinger(death)
        engine.playStinger(newBest)
        XCTAssertEqual(engine.openMusicFileCountForTesting, base + 1, "a replace keeps the count")
        engine.finishStingerForTesting()
        XCTAssertEqual(engine.openMusicFileCountForTesting, base)
        XCTAssertEqual(lines.all, [
            "stinger start \(death)", "stinger end \(death)",
            "stinger start \(death)", "stinger replace \(newBest)", "stinger end \(newBest)",
        ])
    }

    // MARK: - Failures and modes

    func testUnknownStingerKeyLogsOneErrorPerKey() {
        let (engine, lines) = makeLoggedEngine()

        engine.playStinger("sting/nope")
        engine.playStinger("sting/nope")
        engine.playStinger("sting/other")
        engine.flushMusicForTesting()

        XCTAssertEqual(lines.all, ["stinger error sting/nope", "stinger error sting/other"])
        XCTAssertNil(engine.stingerStateForTesting())
        XCTAssertEqual(engine.openMusicFileCountForTesting, 0)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
    }

    func testDisabledEngineIgnoresStingers() {
        assertIgnoresStingers(mode: .disabled)
    }

    func testDeterministicEngineIgnoresStingers() {
        assertIgnoresStingers(mode: .deterministic)
    }

    private func assertIgnoresStingers(mode: AudioEngine.EngineStartMode,
                                       file: StaticString = #filePath, line: UInt = #line) {
        let (engine, lines) = makeLoggedEngine(mode: mode)

        engine.playStinger(death)
        engine.playStinger("sting/nope")
        engine.flushMusicForTesting()

        XCTAssertEqual(lines.all, [], file: file, line: line)
        XCTAssertNil(engine.stingerStateForTesting(), file: file, line: line)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 0, file: file, line: line)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 0, file: file, line: line)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting, file: file, line: line)
    }

    // MARK: - Cap

    func testStingerDuringCrossfadeEvictsOnlyTheOutgoingTrack() {
        let (engine, lines) = makeLoggedEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)
        advance(engine, steps: 30)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 4)
        let log = engine.musicChangeLogForTesting

        engine.playStinger(death)
        engine.flushMusicForTesting()

        XCTAssertEqual(lines.all, ["stinger start \(death)"])
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 4)
        XCTAssertNil(engine.musicLayerState(forKey: coal.key), "the outgoing track made room")
        XCTAssertNotNil(engine.musicLayerState(forKey: mine.key), "the crossfade target is spared")
        var keys = engine.musicCueKeysForTesting()
        XCTAssertEqual(keys.requested, mine.key)
        XCTAssertEqual(keys.crossfadeTarget, mine.key)
        XCTAssertEqual(keys.current, MusicCue.silenceKey, "dropping the current track resets it, as on the cue path")
        XCTAssertEqual(engine.musicChangeLogForTesting, log)

        advance(engine)
        keys = engine.musicCueKeysForTesting()
        XCTAssertEqual(keys.current, mine.key)
        XCTAssertNil(keys.crossfadeTarget)
        XCTAssertEqual(engine.musicChangeLogForTesting, log)

        engine.setMusicCue(frozen)
        XCTAssertLessThanOrEqual(engine.peakOpenMusicFileCountForTesting, 4)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3, "frozen and the stinger")
        XCTAssertEqual(engine.stingerStateForTesting()?.key, death, "the stinger is never dropped")
    }

    // MARK: - Graph and volume

    func testStingerPlayerFeedsTheMasterMixerNotTheMusicMixer() {
        let engine = makeEngine()
        engine.playStinger(death)
        XCTAssertNotNil(engine.stingerStateForTesting())

        let player = engine.stingerPlayerNodeForTesting
        let avEngine = engine.avEngine
        XCTAssertTrue(avEngine.attachedNodes.contains(player))
        let outputs = avEngine.outputConnectionPoints(for: player, outputBus: 0)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertTrue(outputs.first?.node === engine.masterMixerNode)
        XCTAssertFalse(outputs.contains { $0.node === engine.musicMixerNode })
    }

    func testStingerVolumeFollowsMusicVolumeAndMute() throws {
        let router = AudioRouter(storage: InMemoryAudioSettingsStorage())
        // Muted before the engine exists: no volume change reaches it.
        router.setMuted(true)
        let engine = makeEngine(router: router)

        engine.playStinger(death)
        XCTAssertEqual(try XCTUnwrap(engine.stingerStateForTesting()).volume, 0)

        router.setMuted(false)
        router.setMusicVolume(0.3)
        engine.flushMusicForTesting()
        let expected = router.effectiveVolume(for: .ambientBed)
        XCTAssertGreaterThan(expected, 0)
        XCTAssertEqual(try XCTUnwrap(engine.stingerStateForTesting()).volume, expected, accuracy: 0.001)

        router.setMuted(true)
        engine.flushMusicForTesting()
        XCTAssertEqual(try XCTUnwrap(engine.stingerStateForTesting()).volume, 0)
    }

    // MARK: - Duck hold

    func testStingerHoldsTheMusicDuckUntilItEnds() {
        let engine = makeEngine()
        engine.playStinger(death)

        engine.advanceBusDuckerForTesting(steps: 200)
        XCTAssertEqual(engine.busDuckGainForTesting(.music), 0.2, accuracy: 0.0001)
        XCTAssertEqual(engine.busDuckGainForTesting(.ambient), 1)
        XCTAssertEqual(engine.busDuckGainForTesting(.voice), 1)
        XCTAssertFalse(engine.isBusDuckerAtRestForTesting)

        engine.finishStingerForTesting()
        engine.advanceBusDuckerForTesting(steps: 60)
        XCTAssertEqual(engine.busDuckGainForTesting(.music), 1)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
    }

    // MARK: - Interruption

    func testInterruptedEngineOpensNothingAndHoldsNothing() {
        let (engine, lines) = makeLoggedEngine()
        let peak = engine.peakOpenMusicFileCountForTesting
        engine.simulateInterruptionForTesting(began: true)

        engine.playStinger(death)
        engine.playStinger(death)
        engine.flushMusicForTesting()

        XCTAssertEqual(lines.all, ["stinger unavailable \(death)", "stinger unavailable \(death)"])
        XCTAssertNil(engine.stingerStateForTesting())
        XCTAssertEqual(engine.openMusicFileCountForTesting, 0)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, peak)
    }

    func testInterruptionClosesThePlayingStingerAndRestartDoesNotReopenIt() throws {
        let (engine, lines) = makeLoggedEngine()
        engine.playStinger(death)
        XCTAssertNotNil(engine.stingerStateForTesting())
        let open = engine.openMusicFileCountForTesting
        engine.advanceBusDuckerForTesting(steps: 10)
        XCTAssertEqual(engine.busDuckGainForTesting(.music), 0.2, accuracy: 0.0001)
        let restarts = engine.engineRestartCountsForTesting.attempts

        engine.simulateInterruptionForTesting(began: true)
        XCTAssertNil(engine.stingerStateForTesting())
        XCTAssertEqual(engine.openMusicFileCountForTesting, open - 1)
        engine.advanceBusDuckerForTesting(steps: 60)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting, "the hold ended with the stinger")

        engine.simulateInterruptionForTesting(began: false)
        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, restarts + 1)
        XCTAssertNil(engine.stingerStateForTesting(), "a stinger is never resumed")
        XCTAssertEqual(engine.openMusicFileCountForTesting, open - 1)

        engine.playStinger(death)
        let state = try XCTUnwrap(engine.stingerStateForTesting())
        XCTAssertEqual(state.key, death)
        XCTAssertTrue(state.isPlaying)
        XCTAssertEqual(lines.all, ["stinger start \(death)", "stinger start \(death)"])
    }

    // MARK: - Engine restart

    /// A real engine with a stinger playing; skips without an output device.
    private func makePlayingRealEngine() throws -> (AudioEngine, LineCollector) {
        let (engine, lines) = makeLoggedEngine(mode: .real)
        engine.waitForPreloadForTesting()
        engine.playStinger(death)
        engine.flushMusicForTesting()
        try XCTSkipUnless(engine.isEngineRunningForTesting && engine.stingerStateForTesting() != nil,
                          "no audio output device")
        engine.advanceBusDuckerForTesting(steps: 10)
        XCTAssertEqual(engine.busDuckGainForTesting(.music), 0.2, accuracy: 0.0001)
        return (engine, lines)
    }

    private func assertStingerClosedAndPlaysAgain(_ engine: AudioEngine, _ lines: LineCollector,
                                                  open: Int, file: StaticString = #filePath,
                                                  line: UInt = #line) throws {
        XCTAssertNil(engine.stingerStateForTesting(), file: file, line: line)
        XCTAssertEqual(engine.openMusicFileCountForTesting, open - 1, file: file, line: line)
        engine.advanceBusDuckerForTesting(steps: 60)
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting, "the hold ended with the stinger", file: file, line: line)

        engine.playStinger(death)
        engine.flushMusicForTesting()
        let state = try XCTUnwrap(engine.stingerStateForTesting(), file: file, line: line)
        XCTAssertEqual(state.key, death, file: file, line: line)
        XCTAssertEqual(lines.all.last, "stinger start \(death)", file: file, line: line)
        engine.advanceBusDuckerForTesting(steps: 10)
        XCTAssertEqual(engine.busDuckGainForTesting(.music), 0.2, accuracy: 0.0001, file: file, line: line)
    }

    func testEngineRestartClosesThePlayingStingerAndEndsTheHold() throws {
        let (engine, lines) = try makePlayingRealEngine()
        let open = engine.openMusicFileCountForTesting

        engine.audioQueue.sync { engine.avEngine.stop() }
        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()

        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, 1)
        try assertStingerClosedAndPlaysAgain(engine, lines, open: open)
    }

    func testReplayAfterFailedRestartDiscardsThePlayingStingerAndEndsTheHold() throws {
        let (engine, lines) = try makePlayingRealEngine()
        let open = engine.openMusicFileCountForTesting

        // The failed restart leaves the stinger as it was; the restart that
        // ends the failure replays from silence and drops it.
        engine.failNextEngineStartsForTesting(1)
        engine.audioQueue.sync { engine.avEngine.stop() }
        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()
        XCTAssertEqual(engine.engineRestartCountsForTesting.failures, 1)

        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()

        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, 2)
        XCTAssertEqual(engine.engineRestartCountsForTesting.failures, 1)
        try assertStingerClosedAndPlaysAgain(engine, lines, open: open)
    }
}

private final class LineCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    func append(_ line: String) { lock.withLock { lines.append(line) } }
}
