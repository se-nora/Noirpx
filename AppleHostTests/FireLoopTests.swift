import AVFoundation
import SimulationCore
import XCTest
@testable import Noirpx

/// The fire crackle loop with the bundled catalog and file. The loop plays only
/// on a running output engine, in `.skipped` too, so the tests that expect it
/// skip without an output device.
final class FireLoopTests: XCTestCase {

    private let catalog = SoundCatalog.load(from: .main)
    private let origin = CellPosition(x: 0, y: 0)
    // 6 cells left of the origin: distance gain 0.9, pan -0.25.
    private let near = CellPosition(x: -6, y: 0)
    // 30 cells right of the origin: distance gain 0.5, pan +1.
    private let far = CellPosition(x: 30, y: 0)

    // MARK: - Start and hold

    func testSteadyFireStartsOneLoopAndOneIgniteAtEveryCadence() throws {
        for cadence in [10, 20, 30] {
            let (engine, recorder) = makeEngine()
            for tick in 0..<300 {
                if tick % cadence == 0 { send(engine, tick: UInt64(tick)) }
                if tick == 0 { try requireRunningEngine(engine) }
                engine.advanceFireLoopForTesting(steps: 1)
            }
            XCTAssertNotNil(engine.fireLoopStateForTesting, "cadence \(cadence)")
            XCTAssertEqual(recorder.lines, ["fire loop start"], "cadence \(cadence)")
            XCTAssertEqual(recorder.ignites, 1, "cadence \(cadence)")
        }
    }

    func testFirstBatchOfAFreshEngineStartsTheLoop() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)

        let state = try XCTUnwrap(engine.fireLoopStateForTesting)
        XCTAssertTrue(state.isPlaying)
        XCTAssertEqual(state.scheduledSegments, 2)
        XCTAssertEqual(recorder.lines, ["fire loop start"])
        XCTAssertEqual(recorder.ignites, 1)
    }

    func testContactDroppedByTheCooldownStillStartsTheLoop() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)
        engine.advanceFireLoopForTesting(steps: 120)
        XCTAssertNil(engine.fireLoopStateForTesting)

        send(engine, tick: 10)

        XCTAssertNotNil(engine.fireLoopStateForTesting)
        XCTAssertEqual(recorder.lines, ["fire loop start", "fire loop stop", "fire loop start"])
        XCTAssertEqual(recorder.ignites, 1)
    }

    func testCooldownDroppedContactRefreshesTheHold() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)
        engine.advanceFireLoopForTesting(steps: 80)
        send(engine, tick: 20)
        engine.advanceFireLoopForTesting(steps: 80)

        XCTAssertNotNil(engine.fireLoopStateForTesting)
        XCTAssertEqual(recorder.lines, ["fire loop start"])
        XCTAssertEqual(recorder.ignites, 1)
    }

    func testManyBucketsKeepOneLoopVoice() throws {
        let (engine, recorder) = makeEngine()
        for batch in 0..<4 {
            let positions = (0..<10).map { CellPosition(x: (batch * 10 + $0) * 16, y: 0) }
            send(engine, at: positions, tick: UInt64(batch))
            if batch == 0 { try requireRunningEngine(engine) }
        }

        XCTAssertEqual(engine.fireLoopStateForTesting?.scheduledSegments, 2)
        XCTAssertEqual(recorder.lines, ["fire loop start"])
        XCTAssertEqual(recorder.ignites, 1)
    }

    func testSilentContactNeitherStartsNorRefreshes() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0, intensity: 0)
        XCTAssertNil(engine.fireLoopStateForTesting)
        XCTAssertEqual(recorder.lines, [])

        send(engine, tick: 100)
        try requireRunningEngine(engine)
        engine.advanceFireLoopForTesting(steps: 80)
        send(engine, tick: 101, intensity: 0)
        engine.advanceFireLoopForTesting(steps: 39)
        XCTAssertNotNil(engine.fireLoopStateForTesting)
        engine.advanceFireLoopForTesting(steps: 1)
        XCTAssertNil(engine.fireLoopStateForTesting)
    }

    // MARK: - Stop

    func testLoopEndsWhenContactsStop() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)

        engine.advanceFireLoopForTesting(steps: 119)
        XCTAssertNotNil(engine.fireLoopStateForTesting)
        engine.advanceFireLoopForTesting(steps: 1)

        XCTAssertNil(engine.fireLoopStateForTesting)
        XCTAssertEqual(recorder.lines, ["fire loop start", "fire loop stop"])
    }

    func testContactDuringTheFadeKeepsTheSameLoop() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)
        engine.advanceFireLoopForTesting(steps: 105)
        let fading = try XCTUnwrap(engine.fireLoopStateForTesting).volume

        send(engine, tick: 200)
        engine.advanceFireLoopForTesting(steps: 1)

        XCTAssertGreaterThan(try XCTUnwrap(engine.fireLoopStateForTesting).volume, fading)
        XCTAssertEqual(recorder.lines, ["fire loop start"])
        XCTAssertEqual(recorder.ignites, 1)
        engine.advanceFireLoopForTesting(steps: 118)
        XCTAssertNotNil(engine.fireLoopStateForTesting)
        engine.advanceFireLoopForTesting(steps: 1)
        XCTAssertNil(engine.fireLoopStateForTesting)
    }

    func testTickerIsIdleAfterTheFade() throws {
        let (engine, _) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting, "live")

        engine.advanceFireLoopForTesting(steps: 100)
        XCTAssertTrue(engine.stepTickerWantsToRunForTesting, "fading")
        engine.advanceFireLoopForTesting(steps: 20)

        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    /// Pause and run end stop the contacts, so the hold ends the loop. That the
    /// paused worker's tick does not advance is covered by
    /// `testPausedPumpInstallsForItsDrainAndClears`.
    func testOnlyPlayingAndSandboxAdvanceTheSimulation() {
        XCTAssertEqual(AppScreen.allCases.filter(\.advancesSimulation), [.playing, .sandbox])
        XCTAssertFalse(AppScreen.paused.advancesSimulation)
        XCTAssertFalse(AppScreen.died.advancesSimulation)
    }

    // MARK: - Interruption and restart

    func testInterruptionClosesTheLoopAndDoesNotResumeIt() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)

        engine.simulateInterruptionForTesting(began: true)
        XCTAssertNil(engine.fireLoopStateForTesting)
        engine.simulateInterruptionForTesting(began: false)
        for step in 1...120 {
            engine.advanceFireLoopForTesting(steps: 1)
            XCTAssertNil(engine.fireLoopStateForTesting, "step \(step)")
        }
        XCTAssertEqual(recorder.lines, ["fire loop start", "fire loop stop"])

        send(engine, tick: 1)

        XCTAssertEqual(engine.fireLoopStateForTesting?.isPlaying, true)
        XCTAssertEqual(recorder.lines, ["fire loop start", "fire loop stop", "fire loop start"])
    }

    func testEngineRestartClosesTheLoop() throws {
        let (engine, recorder) = makeEngine()
        send(engine, tick: 0)
        try requireRunningEngine(engine)
        let before = engine.engineRestartCountsForTesting

        engine.simulateInterruptionForTesting(began: false)
        XCTAssertEqual(engine.engineRestartCountsForTesting.attempts, before.attempts + 1)
        XCTAssertEqual(engine.engineRestartCountsForTesting.failures, before.failures)
        XCTAssertNil(engine.fireLoopStateForTesting)
        send(engine, tick: 1)
        XCTAssertEqual(engine.fireLoopStateForTesting?.isPlaying, true)

        engine.failNextEngineStartsForTesting(1)
        engine.simulateInterruptionForTesting(began: false)
        XCTAssertEqual(engine.engineRestartCountsForTesting.failures, before.failures + 1)
        XCTAssertNil(engine.fireLoopStateForTesting)
        send(engine, tick: 2)
        XCTAssertNil(engine.fireLoopStateForTesting, "a stopped engine starts no loop")

        engine.simulateInterruptionForTesting(began: false)
        XCTAssertNil(engine.fireLoopStateForTesting, "the recovering restart does not resume it")
        send(engine, tick: 3)
        XCTAssertEqual(engine.fireLoopStateForTesting?.isPlaying, true)
        XCTAssertEqual(recorder.lines, [
            "fire loop start", "fire loop stop", "fire loop start", "fire loop stop", "fire loop start",
        ])
    }

    // MARK: - Volume and pan

    func testVolumeAndMuteApplyLiveAndUnmuteBringsTheLoopBack() throws {
        let gain = try XCTUnwrap(catalog.loops[SoundCatalog.fireLoopKey]).gain
        let (engine, recorder) = makeEngine()
        engine.router.setMasterVolume(0.5)
        engine.router.setSfxVolume(0.8)
        engine.updateListener(target: origin, tick: 0)
        send(engine, at: [near], tick: 0)
        try requireRunningEngine(engine)
        engine.advanceFireLoopForTesting(steps: 30)
        func volume() throws -> Float { try XCTUnwrap(engine.fireLoopStateForTesting).volume }

        XCTAssertEqual(try volume(), 0.5 * 0.8 * gain * 0.9, accuracy: 0.0001)
        engine.router.setSfxVolume(0.6)
        XCTAssertEqual(try volume(), 0.5 * 0.6 * gain * 0.9, accuracy: 0.0001)
        engine.router.setMasterVolume(1)
        XCTAssertEqual(try volume(), 0.6 * gain * 0.9, accuracy: 0.0001)

        engine.router.setMuted(true)
        XCTAssertEqual(try volume(), 0)
        for tick in [20, 40] as [UInt64] {
            send(engine, at: [near], tick: tick)
            engine.advanceFireLoopForTesting(steps: 80)
            XCTAssertEqual(try volume(), 0, "tick \(tick)")
        }

        engine.router.setMuted(false)
        XCTAssertEqual(try volume(), 0.6 * gain * 0.9, accuracy: 0.0001)
        XCTAssertEqual(recorder.lines, ["fire loop start"])
    }

    func testGainAndPanStepTowardTheLoudestContact() throws {
        let gain = try XCTUnwrap(catalog.loops[SoundCatalog.fireLoopKey]).gain
        let (engine, _) = makeEngine()
        engine.updateListener(target: origin, tick: 0)
        send(engine, at: [near], tick: 0)
        try requireRunningEngine(engine)
        engine.advanceFireLoopForTesting(steps: 30)
        var previous = try XCTUnwrap(engine.fireLoopStateForTesting)

        send(engine, at: [far], tick: 1)
        XCTAssertEqual(engine.fireLoopStateForTesting?.volume, previous.volume, "a drain moves nothing")
        XCTAssertEqual(engine.fireLoopStateForTesting?.pan, previous.pan)

        for step in 1...80 {
            engine.advanceFireLoopForTesting(steps: 1)
            let state = try XCTUnwrap(engine.fireLoopStateForTesting)
            XCTAssertLessThanOrEqual(abs(state.volume - previous.volume),
                                     FireLoopLevel.maxLevelStep * gain + 0.000_001, "step \(step)")
            XCTAssertLessThanOrEqual(abs(state.pan - previous.pan),
                                     FireLoopLevel.maxPanStep + 0.000_001, "step \(step)")
            previous = state
        }
        XCTAssertEqual(previous.volume, 0.5 * gain, accuracy: 0.0001)
        XCTAssertEqual(previous.pan, 1, accuracy: 0.0001)
    }

    func testGainAndPanFollowTheLoudestContactInEitherOrder() throws {
        var results: [(volume: Float, pan: Float)] = []
        for batch in [[near, far], [far, near], [near], [far]] {
            let (engine, recorder) = makeEngine()
            engine.updateListener(target: origin, tick: 0)
            send(engine, at: batch, tick: 0)
            try requireRunningEngine(engine)
            engine.advanceFireLoopForTesting(steps: 60)
            send(engine, at: batch, tick: 100)
            engine.advanceFireLoopForTesting(steps: 60)
            let state = try XCTUnwrap(engine.fireLoopStateForTesting)
            results.append((volume: state.volume, pan: state.pan))
            XCTAssertEqual(recorder.lines, ["fire loop start"])
        }

        let nearOnly = results[2]
        for mixed in results[0...1] {
            XCTAssertEqual(mixed.volume, nearOnly.volume, accuracy: 0.0001)
            XCTAssertEqual(mixed.pan, nearOnly.pan, accuracy: 0.0001)
        }
        XCTAssertEqual(nearOnly.pan, -0.25, accuracy: 0.0001)
        XCTAssertEqual(results[3].pan, 1, accuracy: 0.0001)
        XCTAssertLessThan(results[3].volume, nearOnly.volume)
    }

    // MARK: - Without a loop

    func testWithoutAPlayableLoopIgnitesPlayUnderTheCooldown() throws {
        let key = SoundCatalog.fireLoopKey
        let bundled = try XCTUnwrap(catalog.loops[key])
        XCTAssertNotNil(AudioAssetLoader().url(forResource: "AudioManifest.json"))
        func loop(_ resource: String, frames: AVAudioFrameCount) -> [String: SoundCatalog.Bed] {
            let region = MusicLoopRegion(startFrame: bundled.region.startFrame, frameCount: frames)
            return [key: SoundCatalog.Bed(resource: resource, region: region, gain: bundled.gain)]
        }
        let cases: [(name: String, loops: [String: SoundCatalog.Bed])] = [
            ("no loop section", [:]),
            ("missing file", loop("sfx/material/no_such_take.m4a", frames: bundled.region.frameCount)),
            ("not an audio file", loop("AudioManifest.json", frames: bundled.region.frameCount)),
            ("region past the end", loop(bundled.resource, frames: .max)),
        ]
        for (name, loops) in cases {
            let (engine, recorder) = makeEngine(catalog: SoundCatalog(sounds: catalog.sounds, beds: catalog.beds,
                                                                      stingers: catalog.stingers, loops: loops))
            let ignites = ([0, 20, 45] as [UInt64]).map { tick in
                send(engine, tick: tick)
                return recorder.ignites
            }
            XCTAssertEqual(ignites, [1, 1, 2], name)
            XCTAssertNil(engine.fireLoopStateForTesting, name)
            XCTAssertEqual(recorder.lines.count, 1, name)
            XCTAssertEqual(recorder.lines.first?.hasPrefix("fire loop unavailable: "), true, name)
        }
    }

    func testDeterministicEngineRendersNoLoopAndKeepsItsIgnites() {
        let (engine, recorder) = makeEngine(mode: .deterministic)
        engine.router.deterministicSink = { _, _, _, tick, _ in recorder.append("ignite \(tick)") }
        for tick in [0, 20, 45] as [UInt64] {
            engine.play(contact(at: origin, tick: tick))
        }

        XCTAssertNotNil(engine.renderDeterministicBuffer())

        XCTAssertNil(engine.fireLoopStateForTesting)
        XCTAssertEqual(recorder.lines, ["ignite 0", "ignite 45"])
    }

    // MARK: - The step chain

    /// Never advances through the test seam: the engine's own step chain must
    /// raise the loop and end it.
    func testRealStepChainRaisesAndEndsTheLoop() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: .real, preloadSynchronously: true)
        engine.configureGraphIfNeededForTesting()
        // Silent output. A router mute would pin the loop's own volume to 0.
        engine.masterMixerNode.outputVolume = 0
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)

        var tick: UInt64 = 0
        send(engine, tick: tick)
        try requireRunningEngine(engine)
        let outputs = engine.avEngine.outputConnectionPoints(for: engine.fireLoopPlayerNodeForTesting, outputBus: 0)
        XCTAssertEqual(outputs.count, 1)
        XCTAssertTrue(outputs.first?.node === engine.sfxMixerNode)

        let riseDeadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while true {
            if let state = engine.fireLoopStateForTesting {
                if state.volume > 0 { break }
            } else {
                // The thread stalled past the whole loop.
                tick += 45
                send(engine, tick: tick)
            }
            guard Date() < riseDeadline else { return XCTFail("the loop never rose") }
            Thread.sleep(forTimeInterval: 0.005)
        }

        let endDeadline = Date(timeIntervalSinceNow: hostTestHangLimit)
        while engine.fireLoopStateForTesting != nil {
            guard Date() < endDeadline else { return XCTFail("the loop never ended") }
            Thread.sleep(forTimeInterval: 0.005)
        }
        XCTAssertFalse(engine.stepTickerWantsToRunForTesting)
    }

    // MARK: - FireLoopLevel

    func testLevelStepsFollowTheDocumentedCurve() {
        var level = FireLoopLevel(level: 0.8, pan: -0.5)
        XCTAssertEqual(level.holdRemaining, 90)
        XCTAssertEqual(level.gain, 0)
        for step in 1...120 {
            level.step()
            let envelope = step <= 30 ? step : (step <= 90 ? 30 : 120 - step)
            XCTAssertEqual(level.envelope, envelope, "step \(step)")
            XCTAssertEqual(level.gain, 0.8 * Float(envelope) / 30, accuracy: 0.000_001, "step \(step)")
            XCTAssertEqual(level.isFinished, step == 120, "step \(step)")
        }

        var moving = FireLoopLevel(level: 0, pan: 0)
        moving.noteContact(level: 1, pan: -1)
        moving.step()
        XCTAssertEqual(moving.level, FireLoopLevel.maxLevelStep)
        XCTAssertEqual(moving.pan, -FireLoopLevel.maxPanStep)
        for _ in 0..<129 { moving.step() }
        XCTAssertEqual(moving.level, 1)
        XCTAssertEqual(moving.pan, -1)
    }

    // MARK: - Helpers

    private func makeEngine(mode: AudioEngine.EngineStartMode = .skipped,
                            catalog: SoundCatalog? = nil) -> (engine: AudioEngine, recorder: FireRecorder) {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                 engineStartMode: mode, soundCatalog: catalog)
        let recorder = FireRecorder()
        engine.router.sink = { _, _, _ in recorder.countIgnite() }
        engine.setFireLoopLogSinkForTesting { recorder.append($0) }
        return (engine, recorder)
    }

    private func contact(at position: CellPosition, tick: UInt64, intensity: UInt8 = 255) -> AudioEvent {
        .materialContact(material: .fire, secondaryMaterial: .fire, position: position,
                         intensity: intensity, tick: tick)
    }

    /// Sends one fire contact per position as one drained batch.
    private func send(_ engine: AudioEngine, at positions: [CellPosition]? = nil, tick: UInt64,
                      intensity: UInt8 = 255) {
        engine.setDrainEnabled(false)
        for position in positions ?? [origin] {
            engine.play(contact(at: position, tick: tick, intensity: intensity))
        }
        engine.setDrainEnabled(true)
        engine.drainPendingForTesting()
    }

    private func requireRunningEngine(_ engine: AudioEngine) throws {
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")
    }
}

/// Thread-safe record of one engine's fire loop lines and ignite sounds.
private final class FireRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recordedLines: [String] = []
    private var igniteCount = 0
    var lines: [String] { lock.withLock { recordedLines } }
    var ignites: Int { lock.withLock { igniteCount } }
    func append(_ line: String) { lock.withLock { recordedLines.append(line) } }
    func countIgnite() { lock.withLock { igniteCount += 1 } }
}
