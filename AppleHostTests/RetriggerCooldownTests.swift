import XCTest
@testable import Noirpx

final class RetriggerCooldownTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        let engine = AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
        return engine
    }

    func testRetriggerCooldownSameBucket() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Same position (same bucket), tick 1
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 10), intensity: 255, tick: 1))
        
        // Same bucket, tick 2 (should be suppressed - cooldown active)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 10), intensity: 255, tick: 2))
        
        // Same bucket, tick 3 (suppressed)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 10), intensity: 255, tick: 3))
        
        // Same bucket, tick 4 (suppressed)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 10), intensity: 255, tick: 4))
        
        // Same bucket, tick 5 (allowed - cooldown expired after 4 ticks)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 10), intensity: 255, tick: 5))

        // Wait for drains
        try await Task.sleep(nanoseconds: 200_000_000)

        // Should have played at tick 1 and tick 5 only (2 plays)
        XCTAssertEqual(tracesByTick.count, 2, "Should have 2 drain batches (tick 1 and tick 5)")
        XCTAssertEqual(tracesByTick[1], 1, "First event at tick 1 should play")
        XCTAssertEqual(tracesByTick[5], 1, "Event at tick 5 should play (cooldown expired)")
        XCTAssertNil(tracesByTick[2], "Tick 2 should be suppressed")
        XCTAssertNil(tracesByTick[3], "Tick 3 should be suppressed")
        XCTAssertNil(tracesByTick[4], "Tick 4 should be suppressed")
    }

    func testRetriggerCooldownDifferentBucket() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Bucket (0,0) at tick 1
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 10), intensity: 255, tick: 1))
        
        // Bucket (1,0) at tick 1 - adjacent bucket, same tick (should play)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 26, y: 10), intensity: 255, tick: 1))
        
        // Bucket (0,1) at tick 1 - different bucket, same tick (should play)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 10, y: 26), intensity: 255, tick: 1))

        // Wait for drain
        try await Task.sleep(nanoseconds: 100_000_000)

        // All three should play (different buckets)
        XCTAssertEqual(tracesByTick.count, 1, "All in same tick batch")
        XCTAssertEqual(tracesByTick[1], 3, "All three different buckets should play at tick 1")
    }

    func testRetriggerCooldownNegativeCoords() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Negative coordinates - bucket (-1, -1)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: -10, y: -10), intensity: 255, tick: 1))
        
        // Same negative bucket, tick 2 (suppressed)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: -10, y: -10), intensity: 255, tick: 2))
        
        // Same negative bucket, tick 5 (allowed)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: -10, y: -10), intensity: 255, tick: 5))

        // Wait for drains
        try await Task.sleep(nanoseconds: 200_000_000)

        XCTAssertEqual(tracesByTick.count, 2)
        XCTAssertEqual(tracesByTick[1], 1)
        XCTAssertEqual(tracesByTick[5], 1)
        XCTAssertNil(tracesByTick[2])
    }

    func testCooldownCleanup() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Create many buckets to test cleanup logic
        // We'll create entries at tick 1, then advance to tick 100
        for x in 0..<100 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: x * 16, y: 0), intensity: 255, tick: 1))
        }

        // Wait for drain
        try await Task.sleep(nanoseconds: 100_000_000)

        // Now play at tick 100 - should trigger cleanup of stale entries (older than tick 100-64=36)
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 0, y: 0), intensity: 255, tick: 100))

        try await Task.sleep(nanoseconds: 100_000_000)

        // Should have 2 batches: tick 1 (100 events) and tick 100 (1 event)
        XCTAssertEqual(tracesByTick.count, 2)
        XCTAssertEqual(tracesByTick[1], 100)
        XCTAssertEqual(tracesByTick[100], 1)
    }

    func testCooldownCapTriggersClear() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        var tracesByTick: [UInt64: Int] = [:]
        engine.mixerSink = { trace in
            tracesByTick[trace.tick, default: 0] += 1
        }

        // Create more than 4096 entries by using many buckets
        // Each bucket gets one entry at tick 1
        for i in 0..<5000 {
            let x = (i % 100) * 16
            let y = (i / 100) * 16
            engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: x, y: y), intensity: 255, tick: 1))
        }

        try await Task.sleep(nanoseconds: 200_000_000)

        // Now play one more at tick 2 - cap should trigger clear
        engine.play(.materialContact(material: .solid, secondaryMaterial: .water, position: CellPosition(x: 0, y: 0), intensity: 255, tick: 2))

        try await Task.sleep(nanoseconds: 100_000_000)

        // Should have played at tick 1 and tick 2
        // The exact count at tick 1 may be capped but we verify both ticks executed
        XCTAssertTrue(tracesByTick[1] != nil && tracesByTick[1]! > 0)
        XCTAssertEqual(tracesByTick[2], 1)
    }
}
