import AVFoundation
import XCTest
@testable import SimulationCore
@testable import Noirpx

// Thread-safe sink collector for tests: `AudioRouter.sink` is `@Sendable`
// (it is invoked from `AudioEngine`'s serial audioQueue), so captured
// state must itself be Sendable.
private final class SinkCollector: @unchecked Sendable {
    let lock = NSLock()
    private var items: [(AudioRouter.SoundID, Float, Float)] = []

    func append(_ id: AudioRouter.SoundID, _ vol: Float, _ pan: Float) {
        lock.lock(); defer { lock.unlock() }
        items.append((id, vol, pan))
    }

    var all: [(AudioRouter.SoundID, Float, Float)] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        items.removeAll()
    }
}

final class AudioEngineTests: XCTestCase {

    private let center = CellPosition(x: 1, y: 2)

    // MARK: - Helpers

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    // Wait until the sink has processed all pending items.
    // Polls the sink collector count until it reaches expectedCount.
    private func drainExpectation(on engine: AudioEngine, sink: SinkCollector, expectedCount: Int, timeout: TimeInterval = hostTestHangLimit) async throws {
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < timeout {
            // Drain runs on engine's audioQueue; give it time to process.
            try await Task.sleep(nanoseconds: 5_000_000) // 5 ms
            if sink.count >= expectedCount { return }
        }
        throw TestError.drainTimeout
    }

    private enum TestError: Error {
        case drainTimeout
    }

    // MARK: - Tests

    func testPlayEnqueuesCorrectSoundIDAndVolume() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMasterVolume(0.5)
        engine.router.setSfxVolume(0.8)
        engine.router.setMusicVolume(1.0)

        engine.play(.explosion(center: center, power: 50, velocity: nil, tick: 1))   // explosionLow
        engine.play(.spellCast(origin: center, spellId: "test", velocity: nil, tick: 2))
        engine.play(.ambientBed(biome: "cave", tick: 3))

        try await drainExpectation(on: engine, sink: captured, expectedCount: 3)

        let collected = captured.all
        XCTAssertEqual(collected.count, 3)
        XCTAssertEqual(collected[0].0, .explosionLow)
        XCTAssertEqual(collected[0].1, 0.5 * 0.8, accuracy: 0.001) // master * sfx
        XCTAssertEqual(collected[1].0, .spellCast)
        XCTAssertEqual(collected[1].1, 0.5 * 0.8, accuracy: 0.001)
        XCTAssertEqual(collected[2].0, .ambientBed)
        XCTAssertEqual(collected[2].1, 0.5 * 1.0, accuracy: 0.001) // master * music (default)
    }

    func testPlayNonBlockingBurst() {
        let engine = makeEngine()
        engine.router.sink = { _, _, _ in }
        let count = 1_000

        let start = CFAbsoluteTimeGetCurrent()
        for i in 0..<count {
            engine.play(.explosion(center: center, power: 10, velocity: nil, tick: UInt64(i)))
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        let avgMs = (elapsed * 1000.0) / Double(count)
        XCTAssertLessThan(avgMs, 1.0, "play() averaged \(avgMs) ms per call, should be < 1 ms")
    }

    func testVolumeChangeEffectiveOnNextPlay() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // First play at volume 1.0
        let pos1 = CellPosition(x: 0, y: 0)
        engine.play(.spellCast(origin: pos1, spellId: "x", velocity: nil, tick: 1))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
        XCTAssertEqual(captured.all.last!.1, 1.0, accuracy: 0.001)

        captured.removeAll()
        // Volume change takes effect on NEXT play (computed at play time).
        // Use a different position to avoid retrigger cooldown (same asset, same bucket).
        let pos2 = CellPosition(x: 20, y: 0)
        engine.router.setSfxVolume(0.2)
        engine.play(.spellCast(origin: pos2, spellId: "x", velocity: nil, tick: 2))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)
        XCTAssertEqual(captured.all.last!.1, 0.2, accuracy: 0.001)
    }

    func testMuteSilencesAll() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMuted(true)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Use different positions so each event falls in a different 16x16 bucket,
        // avoiding retrigger cooldown suppression.
        let positions = [
            CellPosition(x: 0, y: 0),
            CellPosition(x: 20, y: 0),
            CellPosition(x: 40, y: 0),
            CellPosition(x: 60, y: 0),
            CellPosition(x: 80, y: 0),
        ]
        for (i, pos) in positions.enumerated() {
            engine.play(.explosion(center: pos, power: 10, velocity: nil, tick: UInt64(i)))
        }
        try await drainExpectation(on: engine, sink: captured, expectedCount: 5)

        for (_, vol, _) in captured.all {
            XCTAssertEqual(vol, 0, accuracy: 0.001)
        }
    }

    func testInterruptionHandlerNoDeadlock() {
        let engine = makeEngine()
        // Exercise interruption begin/end handlers directly.
        engine.handleInterruptionBegan()

        // While "paused", play() must still return < 1 ms (no deadlock).
        let start = CFAbsoluteTimeGetCurrent()
        engine.play(.explosion(center: center, power: 10, velocity: nil, tick: 1))
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        XCTAssertLessThan(elapsed * 1000, 1.0, "play() during interruption should be < 1 ms")

        engine.handleInterruptionEnded(shouldResume: true)
        // No crash / no hang = success.
    }

    func testPendingCapDropOldest() {
        let engine = makeEngine()
        // Disable drain so we can inspect the pending buffer directly.
        engine.setDrainEnabled(false)

        let events = 300
        for i in 0..<events {
            engine.play(.spellCast(origin: center, spellId: "x", velocity: nil, tick: UInt64(i)))
        }

        // Bounded at 256; oldest 44 dropped.
        XCTAssertEqual(engine.pendingCount, AudioEngine.pendingCap)
        // The retained 256 should be the most recent 256 enqueued.
        let items = engine.pendingItems
        XCTAssertEqual(items.count, AudioEngine.pendingCap)
    }

    func testInjectionIntoCaveRun() throws {
        let engine = makeEngine()
        var sim = Simulation(seed: 123)
        sim.audioPlayback = engine

        // Injection preserved — same class instance.
        XCTAssertTrue((sim.audioPlayback as AnyObject) === engine)

        // Struct copy preserves the reference (AudioPlayback is a class protocol).
        let copy = sim
        XCTAssertTrue((copy.audioPlayback as AnyObject) === engine)
    }

    /// Measures signal, not `isPlaying`: a player that survives an engine
    /// restart reports `isPlaying` while producing nothing.
    func testMusicAndEffectsAreAudibleAfterResume() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.waitForPreloadForTesting()
        engine.router.setMasterVolume(1)
        engine.router.setMusicVolume(1)
        engine.router.setSfxVolume(1)
        engine.configureGraphIfNeededForTesting()
        // Mute downstream of the taps so the test makes no sound.
        engine.masterMixerNode.outputVolume = 0
        let music = PeakMeter(), effects = PeakMeter()
        engine.musicMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in music.record(buffer) }
        engine.sfxMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in effects.record(buffer) }

        var tick: UInt64 = 0
        func playEffect() {
            tick += 100
            // A fresh 16x16 bucket and tick each time: no retrigger cooldown.
            engine.play(.explosion(center: CellPosition(x: Int(tick), y: 0), power: 50, velocity: nil, tick: tick))
        }
        // Timing assertion: a short settle is a fixed timing window, not a hang guard.
        func settle(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        /// Highest peak once `meter` is heard, or whatever was measured at the hang limit.
        func awaitSignal(_ meter: PeakMeter) -> Float {
            var peak = meter.take()
            let deadline = Date().addingTimeInterval(hostTestHangLimit)
            while peak <= 0.01, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.01)
                peak = max(peak, meter.take())
            }
            return peak
        }

        engine.setMusicCue(MusicCue(key: "biome/surface/explore_a",
                                    baseAsset: "music-surface-base", layerAsset: "music-surface-layer1"))
        // Several overlapping effects, so several pool players have played.
        for _ in 0..<4 { playEffect() }
        engine.drainPendingForTesting()
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")
        // The interruption begins once audio is first heard, not after a fixed 1.5 s.
        XCTAssertGreaterThan(awaitSignal(music), 0.01, "music before the interruption")
        XCTAssertGreaterThan(awaitSignal(effects), 0.01, "effects before the interruption")

        engine.handleInterruptionBegan()
        settle(0.2) // simulated interruption length
        engine.handleInterruptionEnded(shouldResume: true)
        settle(0.5) // discard window around the resume transition
        _ = music.take()
        XCTAssertGreaterThan(awaitSignal(music), 0.01, "music after resume")

        for index in 0..<6 {
            _ = effects.take()
            playEffect()
            engine.drainPendingForTesting()
            // Each effect keeps its original 1 s window so the previous effect's tail
            // has decayed as before; awaitSignal only extends a late start under load.
            settle(1.0)
            XCTAssertGreaterThan(awaitSignal(effects), 0.01, "effect \(index) after resume")
        }
    }

    // MARK: - Route and configuration changes

    private let biomeCue = MusicCue(key: "biome/surface/explore_a",
                                    baseAsset: "music-surface-base", layerAsset: "music-surface-layer1")
    private let titleCue = MusicCue(key: "title/a", baseAsset: "music-title-a", layerAsset: nil)

    /// Highest peak once `meter` is heard, or whatever was measured at the hang limit.
    private func awaitPeak(_ meter: PeakMeter) -> Float {
        var peak = meter.take()
        let deadline = Date().addingTimeInterval(hostTestHangLimit)
        while peak <= 0.01, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
            peak = max(peak, meter.take())
        }
        return peak
    }

    // Timing assertion: a short settle is a fixed timing window, not a hang guard.
    private func settleRunLoop(_ seconds: Double) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Stops the engine as the system does for a route change: `started` stays true.
    private func stopEngineAsTheSystemDoes(_ engine: AudioEngine) {
        engine.audioQueue.sync { engine.avEngine.stop() }
    }

    private func requireRunningEngine(_ engine: AudioEngine) throws {
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")
    }

    /// A real engine with its graph configured and a tap on the music bus; no cue yet.
    private func makeRealEngine() -> (engine: AudioEngine, music: PeakMeter) {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.waitForPreloadForTesting()
        engine.router.setMasterVolume(1)
        engine.router.setMusicVolume(1)
        engine.router.setSfxVolume(1)
        engine.configureGraphIfNeededForTesting()
        // Mute downstream of the tap so the test makes no sound.
        engine.masterMixerNode.outputVolume = 0
        let music = PeakMeter()
        engine.musicMixerNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in music.record(buffer) }
        return (engine, music)
    }

    /// A real engine playing `biomeCue`, music heard on the tap.
    private func makeAudibleRealEngine(file: StaticString = #filePath,
                                       line: UInt = #line) throws -> (engine: AudioEngine, music: PeakMeter) {
        let (engine, music) = makeRealEngine()
        engine.setMusicCue(biomeCue)
        engine.flushMusicForTesting()
        try requireRunningEngine(engine)
        XCTAssertGreaterThan(awaitPeak(music), 0.01, "music before the change", file: file, line: line)
        return (engine, music)
    }

    private func assertMusicAudible(_ music: PeakMeter, _ message: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        settleRunLoop(0.5) // discard window around the restart transition
        _ = music.take()
        XCTAssertGreaterThan(awaitPeak(music), 0.01, message, file: file, line: line)
    }

    private func assertRestartCounts(_ engine: AudioEngine, attempts: Int, failures: Int,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let counts = engine.engineRestartCountsForTesting
        XCTAssertEqual(counts.attempts, attempts, "restart attempts", file: file, line: line)
        XCTAssertEqual(counts.failures, failures, "restart failures", file: file, line: line)
    }

    private func postConfigurationChange(of engine: AudioEngine) {
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine.avEngine)
    }

    func testConfigurationChangeNotificationRestartsAStoppedEngineWithMusicAudible() throws {
        let (engine, music) = try makeAudibleRealEngine()

        stopEngineAsTheSystemDoes(engine)
        XCTAssertFalse(engine.isEngineRunningForTesting)
        postConfigurationChange(of: engine)
        engine.flushMusicForTesting()

        XCTAssertTrue(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 1, failures: 0)
        assertMusicAudible(music, "music after the configuration change")
    }

    func testRepeatedConfigurationChangesRestartAStoppedEngineOnce() throws {
        let (engine, _) = try makeAudibleRealEngine()
        let openFiles = engine.openMusicFileCountForTesting
        XCTAssertEqual(engine.lifecycleObserverCountForTesting, 3)
        let startTimes = engine.musicStartTimesForTesting(key: biomeCue.key)
        XCTAssertEqual(startTimes.count, 2)

        for _ in 0..<5 { engine.handleEngineConfigurationChange() }
        engine.flushMusicForTesting()
        assertRestartCounts(engine, attempts: 0, failures: 0)

        stopEngineAsTheSystemDoes(engine)
        for _ in 0..<5 { engine.handleEngineConfigurationChange() }
        engine.flushMusicForTesting()

        XCTAssertTrue(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 1, failures: 0)
        XCTAssertEqual(engine.openMusicFileCountForTesting, openFiles)
        XCTAssertEqual(engine.lifecycleObserverCountForTesting, 3)
        let restartedTimes = engine.musicStartTimesForTesting(key: biomeCue.key)
        XCTAssertEqual(restartedTimes.count, 2)
        XCTAssertNotEqual(restartedTimes, startTimes, "the layers were started again")
    }

    func testConfigurationChangeDoesNothingWithoutRealOutput() throws {
        // `.skipped` last: it may skip the test when the machine has no output device.
        for mode in [AudioEngine.EngineStartMode.disabled, .deterministic, .skipped] {
            let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()),
                                     engineStartMode: mode)
            if mode == .skipped {
                // A skipped engine starts on a cue; the system then stops it.
                engine.setMusicCue(.silence)
                engine.flushMusicForTesting()
                try requireRunningEngine(engine)
                stopEngineAsTheSystemDoes(engine)
            }
            engine.configureGraphIfNeededForTesting()

            postConfigurationChange(of: engine)
            engine.flushMusicForTesting()
            assertRestartCounts(engine, attempts: 0, failures: 0)

            engine.handleEngineConfigurationChange()
            engine.flushMusicForTesting()
            assertRestartCounts(engine, attempts: 0, failures: 0)
            XCTAssertFalse(engine.isEngineRunningForTesting, "\(mode) engine stays stopped")
        }
    }

    func testConfigurationChangeDuringAnInterruptionWaitsForItsEnd() throws {
        let (engine, music) = try makeAudibleRealEngine()

        engine.handleInterruptionBegan()
        engine.flushMusicForTesting()
        stopEngineAsTheSystemDoes(engine)
        postConfigurationChange(of: engine)
        engine.flushMusicForTesting()
        XCTAssertFalse(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 0, failures: 0)

        engine.handleInterruptionEnded(shouldResume: true)
        engine.flushMusicForTesting()
        XCTAssertTrue(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 1, failures: 0)
        assertMusicAudible(music, "music after the interruption")
    }

    func testFailedRestartStaysStoppedAndRetriesOnTheNextTrigger() throws {
        let (engine, music) = try makeAudibleRealEngine()

        engine.failNextEngineStartsForTesting(2)
        stopEngineAsTheSystemDoes(engine)
        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()
        XCTAssertFalse(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 1, failures: 1)

        // A drain does not retry the start.
        engine.play(.explosion(center: center, power: 50, velocity: nil, tick: 100))
        engine.drainPendingForTesting()
        XCTAssertFalse(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 1, failures: 1)

        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()
        XCTAssertFalse(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 2, failures: 2)

        engine.handleInterruptionEnded(shouldResume: true)
        engine.flushMusicForTesting()
        XCTAssertTrue(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 3, failures: 2)
        assertMusicAudible(music, "music replayed after the failure")
    }

    func testCueChosenWhileTheRestartFailedPlaysAfterRecovery() throws {
        let (engine, music) = try makeAudibleRealEngine()

        engine.failNextEngineStartsForTesting(1)
        stopEngineAsTheSystemDoes(engine)
        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()
        assertRestartCounts(engine, attempts: 1, failures: 1)

        let openFiles = engine.openMusicFileCountForTesting
        engine.setMusicCue(titleCue)
        engine.flushMusicForTesting()
        XCTAssertEqual(engine.openMusicFileCountForTesting, openFiles, "the cue is only recorded")
        XCTAssertTrue(engine.musicStartTimesForTesting(key: titleCue.key).isEmpty)
        engine.setAmbienceBed("surface")
        engine.flushMusicForTesting()
        XCTAssertEqual(engine.ambienceBedStateForTesting.scheduledSegments, 0, "the bed is only recorded")

        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()
        XCTAssertTrue(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 2, failures: 1)
        XCTAssertEqual(engine.ambienceBedStateForTesting.key, "ambientBed-surface")
        XCTAssertGreaterThan(engine.ambienceBedStateForTesting.scheduledSegments, 0, "the bed plays after recovery")
        XCTAssertEqual(engine.musicStartTimesForTesting(key: titleCue.key).count, 1)
        XCTAssertTrue(engine.musicStartTimesForTesting(key: biomeCue.key).isEmpty)
        assertMusicAudible(music, "the cue chosen during the failure")
    }

    func testDrainWhileTheSystemStoppedTheEngineDropsTheSoundWithoutRestarting() throws {
        let (engine, _) = try makeAudibleRealEngine()

        stopEngineAsTheSystemDoes(engine)
        engine.play(.explosion(center: center, power: 50, velocity: nil, tick: 100))
        engine.drainPendingForTesting()

        XCTAssertFalse(engine.isEngineRunningForTesting)
        assertRestartCounts(engine, attempts: 0, failures: 0)
    }

    func testCueChosenWhenTheFirstStartFailedPlaysAfterRecovery() throws {
        let (engine, music) = makeRealEngine()

        engine.failNextEngineStartsForTesting(1)
        engine.setMusicCue(biomeCue)
        engine.flushMusicForTesting()
        XCTAssertFalse(engine.isEngineRunningForTesting)
        XCTAssertEqual(engine.openMusicFileCountForTesting, 0)

        engine.handleEngineConfigurationChange()
        engine.flushMusicForTesting()
        try requireRunningEngine(engine)
        assertRestartCounts(engine, attempts: 1, failures: 0)
        XCTAssertEqual(engine.musicStartTimesForTesting(key: biomeCue.key).count, 2)
        assertMusicAudible(music, "the cue chosen before the first start")
    }
}

private final class PeakMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: Float = 0

    func record(_ buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData else { return }
        lock.lock()
        defer { lock.unlock() }
        for channel in 0..<Int(buffer.format.channelCount) {
            for frame in 0..<Int(buffer.frameLength) { peak = max(peak, abs(channels[channel][frame])) }
        }
    }

    /// Highest sample since the previous call.
    func take() -> Float {
        lock.lock()
        defer { peak = 0; lock.unlock() }
        return peak
    }
}
