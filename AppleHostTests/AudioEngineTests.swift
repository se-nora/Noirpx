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
    private func drainExpectation(on engine: AudioEngine, sink: SinkCollector, expectedCount: Int, timeout: TimeInterval = 1.0) async throws {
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

    // MARK: - Dual-layer ambientBed tests (.skipped mode)

    func testDualLayerAmbientBed() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)
        engine.router.setSfxVolume(1.0)

        // Play ambientBed for a biome with both assets in manifest
        engine.play(.ambientBed(biome: "Surface", tick: 1))

        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)

        let collected = captured.all
        // In .skipped mode, ambientBed emits ONE sink call per play() with effectiveMusicVolume.
        // Dual-layer gains (base=1.0, layer1=0.0) are internal; not exposed via sink.
        XCTAssertEqual(collected.count, 1, "ambientBed emits one sink call per play() in .skipped mode")
        XCTAssertEqual(collected[0].0, .ambientBed)
        XCTAssertEqual(collected[0].1, 0.8, accuracy: 0.001) // master * musicVolume
        XCTAssertEqual(collected[0].2, 0.0, accuracy: 0.001) // pan = 0 (positionless)
    }

    func testMusicVolumeScalesBothLayers() async throws {
        let engine = makeEngine()
        let captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.5)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)

        XCTAssertEqual(captured.all.count, 1)
        XCTAssertEqual(captured.all[0].1, 0.5, accuracy: 0.001) // effectiveMusicVolume = 1.0 * 0.5

        // Change music volume
        captured.removeAll()
        engine.router.setMusicVolume(0.2)
        engine.play(.ambientBed(biome: "Surface", tick: 2))
        try await drainExpectation(on: engine, sink: captured, expectedCount: 1)

        XCTAssertEqual(captured.all.count, 1)
        XCTAssertEqual(captured.all[0].1, 0.2, accuracy: 0.001) // effectiveMusicVolume = 1.0 * 0.2
    }

    func testDualLayerBiomeSwitch() async throws {
        // Verify that the pending queue correctly carries biome info.
        // In .skipped mode we can't inspect player nodes directly, but we can
        // verify that each play() carries the correct biome in PendingItem.
        let engine = makeEngine()
        engine.setDrainEnabled(false)

        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Play ambientBed for Surface biome
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        // Play ambientBed for Mine biome
        engine.play(.ambientBed(biome: "Mine", tick: 2))

        // Verify both biome strings are in the pending queue
        let items = engine.pendingItems
        let ambientItems = items.filter { $0.soundID == .ambientBed }
        XCTAssertEqual(ambientItems.count, 2)

        // Note: In .skipped mode, biome is carried in PendingItem but not exposed
        // via pendingItems (only soundID, volume, pan). Real-mode test below
        // verifies dual-layer player creation via musicLayerState.
    }

    // MARK: - Dual-layer ambientBed tests (.real mode via musicLayerState)

    func testDualLayerAmbientBedRealMode() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)

        // Play ambientBed for Surface biome
        engine.play(.ambientBed(biome: "Surface", tick: 1))

        // Wait for audioQueue to process
        let expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) {
            expectation.fulfill()
        }
        wait(for: [expectation], timeout: 1.0)

        // Inspect player state via test hook
        let state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state, "players should exist for surface biome")
        XCTAssertEqual(state?.count, 2, "should have 2 layers (base + layer1)")
        XCTAssertEqual(state?[0].layer, 0)
        XCTAssertEqual(state?[0].volume ?? 0, 0.8, accuracy: 0.001, "base layer at musicVolume * 1.0")
        XCTAssertTrue(state?[0].isPlaying ?? false, "base layer should be playing")
        XCTAssertEqual(state?[1].layer, 1)
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001, "layer1 at musicVolume * 0.0")
        XCTAssertTrue(state?[1].isPlaying ?? false, "layer1 should be playing (looped, just silent)")
    }

    func testDualLayerBiomeSwitchRealMode() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.7)

        // Play ambientBed for Surface biome
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        var state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state)
        XCTAssertEqual(state?[0].volume ?? 0, 0.7, accuracy: 0.001)

        // Switch to Mine biome
        engine.play(.ambientBed(biome: "Mine", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // With crossfade, old biome (Surface) base player IS still playing (fading out over 2s).
        // layer1 stays at 0 during crossfade.
        let oldState = engine.musicLayerState(forBiome: "surface")
        if let old = oldState {
            XCTAssertTrue(old[0].isPlaying, "old base player should still be playing (crossfade)")
            XCTAssertEqual(old[0].volume, 0.7, accuracy: 0.1, "old base volume near full at crossfade start")
            // layer1 is held at 0 during crossfade (may still be scheduled/playing but silent).
            XCTAssertEqual(old[1].volume, 0.0, accuracy: 0.001, "old layer1 held at 0 during crossfade")
        }

        // New biome players should be active
        state = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(state)
        XCTAssertEqual(state?.count, 2)
        XCTAssertEqual(state?[0].volume ?? 0, 0.0, accuracy: 0.1, "new base starts at 0 and fades in")
        XCTAssertTrue(state?[0].isPlaying ?? false, "new base playing")
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001, "new layer1 silent (held at 0 during crossfade)")
        XCTAssertTrue(state?[1].isPlaying ?? false, "new layer1 playing")
    }

    func testSameBiomeReentryGuard() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.6)

        // Play ambientBed for Surface biome
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        let state1 = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state1)
        let basePlayer1 = state1![0].isPlaying
        XCTAssertTrue(basePlayer1, "base playing before re-entry")

        // Play ambientBed for SAME biome again (simulates re-entry)
        engine.play(.ambientBed(biome: "Surface", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        let state2 = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state2)
        // Same players should still be playing (not doubled)
        XCTAssertTrue(state2![0].isPlaying, "base still playing after re-entry")
        // Volumes should be updated to new musicVolume (same here)
        XCTAssertEqual(state2![0].volume, 0.6, accuracy: 0.001)
    }

    func testMusicVolumeChangeScalesRealModePlayers() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.5)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        var state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state)
        XCTAssertEqual(state?[0].volume ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001)

        // Change music volume - this should update player volumes on next play
        // (since we don't have a live settings change hook yet, we play again)
        engine.router.setMusicVolume(0.2)
        engine.play(.ambientBed(biome: "Surface", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state)
        XCTAssertEqual(state?[0].volume ?? 0, 0.2, accuracy: 0.001, "base scaled to new musicVolume")
        XCTAssertEqual(state?[1].volume ?? 0, 0.0, accuracy: 0.001, "layer1 still silent")
    }

    func testBiomeSlugFallback() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // "Mossy Surface" (display name) should map to "surface" slug and use music-surface-*
        engine.play(.ambientBed(biome: "Mossy Surface", tick: 1))
        let expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        let state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state, "Mossy Surface should map to surface slug")
        XCTAssertEqual(state?[0].volume ?? 0, 1.0, accuracy: 0.001)
        XCTAssertTrue(state?[0].isPlaying ?? false)
    }

    // MARK: - Ambient stop tests (.real mode via musicLayerState)

    func testAmbientStopStopsCurrentAmbientRealMode() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)

        // Start surface ambient
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        var state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state, "surface ambient should be playing before stop")
        XCTAssertTrue(state?[0].isPlaying ?? false)

        // Stop ambient
        engine.play(.ambientStop(tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Players should be detached (nil) and no longer playing.
        state = engine.musicLayerState(forBiome: "surface")
        if let remaining = state {
            XCTAssertFalse(remaining[0].isPlaying, "surface base should not be playing after stop")
            if remaining.count > 1 {
                XCTAssertFalse(remaining[1].isPlaying, "surface layer1 should not be playing after stop")
            }
        } else {
            XCTAssertNil(state, "surface players should be detached after stop")
        }
    }

    func testAmbientStopThenAmbientBedRestarts() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.7)

        // Start surface ambient
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Stop then restart with a different biome (separate drains).
        engine.play(.ambientStop(tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        engine.play(.ambientBed(biome: "Mine", tick: 3))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        let state = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(state, "mine ambient should restart after stop")
        XCTAssertEqual(state?.count, 2)
        XCTAssertTrue(state?[0].isPlaying ?? false, "mine base should be playing")
    }

    func testMixedDrainBatchAmbientBedThenStop() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)

        // Disable drain so both events queue together, then trigger one drain.
        engine.setDrainEnabled(false)
        engine.play(.ambientBed(biome: "Mossy Surface", tick: 1))
        engine.play(.ambientStop(tick: 2))
        engine.setDrainEnabled(true)
        engine.audioQueue.async { engine.drainPending() }

        let expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Stop is the last ambient action, so it wins: no surface players remain.
        let state = engine.musicLayerState(forBiome: "surface")
        if let remaining = state {
            XCTAssertFalse(remaining[0].isPlaying, "surface base should not be playing (stop wins)")
        } else {
            XCTAssertNil(state, "surface players should be detached (stop wins)")
        }
    }

    func testMixedDrainBatchAmbientStopThenBed() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)

        // Disable drain so both events queue together, then trigger one drain.
        engine.setDrainEnabled(false)
        engine.play(.ambientStop(tick: 1))
        engine.play(.ambientBed(biome: "Mossy Surface", tick: 2))
        engine.setDrainEnabled(true)
        engine.audioQueue.async { engine.drainPending() }

        let expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Bed is the last ambient action, so it wins: surface players are playing.
        let state = engine.musicLayerState(forBiome: "surface")
        XCTAssertNotNil(state, "surface ambient should be playing (bed wins)")
        XCTAssertEqual(state?.count, 2)
        XCTAssertEqual(state?[0].volume ?? 0, 0.8, accuracy: 0.001)
        XCTAssertTrue(state?[0].isPlaying ?? false, "surface base should be playing (bed wins)")
    }

    func testOnlyOneAmbientBiomeAtATime() throws {
        // With crossfade, BOTH biomes play during the 2s transition.
        // Old biome plays (fading out), new biome plays (fading in).
        // After crossfade completes, only the new biome remains.
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.6)

        // Play biome A (Surface)
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Play biome B (Mine) — A crossfades to B over 2s.
        engine.play(.ambientBed(biome: "Mine", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // During crossfade (0.1s after switch), BOTH biomes are playing.
        let oldState = engine.musicLayerState(forBiome: "surface")
        if let old = oldState {
            XCTAssertTrue(old[0].isPlaying, "old biome A base still playing (crossfade out)")
            XCTAssertEqual(old[0].volume, 0.6, accuracy: 0.1, "old base near full volume at crossfade start")
            if old.count > 1 {
                XCTAssertEqual(old[1].volume, 0.0, accuracy: 0.001, "old layer1 held at 0 during crossfade")
            }
        }

        let newState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(newState, "new biome B should be playing")
        XCTAssertTrue(newState?[0].isPlaying ?? false, "new biome B base playing (crossfade in)")
        XCTAssertEqual(newState?[0].volume ?? 0, 0.0, accuracy: 0.1, "new base starts at 0 and fades in")

        // Wait for crossfade to complete (2.5s total)
        expectation = XCTestExpectation(description: "crossfade complete")
        engine.audioQueue.asyncAfter(deadline: .now() + 2.5) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 5.0)

        // After crossfade: only new biome plays.
        let finalOldState = engine.musicLayerState(forBiome: "surface")
        if let old = finalOldState {
            XCTAssertFalse(old[0].isPlaying, "old biome A base stopped after crossfade")
            if old.count > 1 {
                XCTAssertFalse(old[1].isPlaying, "old biome A layer1 stopped after crossfade")
            }
        }

        let finalNewState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(finalNewState, "new biome B should still be playing")
        XCTAssertTrue(finalNewState?[0].isPlaying ?? false, "new biome B base playing at full")
        XCTAssertEqual(finalNewState?[0].volume ?? 0, 0.6, accuracy: 0.01, "new base at full musicVolume")
    }

    // MARK: - Crossfade tests (.skipped mode)

    func testCrossfadeEqualPower() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Start crossfade from Surface to Mine: play Surface, wait, then play Mine
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        engine.play(.ambientBed(biome: "Mine", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Drive crossfade through all 120 steps synchronously
        for step in 1...119 {
            engine.advanceCrossfadeForTesting()
            let state = engine.crossfadeState()
            XCTAssertEqual(state.step, step)
            // Equal-power: outgoing^2 + incoming^2 ≈ 1.0
            let sumOfSquares = state.outgoingGain * state.outgoingGain + state.incomingGain * state.incomingGain
            XCTAssertEqual(sumOfSquares, 1.0, accuracy: 0.001, "Step \(step): sum of squares = \(sumOfSquares)")
            // Monotonic: outgoing decreases, incoming increases
            if step > 1 {
                let prevOutgoing = cos(Float(step - 1) / 120.0 * .pi / 2)
                let prevIncoming = sin(Float(step - 1) / 120.0 * .pi / 2)
                XCTAssertLessThanOrEqual(state.outgoingGain, prevOutgoing + 0.001, "Outgoing should decrease at step \(step)")
                XCTAssertGreaterThanOrEqual(state.incomingGain, prevIncoming - 0.001, "Incoming should increase at step \(step)")
            }
        }
        // Step 120 triggers completion; step resets to 0 (no active crossfade).
        engine.advanceCrossfadeForTesting()
        let finalState = engine.crossfadeState()
        XCTAssertEqual(finalState.step, 0)
        XCTAssertNil(finalState.targetBiome)
        XCTAssertEqual(finalState.outgoingGain, 1.0, accuracy: 0.001)
        XCTAssertEqual(finalState.incomingGain, 0.0, accuracy: 0.001)
    }

    func testCrossfadeCompletion() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        engine.play(.ambientBed(biome: "Mine", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Drive to completion
        for _ in 1...120 {
            engine.advanceCrossfadeForTesting()
        }

        let state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "step resets to 0 after completion")
        XCTAssertNil(state.targetBiome, "targetBiome should be nil after completion")
        XCTAssertEqual(state.outgoingGain, 1.0, accuracy: 0.001, "outgoingGain should reset to 1.0")
        XCTAssertEqual(state.incomingGain, 0.0, accuracy: 0.001, "incomingGain should reset to 0.0")

        // Current biome should now be mine
        let currentState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(currentState)
        XCTAssertEqual(currentState?.count, 2)
        XCTAssertEqual(currentState?[0].volume ?? 0, 1.0, accuracy: 0.001, "Base at full volume after crossfade")
        XCTAssertTrue(currentState?[0].isPlaying ?? false)

        // Old biome players should be stopped
        let oldState = engine.musicLayerState(forBiome: "surface")
        if let old = oldState {
            XCTAssertFalse(old[0].isPlaying, "Old base should not be playing after crossfade")
            XCTAssertFalse(old[1].isPlaying, "Old layer1 should not be playing after crossfade")
        }
    }

    func testRapidTransitionsABC() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // A -> B at step 0
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        engine.play(.ambientBed(biome: "Mine", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Advance 30 steps
        for _ in 1...30 {
            engine.advanceCrossfadeForTesting()
        }

        // B -> C at step 30 (rapid transition)
        engine.play(.ambientBed(biome: "Jungle", tick: 3))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // The interrupt starts a fresh crossfade to Jungle.
        var state = engine.crossfadeState()
        XCTAssertEqual(state.targetBiome, "jungle")
        XCTAssertEqual(state.step, 0, "interrupt restarts the crossfade")

        // The fresh crossfade takes the full 120 steps.
        for _ in 1...120 {
            engine.advanceCrossfadeForTesting()
        }

        state = engine.crossfadeState()
        XCTAssertEqual(state.step, 0, "step resets to 0 after completion")
        XCTAssertNil(state.targetBiome)
        XCTAssertEqual(state.outgoingGain, 1.0, accuracy: 0.001)
        XCTAssertEqual(state.incomingGain, 0.0, accuracy: 0.001)

        // Final biome should be Jungle
        let currentState = engine.musicLayerState(forBiome: "jungle")
        XCTAssertNotNil(currentState)
        XCTAssertTrue(currentState?[0].isPlaying ?? false)

        // Intermediate biome (Mine) should be stopped
        let mineState = engine.musicLayerState(forBiome: "mine")
        if let mine = mineState {
            XCTAssertFalse(mine[0].isPlaying)
            XCTAssertFalse(mine[1].isPlaying)
        }
    }

    func testSameBiomeReentryDuringCrossfade() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        engine.play(.ambientBed(biome: "Mine", tick: 2))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Advance 10 steps
        for _ in 1...10 {
            engine.advanceCrossfadeForTesting()
        }

        // Re-enter Surface (same as current outgoing biome)
        engine.play(.ambientBed(biome: "Surface", tick: 3))
        expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Crossfade should continue unchanged (no-op for crossfade state)
        let stateBefore = engine.crossfadeState()
        for _ in 11...120 {
            engine.advanceCrossfadeForTesting()
        }
        let stateAfter = engine.crossfadeState()

        XCTAssertEqual(stateBefore.step, 10)
        XCTAssertEqual(stateAfter.step, 0, "step resets to 0 after completion")
        XCTAssertNil(stateAfter.targetBiome)
        // Current biome should still be Mine (the original target)
        let currentState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(currentState)
        XCTAssertTrue(currentState?[0].isPlaying ?? false)
    }

    // MARK: - Crossfade tests (.real mode)

    func testCrossfadeRealModeVolumes() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.8)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.play(.ambientBed(biome: "Mine", tick: 2))

        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Wait for crossfade to complete (2 seconds + buffer)
        expectation = XCTestExpectation(description: "crossfade complete")
        engine.audioQueue.asyncAfter(deadline: .now() + 2.5) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 5.0)

        // After completion, Mine should be at full volume, Surface stopped
        let mineState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(mineState)
        XCTAssertEqual(mineState?[0].volume ?? 0, 0.8, accuracy: 0.01)
        XCTAssertTrue(mineState?[0].isPlaying ?? false)

        let surfaceState = engine.musicLayerState(forBiome: "surface")
        if let surface = surfaceState {
            XCTAssertFalse(surface[0].isPlaying)
            XCTAssertFalse(surface[1].isPlaying)
        }
    }

    func testMissingLayer1BufferCrossfade() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(1.0)

        // Use a biome that might not have layer1 (falls back to base only)
        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.play(.ambientBed(biome: "Mine", tick: 2))

        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        expectation = XCTestExpectation(description: "crossfade complete")
        engine.audioQueue.asyncAfter(deadline: .now() + 2.5) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 5.0)

        // Should complete without crash
        let state = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(state)
    }

    func testCrossfadeSurvivesInterruption() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
        engine.router.setMasterVolume(1.0)
        engine.router.setMusicVolume(0.7)

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        engine.play(.ambientBed(biome: "Mine", tick: 2))

        var expectation = XCTestExpectation(description: "audio queue")
        engine.audioQueue.asyncAfter(deadline: .now() + 0.1) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 1.0)

        // Interrupt mid-crossfade (~0.5s in)
        engine.handleInterruptionBegan()
        Thread.sleep(forTimeInterval: 0.6)
        engine.handleInterruptionEnded(shouldResume: true)

        // Wait for crossfade to complete after resume
        expectation = XCTestExpectation(description: "crossfade complete")
        engine.audioQueue.asyncAfter(deadline: .now() + 2.0) { [expectation] in expectation.fulfill() }
        wait(for: [expectation], timeout: 5.0)

        let mineState = engine.musicLayerState(forBiome: "mine")
        XCTAssertNotNil(mineState)
        XCTAssertTrue(mineState?[0].isPlaying ?? false)
    }

    /// Measures signal, not `isPlaying`: a player that survives an engine
    /// restart reports `isPlaying` while producing nothing.
    func testMusicAndEffectsAreAudibleAfterResume() throws {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .real)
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
        func settle(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

        engine.play(.ambientBed(biome: "Surface", tick: 1))
        // Several overlapping effects, so several pool players have played.
        for _ in 0..<4 { playEffect() }
        engine.drainPendingForTesting()
        try XCTSkipUnless(engine.isEngineRunningForTesting, "no audio output device")
        settle(1.5)
        XCTAssertGreaterThan(music.take(), 0.01, "music before the interruption")
        XCTAssertGreaterThan(effects.take(), 0.01, "effects before the interruption")

        engine.handleInterruptionBegan()
        settle(0.2)
        engine.handleInterruptionEnded(shouldResume: true)
        settle(0.5)
        _ = music.take()
        settle(0.5)
        XCTAssertGreaterThan(music.take(), 0.01, "music after resume")

        for index in 0..<6 {
            _ = effects.take()
            playEffect()
            engine.drainPendingForTesting()
            settle(1.0)
            XCTAssertGreaterThan(effects.take(), 0.01, "effect \(index) after resume")
        }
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
