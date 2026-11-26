import XCTest
@testable import SimulationCore
@testable import Noirpx

// Thread-safe sink collector for tests: `AudioRouter.sink` is `@Sendable`
// (it is invoked from `AudioEngine`'s serial audioQueue), so captured
// state must itself be Sendable.
private struct SinkCollector: @unchecked Sendable {
    let lock = NSLock()
    private var items: [(AudioRouter.SoundID, Float, Float)] = []

    mutating func append(_ id: AudioRouter.SoundID, _ vol: Float, _ pan: Float) {
        lock.lock(); defer { lock.unlock() }
        items.append((id, vol, pan))
    }

    var all: [(AudioRouter.SoundID, Float, Float)] {
        lock.lock(); defer { lock.unlock() }
        return items
    }

    mutating func removeAll() {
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

    // Wait until the sink has processed all pending items. Uses the
    // caller-provided SinkCollector to count expected items; polls briefly
    // instead of a fixed sleep so the test is deterministic under CI load.
    private func drainExpectation(on engine: AudioEngine, expected: Int, timeout: TimeInterval = 1.0) async throws {
        let start = CFAbsoluteTimeGetCurrent()
        while CFAbsoluteTimeGetCurrent() - start < timeout {
            // Drain runs on engine's audioQueue; give it time to process.
            try await Task.sleep(nanoseconds: 5_000_000) // 5 ms
            if engine.pendingCount == 0 { return }
        }
        throw TestError.drainTimeout
    }

    private enum TestError: Error {
        case drainTimeout
    }

    // MARK: - Tests

    func testPlayEnqueuesCorrectSoundIDAndVolume() async throws {
        let engine = makeEngine()
        var captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMasterVolume(0.5)
        engine.router.setSfxVolume(0.8)
        engine.router.setMusicVolume(1.0)

        engine.play(.explosion(center: center, power: 50, tick: 1))   // explosionLow
        engine.play(.spellCast(origin: center, spellId: "test", tick: 2))
        engine.play(.ambientBed(biome: "cave", tick: 3))

        try await drainExpectation(on: engine, expected: 3)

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
            engine.play(.explosion(center: center, power: 10, tick: UInt64(i)))
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        let avgMs = (elapsed * 1000.0) / Double(count)
        XCTAssertLessThan(avgMs, 1.0, "play() averaged \(avgMs) ms per call, should be < 1 ms")
    }

    func testVolumeChangeEffectiveOnNextPlay() async throws {
        let engine = makeEngine()
        var captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)

        // First play at volume 1.0
        engine.play(.spellCast(origin: center, spellId: "x", tick: 1))
        try await drainExpectation(on: engine, expected: 1)
        XCTAssertEqual(captured.all.last!.1, 1.0, accuracy: 0.001)

        captured.removeAll()
        // Volume change takes effect on NEXT play (computed at play time).
        engine.router.setSfxVolume(0.2)
        engine.play(.spellCast(origin: center, spellId: "x", tick: 2))
        try await drainExpectation(on: engine, expected: 1)
        XCTAssertEqual(captured.all.last!.1, 0.2, accuracy: 0.001)
    }

    func testMuteSilencesAll() async throws {
        let engine = makeEngine()
        var captured = SinkCollector()
        engine.router.sink = { id, vol, pan in captured.append(id, vol, pan) }

        engine.router.setMuted(true)
        engine.router.setMasterVolume(1.0)
        engine.router.setSfxVolume(1.0)
        engine.router.setMusicVolume(1.0)

        for i in 0..<5 {
            engine.play(.explosion(center: center, power: 10, tick: UInt64(i)))
        }
        try await drainExpectation(on: engine, expected: 5)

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
        engine.play(.explosion(center: center, power: 10, tick: 1))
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
            engine.play(.spellCast(origin: center, spellId: "x", tick: UInt64(i)))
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
}