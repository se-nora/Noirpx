import AVFoundation
import XCTest
@testable import SimulationCore
@testable import Noirpx

/// Serves no decoded buffers and only the music URLs it is given, recording
/// every name asked of the full-decode path.
private final class StubMusicLoader: AudioAssetLoading, @unchecked Sendable {
    private let urls: [String: URL]
    private let lock = NSLock()
    private var names: [String] = []

    init(urls: [String: URL] = [:]) {
        self.urls = urls
    }

    var loadedNames: [String] { lock.withLock { names } }

    func load(named name: String) -> AVAudioPCMBuffer? {
        lock.withLock { names.append(name) }
        return nil
    }

    func url(forResource relativePath: String) -> URL? { urls[(relativePath as NSString).deletingPathExtension] }
}

/// Music cues on `AudioEngine`. `.skipped` engines run no crossfade timer, so
/// every step here is driven by the test.
final class AudioEngineMusicLayersTests: XCTestCase {

    private let titleA = MusicCue(key: "title/a", baseAsset: "music-title-a", layerAsset: nil)
    private let titleB = MusicCue(key: "title/b", baseAsset: "music-title-b", layerAsset: nil)
    private let loading = MusicCue(key: "loading", baseAsset: "music-loading", layerAsset: nil)
    private let coal = MusicCue(key: "biome/coal/explore_a",
                                baseAsset: "music-coal-base", layerAsset: "music-coal-layer1")
    private let mine = MusicCue(key: "biome/mine/explore_a",
                                baseAsset: "music-mine-base", layerAsset: "music-mine-layer1")
    private let frozen = MusicCue(key: "biome/frozen/explore_a",
                                  baseAsset: "music-frozen-base", layerAsset: "music-frozen-layer1")

    // MARK: - Helpers

    private func makeEngine(storage: InMemoryAudioSettingsStorage = InMemoryAudioSettingsStorage(),
                            mode: AudioEngine.EngineStartMode = .skipped,
                            loader: AudioAssetLoading = AudioAssetLoader()) -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: storage), engineStartMode: mode, assetLoader: loader)
    }

    private func advance(_ engine: AudioEngine, steps: Int = 120) {
        for _ in 0..<steps { engine.advanceCrossfadeForTesting() }
    }

    /// Sets `cue` and runs its crossfade to completion.
    private func settle(_ engine: AudioEngine, on cue: MusicCue) {
        engine.setMusicCue(cue)
        advance(engine)
    }

    private func baseVolume(_ engine: AudioEngine, _ cue: MusicCue) -> Float? {
        engine.musicLayerState(forKey: cue.key)?.first?.volume
    }

    private func isBasePlaying(_ engine: AudioEngine, _ cue: MusicCue) -> Bool? {
        engine.musicLayerState(forKey: cue.key)?.first?.isPlaying
    }

    // MARK: - Layers, gains and volume

    func testFirstCueFadesInBothLayersFromOneStartTime() throws {
        let engine = makeEngine()
        engine.router.setMusicVolume(0.8)
        engine.setMusicCue(coal)

        var state = try XCTUnwrap(engine.musicLayerState(forKey: coal.key))
        XCTAssertEqual(state.map(\.layer), [0, 1])
        XCTAssertEqual(state.map(\.volume), [0, 0])
        XCTAssertEqual(state.map(\.isPlaying), [true, true])
        let times = engine.musicStartTimesForTesting(key: coal.key)
        XCTAssertEqual(times.count, 2)
        XCTAssertEqual(times.first, times.last, "base and layer1 start at one host time")
        XCTAssertEqual(engine.openMusicFileCountForTesting, 2)

        advance(engine)
        state = try XCTUnwrap(engine.musicLayerState(forKey: coal.key))
        XCTAssertEqual(state[0].volume, 0.8, accuracy: 0.001)
        XCTAssertEqual(state[1].volume, 0, "layer1 stays silent")
        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertEqual(engine.musicChangeLogForTesting, [coal.key])
    }

    func testCrossfadeCurve() {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)

        var previousOutgoing: Float = 1
        var previousIncoming: Float = 0
        for step in 1...119 {
            engine.advanceCrossfadeForTesting()
            let state = engine.crossfadeState()
            XCTAssertEqual(state.step, step)
            let power = state.outgoingGain * state.outgoingGain + state.incomingGain * state.incomingGain
            XCTAssertEqual(power, 1, accuracy: 0.001, "step \(step)")
            XCTAssertLessThanOrEqual(state.outgoingGain, previousOutgoing + 0.001, "step \(step)")
            XCTAssertGreaterThanOrEqual(state.incomingGain, previousIncoming - 0.001, "step \(step)")
            previousOutgoing = state.outgoingGain
            previousIncoming = state.incomingGain
        }

        engine.advanceCrossfadeForTesting()
        let state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0)
        XCTAssertNil(state.targetKey)
        XCTAssertEqual(state.outgoingGain, 1, accuracy: 0.001)
        XCTAssertEqual(state.incomingGain, 0)
        XCTAssertEqual(baseVolume(engine, mine) ?? 0, 1, accuracy: 0.001)
        XCTAssertNil(engine.musicLayerState(forKey: coal.key))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 2)
    }

    func testVolumeAndMuteRetuneCurrentMusicAtOnce() {
        let engine = makeEngine()
        settle(engine, on: titleA)
        let log = engine.musicChangeLogForTesting

        engine.router.setMusicVolume(0.3)
        engine.flushMusicForTesting()
        XCTAssertEqual(baseVolume(engine, titleA) ?? 0, 0.3, accuracy: 0.001)
        engine.router.setMuted(true)
        XCTAssertEqual(baseVolume(engine, titleA), 0)
        engine.router.setMuted(false)
        XCTAssertEqual(baseVolume(engine, titleA) ?? 0, 0.3, accuracy: 0.001)
        engine.router.setMasterVolume(0.5)
        XCTAssertEqual(baseVolume(engine, titleA) ?? 0, 0.15, accuracy: 0.001)

        XCTAssertEqual(engine.musicChangeLogForTesting, log, "a volume change is not a track change")
    }

    func testPersistedVolumeAppliesToTheFirstCue() {
        let quiet = InMemoryAudioSettingsStorage()
        quiet.set(Float(0.2), forKey: "noirpx.audio.musicVolume")
        let muted = InMemoryAudioSettingsStorage()
        muted.set(true, forKey: "noirpx.audio.muted")

        for (storage, expected) in [(quiet, Float(0.2)), (muted, Float(0))] {
            let engine = makeEngine(storage: storage)
            settle(engine, on: titleA)
            XCTAssertEqual(engine.router.effectiveVolume(for: .ambientBed), expected, accuracy: 0.001)
            XCTAssertEqual(baseVolume(engine, titleA) ?? -1, expected, accuracy: 0.001)
        }
    }

    func testSameCueSequenceGivesSameGains() {
        let cues = [coal, mine, .silence, frozen, coal]
        func run() -> (log: [String], volumes: [Float]) {
            let engine = makeEngine()
            var volumes: [Float] = []
            for cue in cues {
                engine.setMusicCue(cue)
                for _ in 0..<50 {
                    engine.advanceCrossfadeForTesting()
                    volumes += [coal, mine, frozen].map { baseVolume(engine, $0) ?? -1 }
                }
            }
            return (engine.musicChangeLogForTesting, volumes)
        }

        let first = run(), second = run()
        XCTAssertEqual(first.log, cues.map(\.key))
        XCTAssertEqual(second.log, first.log)
        XCTAssertEqual(second.volumes, first.volumes)
    }

    // MARK: - Cue changes

    func testRepeatedCueIsLoggedOnce() {
        let engine = makeEngine()
        engine.setMusicCue(titleA)
        engine.setMusicCue(titleA)
        advance(engine, steps: 10)
        engine.setMusicCue(titleA)
        XCTAssertEqual(engine.crossfadeState().step, 10, "the running fade is left alone")
        advance(engine)
        engine.setMusicCue(titleA)

        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertEqual(engine.musicChangeLogForTesting, [titleA.key])
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 1)
    }

    func testReturnToTheOutgoingCueFadesBackWithoutReopening() throws {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)
        advance(engine, steps: 10)
        let times = engine.musicStartTimesForTesting(key: coal.key)
        let captured = try XCTUnwrap(baseVolume(engine, coal))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 4)

        engine.setMusicCue(coal)
        XCTAssertEqual(engine.crossfadeState().targetKey, coal.key)
        XCTAssertEqual(engine.crossfadeState().step, 0)
        XCTAssertEqual(baseVolume(engine, coal) ?? 0, captured, accuracy: 0.001)
        XCTAssertEqual(engine.musicStartTimesForTesting(key: coal.key), times, "streams are not restarted")
        engine.advanceCrossfadeForTesting()
        XCTAssertGreaterThan(baseVolume(engine, coal) ?? 0, captured)

        advance(engine, steps: 119)
        XCTAssertEqual(baseVolume(engine, coal) ?? 0, 1, accuracy: 0.001)
        XCTAssertNil(engine.musicLayerState(forKey: mine.key))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 2)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 4)
        XCTAssertEqual(engine.musicChangeLogForTesting, [coal.key, mine.key, coal.key])
    }

    func testReturnToALiveCueReusesItsStreams() {
        let engine = makeEngine()
        settle(engine, on: titleA)
        engine.setMusicCue(titleB)
        advance(engine, steps: 10)
        engine.setMusicCue(loading)
        advance(engine, steps: 10)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)

        engine.setMusicCue(titleB)
        XCTAssertEqual(engine.crossfadeState().targetKey, titleB.key)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)
        advance(engine)

        XCTAssertEqual(baseVolume(engine, titleB) ?? 0, 1, accuracy: 0.001)
        XCTAssertNil(engine.musicLayerState(forKey: titleA.key))
        XCTAssertNil(engine.musicLayerState(forKey: loading.key))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 1)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 3)
    }

    func testSilenceFadesOutAndTheNextCueFadesIn() {
        let engine = makeEngine()
        settle(engine, on: titleA)

        engine.setMusicCue(.silence)
        advance(engine, steps: 119)
        XCTAssertEqual(engine.crossfadeState().targetKey, MusicCue.silenceKey)
        engine.advanceCrossfadeForTesting()
        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 0)

        engine.setMusicCue(titleB)
        advance(engine, steps: 119)
        XCTAssertEqual(engine.crossfadeState().targetKey, titleB.key)
        engine.advanceCrossfadeForTesting()
        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertEqual(baseVolume(engine, titleB) ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(engine.musicChangeLogForTesting, [titleA.key, MusicCue.silenceKey, titleB.key])
    }

    /// An interrupt, including a return to a cue still fading out, leaves every
    /// audible volume where it was and keeps the crossfade equal-power.
    func testInterruptedCrossfadeKeepsVolumesContinuous() {
        let engine = makeEngine()
        let cues = [titleA, titleB, loading]
        func volumes() -> [Float] { cues.map { baseVolume(engine, $0) ?? 0 } }
        settle(engine, on: titleA)

        for cue in [titleB, loading, titleB, titleA] {
            let before = volumes()
            engine.setMusicCue(cue)
            for (target, (old, new)) in zip(cues, zip(before, volumes())) {
                XCTAssertEqual(new, old, accuracy: 0.001, "\(target.key) jumps on entering \(cue.key)")
            }
            for _ in 1...90 {
                engine.advanceCrossfadeForTesting()
                let power = volumes().reduce(0) { $0 + $1 * $1 }
                XCTAssertEqual(power, 1, accuracy: 0.001, "equal power after entering \(cue.key)")
            }
        }

        advance(engine, steps: 30)
        XCTAssertEqual(baseVolume(engine, titleA) ?? 0, 1, accuracy: 0.001)
        XCTAssertNil(engine.musicLayerState(forKey: titleB.key))
        XCTAssertNil(engine.musicLayerState(forKey: loading.key))
    }

    // MARK: - Open file cap

    func testInterruptAtStepZeroDropsTheSilentTargetForRoom() {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)
        XCTAssertEqual(baseVolume(engine, mine), 0)

        engine.setMusicCue(frozen)
        XCTAssertNil(engine.musicLayerState(forKey: mine.key))
        XCTAssertEqual(baseVolume(engine, coal) ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 4)

        advance(engine)
        XCTAssertEqual(baseVolume(engine, frozen) ?? 0, 1, accuracy: 0.001)
        XCTAssertNil(engine.musicLayerState(forKey: coal.key))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 2)
    }

    func testCapDropsTheQuietestTrackAndNeverOpensAFifthFile() {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)
        advance(engine, steps: 30)

        engine.setMusicCue(frozen)
        XCTAssertNil(engine.musicLayerState(forKey: mine.key), "mine was quieter than coal")
        XCTAssertNotNil(engine.musicLayerState(forKey: coal.key))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 4)

        engine.setMusicCue(titleA)
        XCTAssertNil(engine.musicLayerState(forKey: frozen.key), "frozen had not started to rise")
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)

        advance(engine)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 1)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 4)
    }

    func testCapDroppingTheCurrentCueKeepsTargetDeduplicated() {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)
        advance(engine, steps: 110)

        engine.setMusicCue(titleA)
        XCTAssertNil(engine.musicLayerState(forKey: coal.key), "the current cue was the quietest")
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)
        advance(engine, steps: 5)
        engine.setMusicCue(titleA)
        XCTAssertEqual(engine.crossfadeState().step, 5)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)
        XCTAssertEqual(engine.musicChangeLogForTesting, [coal.key, mine.key, titleA.key])

        advance(engine)
        XCTAssertEqual(baseVolume(engine, titleA) ?? 0, 1, accuracy: 0.001)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 1)
    }

    // MARK: - Interruption

    func testInterruptionRestartsEveryTrackAtItsGains() {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.setMusicCue(mine)
        advance(engine, steps: 30)
        let cues = [coal, mine]
        let times = cues.map { engine.musicStartTimesForTesting(key: $0.key) }
        let volumes = cues.map { baseVolume(engine, $0) }

        engine.simulateInterruptionForTesting(began: true)
        engine.simulateInterruptionForTesting(began: false)

        for (index, cue) in cues.enumerated() {
            let restarted = engine.musicStartTimesForTesting(key: cue.key)
            XCTAssertEqual(restarted.count, 2, cue.key)
            XCTAssertEqual(restarted.first, restarted.last, cue.key)
            XCTAssertNotEqual(restarted, times[index], cue.key)
            XCTAssertEqual(isBasePlaying(engine, cue), true, cue.key)
            XCTAssertEqual(baseVolume(engine, cue), volumes[index], cue.key)
        }
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 4)
    }

    func testCueSetDuringInterruptionStartsOnResume() {
        let engine = makeEngine()
        settle(engine, on: coal)
        engine.simulateInterruptionForTesting(began: true)

        engine.setMusicCue(titleA)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 3)
        XCTAssertEqual(isBasePlaying(engine, titleA), false)
        XCTAssertEqual(engine.musicStartTimesForTesting(key: titleA.key), [])
        engine.setMusicCue(mine)
        XCTAssertEqual(isBasePlaying(engine, mine), false)
        XCTAssertEqual(engine.musicStartTimesForTesting(key: mine.key), [])

        engine.simulateInterruptionForTesting(began: false)
        XCTAssertEqual(isBasePlaying(engine, mine), true)
        XCTAssertEqual(engine.musicStartTimesForTesting(key: mine.key).count, 2)
        XCTAssertEqual(isBasePlaying(engine, coal), true)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 4)
    }

    func testResumeBeforeTheEngineEverStarted() {
        let idle = makeEngine()
        idle.simulateInterruptionForTesting(began: false)
        XCTAssertFalse(idle.isEngineRunningForTesting, "an unconfigured graph is never started")

        let engine = makeEngine()
        engine.simulateInterruptionForTesting(began: true)
        engine.setMusicCue(titleA)
        XCTAssertFalse(engine.isEngineRunningForTesting)
        XCTAssertEqual(isBasePlaying(engine, titleA), false)

        engine.simulateInterruptionForTesting(began: false)
        XCTAssertEqual(isBasePlaying(engine, titleA), true)
        XCTAssertEqual(engine.musicStartTimesForTesting(key: titleA.key).count, 1)
    }

    // MARK: - Failures and modes

    func testUnresolvedAssetFadesToSilenceWithoutSubstitution() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "music-title-a", withExtension: "m4a"))
        let loader = StubMusicLoader(urls: [
            "music-title-a": url,
            "music-coal-base": url,
            "music-without-region": url,
        ])
        let engine = makeEngine(loader: loader)
        let failing = [
            titleB, // no file
            coal, // base resolves, layer1 does not
            MusicCue(key: "regionless", baseAsset: "music-without-region", layerAsset: nil),
            MusicCue(key: "assetless", baseAsset: nil, layerAsset: nil),
        ]

        for cue in failing {
            settle(engine, on: titleA)
            engine.setMusicCue(cue)
            XCTAssertEqual(engine.crossfadeState().targetKey, MusicCue.silenceKey, cue.key)
            XCTAssertNil(engine.musicLayerState(forKey: cue.key), cue.key)
            XCTAssertEqual(engine.openMusicFileCountForTesting, 1, "only the fading track: \(cue.key)")
            XCTAssertEqual(engine.musicChangeLogForTesting.last, MusicCue.silenceKey, cue.key)
            advance(engine)
            XCTAssertEqual(engine.openMusicFileCountForTesting, 0, cue.key)
        }
    }

    func testDisabledEngineOpensNoMusic() {
        let engine = makeEngine(mode: .disabled)
        engine.setMusicCue(coal)

        XCTAssertEqual(engine.openMusicFileCountForTesting, 0)
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 0)
        XCTAssertEqual(engine.musicChangeLogForTesting, [])
    }

    func testDeterministicEngineOnlyRecordsTheCue() {
        let engine = makeEngine(mode: .deterministic)
        engine.setMusicCue(coal)
        engine.setMusicCue(coal)
        engine.setMusicCue(.silence)

        XCTAssertEqual(engine.musicChangeLogForTesting, [coal.key, MusicCue.silenceKey])
        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 0)
    }

    func testAmbientEventsAndPreloadNeverTouchMusicFiles() {
        let loader = StubMusicLoader()
        let engine = makeEngine(loader: loader)
        engine.play(.ambientBed(biome: "Mine", tick: 1))
        engine.play(.ambientStop(tick: 2))
        engine.drainPendingForTesting()

        XCTAssertEqual(engine.peakOpenMusicFileCountForTesting, 0)
        XCTAssertEqual(engine.musicChangeLogForTesting, [])
        XCTAssertFalse(loader.loadedNames.isEmpty, "the preload ran")
        XCTAssertEqual(loader.loadedNames.filter { $0.hasPrefix("music-") }, [])
    }

    /// `play()` runs on the tick thread, so an ambient event must not reach the
    /// loader there.
    func testAmbientEventsLoadNothingOnTheCallingThread() {
        let loader = StubMusicLoader()
        let engine = makeEngine(loader: loader)
        engine.drainPendingForTesting()
        engine.flushMusicForTesting() // the preload has run
        let loaded = loader.loadedNames

        engine.play(.ambientBed(biome: "Mine", tick: 1))
        engine.play(.ambientStop(tick: 2))

        XCTAssertEqual(loader.loadedNames, loaded)
    }

    func testRealModeCrossfadeCompletesOnItsOwn() {
        let engine = makeEngine(mode: .real)
        engine.router.setMusicVolume(0.8)
        engine.configureGraphIfNeededForTesting()
        engine.masterMixerNode.outputVolume = 0
        engine.setMusicCue(titleA)
        engine.setMusicCue(titleB)

        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while engine.crossfadeState().targetKey != nil && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertEqual(baseVolume(engine, titleB) ?? 0, 0.8, accuracy: 0.001)
        XCTAssertNil(engine.musicLayerState(forKey: titleA.key))
        XCTAssertEqual(engine.openMusicFileCountForTesting, 1)
    }

    // MARK: - Music intensity

    private func explosionHigh(at x: Int, tick: UInt64) -> AudioEvent {
        .explosion(center: CellPosition(x: x * 160, y: 0), power: 500, velocity: nil, tick: tick)
    }

    private func creatureHurt(at x: Int, tick: UInt64) -> AudioEvent {
        .creatureHurt(creatureId: 1, position: CellPosition(x: x * 160, y: 0), damage: 1,
                      velocity: nil, kind: Creature.Kind.allCases[0], tick: tick)
    }

    private func creatureDeath(at x: Int, tick: UInt64) -> AudioEvent {
        .creatureDeath(creatureId: 1, position: CellPosition(x: x * 160, y: 0), velocity: nil,
                       kind: Creature.Kind.allCases[0], tick: tick)
    }

    /// Plays `events` and drains them as one batch.
    private func drain(_ engine: AudioEngine, _ events: [AudioEvent]) {
        engine.setDrainEnabled(false)
        events.forEach { engine.play($0) }
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
    }

    private func layer1Volume(_ engine: AudioEngine, _ cue: MusicCue) -> Float? {
        engine.musicLayerState(forKey: cue.key)?.last.flatMap { $0.layer == 1 ? $0.volume : nil }
    }

    /// An engine on coal at music volume 0.8, one `explosionHigh` drained and
    /// the rise run: the music intensity is at 0.5.
    private func makeEngineAtHalfIntensity() -> AudioEngine {
        let engine = makeEngine()
        engine.router.setMusicVolume(0.8)
        settle(engine, on: coal)
        drain(engine, [explosionHigh(at: 1, tick: 1)])
        engine.advanceMusicIntensityForTesting(steps: 15)
        return engine
    }

    func testLayer1SilentWithoutCombatEvents() {
        let engine = makeEngine()
        settle(engine, on: coal)

        engine.advanceMusicIntensityForTesting(steps: 200)

        XCTAssertEqual(layer1Volume(engine, coal), 0)
        XCTAssertEqual(engine.musicIntensityGainForTesting, 0)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testExplosionHighRaisesLayer1ToHalfTheMusicVolume() {
        let engine = makeEngine()
        engine.router.setMusicVolume(0.8)
        settle(engine, on: coal)
        let base = baseVolume(engine, coal)

        drain(engine, [explosionHigh(at: 1, tick: 1)])
        engine.advanceMusicIntensityForTesting(steps: 15)

        let musicVolume = engine.router.effectiveVolume(for: .ambientBed)
        XCTAssertEqual(layer1Volume(engine, coal) ?? -1, musicVolume * 0.5, accuracy: 0.001)
        XCTAssertEqual(engine.musicIntensityGainForTesting, 0.5)
        XCTAssertEqual(baseVolume(engine, coal), base)
    }

    func testLayer1MatchesBaseThroughCrossfadeAtFullIntensity() {
        let engine = makeEngine()
        engine.router.setMusicVolume(0.8)
        settle(engine, on: coal)
        drain(engine, [explosionHigh(at: 1, tick: 1), explosionHigh(at: 2, tick: 2)])
        engine.advanceMusicIntensityForTesting(steps: 30)
        XCTAssertEqual(engine.musicIntensityGainForTesting, 1.0)

        func assertLayersMatch(_ label: String) {
            for cue in [coal, mine] {
                guard let layers = engine.musicLayerState(forKey: cue.key) else { continue }
                XCTAssertEqual(layers.count, 2, "\(label): \(cue.key)")
                XCTAssertEqual(layers[1].volume, layers[0].volume, "\(label): \(cue.key)")
            }
        }
        engine.setMusicCue(mine)
        assertLayersMatch("step 0")
        XCTAssertNotNil(engine.musicLayerState(forKey: mine.key))
        for step in 1...120 {
            engine.advanceCrossfadeForTesting()
            assertLayersMatch("step \(step)")
        }
        XCTAssertNil(engine.musicLayerState(forKey: coal.key))
        XCTAssertEqual(layer1Volume(engine, mine), baseVolume(engine, mine))
    }

    func testMaterialContactDoesNotRaiseMusicIntensity() {
        let engine = makeEngine()
        settle(engine, on: coal)
        let position = CellPosition(x: 160, y: 0)

        drain(engine, [
            .materialContact(material: Material.allCases[0], secondaryMaterial: nil,
                             position: position, intensity: 255, tick: 1),
            .spellCast(origin: position, spellId: "firebolt", velocity: nil, tick: 2),
        ])
        engine.advanceMusicIntensityForTesting(steps: 30)

        XCTAssertEqual(engine.musicIntensityGainForTesting, 0)
        XCTAssertEqual(layer1Volume(engine, coal), 0)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testAmbientStopResetsMusicIntensity() {
        let engine = makeEngineAtHalfIntensity()
        XCTAssertEqual(engine.musicIntensityGainForTesting, 0.5)

        drain(engine, [.ambientStop(tick: 9)])

        XCTAssertEqual(engine.musicIntensityGainForTesting, 0)
        XCTAssertEqual(layer1Volume(engine, coal), 0)
        engine.advanceBusDuckerForTesting(steps: 200)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testEngineRestartResetsMusicIntensity() {
        let engine = makeEngineAtHalfIntensity()
        XCTAssertEqual(engine.musicIntensityGainForTesting, 0.5)
        let base = baseVolume(engine, coal)

        engine.simulateInterruptionForTesting(began: true)
        engine.simulateInterruptionForTesting(began: false)

        XCTAssertEqual(engine.musicIntensityGainForTesting, 0)
        XCTAssertEqual(layer1Volume(engine, coal), 0)
        XCTAssertEqual(baseVolume(engine, coal), base)
    }

    func testStepTickerWantsToRunWhileMusicIntensityIsAboveRest() {
        let engine = makeEngine()
        settle(engine, on: coal)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)

        drain(engine, [creatureDeath(at: 1, tick: 1)])

        XCTAssertTrue(engine.isBusDuckerAtRestForTesting, "a creature death does not duck")
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting)
        engine.advanceMusicIntensityForTesting(steps: 359)
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting)
        engine.advanceMusicIntensityForTesting(steps: 1)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    func testCombatSoundsWithoutLayeredMusicRaiseNoIntensity() {
        let engine = makeEngine()

        func drainCombatAndAssertNoIntensity(_ label: String, firstPosition: Int, firstTick: UInt64) {
            drain(engine, [creatureDeath(at: firstPosition, tick: firstTick)])
            XCTAssertEqual(engine.musicIntensityGainForTesting, 0, "\(label): death")
            XCTAssertFalse(engine.stepTickerWantsToRunForTesting, "\(label): death leaves the ticker idle")
            drain(engine, [explosionHigh(at: firstPosition + 1, tick: firstTick + 1)])
            engine.advanceMusicIntensityForTesting(steps: 15)
            XCTAssertEqual(engine.musicIntensityGainForTesting, 0, "\(label): explosion")
            engine.advanceBusDuckerForTesting(steps: 200)
            XCTAssertFalse(engine.stepTickerWantsToRunForTesting, "\(label): ticker idle after the duck")
        }

        drainCombatAndAssertNoIntensity("no cue", firstPosition: 1, firstTick: 1)

        settle(engine, on: titleA)
        let base = baseVolume(engine, titleA)
        drainCombatAndAssertNoIntensity("single layer", firstPosition: 3, firstTick: 3)
        XCTAssertEqual(engine.musicLayerState(forKey: titleA.key)?.count, 1)
        XCTAssertEqual(baseVolume(engine, titleA), base)
    }

    func testRealModeNonDuckingSoundStartsTheTickerForMusicIntensity() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .real, preloadSynchronously: true)
        engine.router.setMusicVolume(0.8)
        engine.configureGraphIfNeededForTesting()
        engine.masterMixerNode.outputVolume = 0
        let event = creatureHurt(at: 1, tick: 1)
        let key = try XCTUnwrap(engine.soundKeyForTesting(event))
        XCTAssertGreaterThan(engine.loadedTakeCountsForTesting[key] ?? 0, 0, "decoded takes")
        engine.setMusicCue(coal)
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")

        var deadline = Date().addingTimeInterval(hostTestHangLimit)
        while engine.crossfadeState().targetKey != nil && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        XCTAssertNil(engine.crossfadeState().targetKey)
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting, "no running crossfade masks the ticker start")

        engine.play(event)
        engine.drainPendingForTesting()
        XCTAssertTrue(engine.isBusDuckerAtRestForTesting, "a creature hurt does not duck")

        var sawGain = false
        var sawLayer1 = false
        deadline = Date().addingTimeInterval(hostTestHangLimit)
        while !(sawGain && sawLayer1) && Date() < deadline {
            sawGain = sawGain || engine.musicIntensityGainForTesting > 0
            sawLayer1 = sawLayer1 || (layer1Volume(engine, coal) ?? 0) > 0
            if !(sawGain && sawLayer1) { Thread.sleep(forTimeInterval: 0.005) }
        }
        XCTAssertTrue(sawGain, "the ticker raised the intensity gain")
        XCTAssertTrue(sawLayer1, "the ticker wrote layer 1")
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting, "the hold keeps the ticker running")
    }
}
