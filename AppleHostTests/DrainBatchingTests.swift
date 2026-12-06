import XCTest
@testable import Noirpx

final class DrainBatchingTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        return engine
    }

    func testDrainScheduledOncePerTick() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var drainCount = 0
        engine.mixerSink = { trace in
            // Count unique ticks in traces
        }

        // We'll use the internal drainTick counter via reflection or a test hook
        // Instead, let's verify by checking that mixerSink is called with same tick for burst

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Burst 100 play() calls in a row (simulating one tick's events)
        for i in 0..<100 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 0), intensity: 255, tick: UInt64(i)))
        }

        // Wait for async drain to complete
        try await Task.sleep(nanoseconds: 100_000_000) // 100 ms

        // All items should have been drained in a single batch (same tick)
        XCTAssertEqual(tracesByTick.count, 1, "All events in a burst should drain in one batch (single tick)")
        let tick = tracesByTick.keys.first!
        XCTAssertEqual(tracesByTick[tick], 100, "All 100 events should be in the single batch")
    }

    func testMultipleTicksDrainSeparately() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Tick 1: 50 events
        for i in 0..<50 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 0), intensity: 255, tick: 1))
        }

        // Wait for drain
        try await Task.sleep(nanoseconds: 50_000_000)

        // Tick 2: 30 events
        for i in 0..<30 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 1), intensity: 255, tick: 2))
        }

        // Wait for drain
        try await Task.sleep(nanoseconds: 50_000_000)

        // Tick 3: 20 events
        for i in 0..<20 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 2), intensity: 255, tick: 3))
        }

        // Wait for drain
        try await Task.sleep(nanoseconds: 50_000_000)

        // Should have 3 separate batches (one per tick group)
        XCTAssertEqual(tracesByTick.count, 3, "Events from different ticks should drain in separate batches")
        XCTAssertEqual(tracesByTick[1], 50)
        XCTAssertEqual(tracesByTick[2], 30)
        XCTAssertEqual(tracesByTick[3], 20)
    }

    func testEmptyQueueNoDrain() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var drainCalled = false
        engine.mixerSink = { _ in drainCalled = true }

        // Don't play anything, just wait
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertFalse(drainCalled, "drainPending should not be called when queue is empty")
    }
}
