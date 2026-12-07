import XCTest
@testable import Noirpx

final class PendingQueuePriorityTests: XCTestCase {

    private func makeEngine() -> AudioEngine {
        AudioEngine(router: AudioRouter(storage: InMemoryAudioSettingsStorage()), engineStartMode: .skipped)
    }

    func testOverflowDropsOldestLowestPriority() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        // Disable drain to inspect queue before drain runs
        engine.setDrainEnabled(false)

        // Fill queue to capacity with materialContact (low priority = 10)
        for i in 0..<AudioEngine.pendingCap {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 0), intensity: 255, tick: UInt64(i)))
        }

        // Add one high-priority explosionHigh (priority 100)
        engine.play(.explosion(center: CellPosition(x: 100, y: 100), radius: 5, intensity: 1.0, tick: UInt64(AudioEngine.pendingCap)))

        // Add 10 more materialContact (should trigger overflow)
        for i in 0..<10 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: 200 + i, y: 0), intensity: 255, tick: UInt64(AudioEngine.pendingCap + 1 + i)))
        }

        // Queue should still be at cap
        XCTAssertEqual(engine.pendingCount, AudioEngine.pendingCap, "Queue should remain at capacity after overflow")

        // The dropped items should be the oldest LOWEST priority items (materialContact)
        // The explosionHigh should be preserved
        let items = engine.pendingItems
        let explosionCount = items.filter { $0.soundID == .explosionHigh }.count
        XCTAssertEqual(explosionCount, 1, "High-priority explosion should be preserved")

        // Verify oldest materialContact items were dropped (not the explosion)
        // We can't easily check exact indices without more introspection, but we can verify
        // that we have the expected composition
        let materialContactCount = items.filter { $0.soundID == .materialContact }.count
        XCTAssertEqual(materialContactCount, AudioEngine.pendingCap - 1, "Should have pendingCap-1 materialContact items (oldest dropped)")
    }

    func testOverflowWithMultiplePriorities() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        engine.setDrainEnabled(false)

        // Add mix: 100 materialContact (10), 50 creatureHurt (50), 50 creatureDeath (80), 50 explosionLow (30)
        // Total = 250, under cap
        for i in 0..<100 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 0), intensity: 255, tick: UInt64(i)))
        }
        for i in 0..<50 {
            engine.play(.creatureHurt(creatureId: UInt64(i), position: CellPosition(x: i, y: 1), damage: 1, velocity: nil, kind: .crawler, tick: UInt64(100 + i)))
        }
        for i in 0..<50 {
            engine.play(.creatureDeath(creatureId: UInt64(i), position: CellPosition(x: i, y: 2), velocity: nil, kind: .crawler, tick: UInt64(150 + i)))
        }
        for i in 0..<50 {
            engine.play(.explosion(center: CellPosition(x: i, y: 3), radius: 2, intensity: 0.5, tick: UInt64(200 + i)))
        }

        XCTAssertEqual(engine.pendingCount, 250)

        // Now push 20 more materialContact (lowest priority) -> overflow 14 items
        for i in 0..<20 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: 300 + i, y: 0), intensity: 255, tick: UInt64(250 + i)))
        }

        // Should still be at cap
        XCTAssertEqual(engine.pendingCount, AudioEngine.pendingCap)

        // The dropped items should be the oldest LOWEST priority (materialContact from the first batch)
        let items = engine.pendingItems
        let materialContactCount = items.filter { $0.soundID == .materialContact }.count
        // We started with 100, added 20, dropped 14 oldest low-priority
        // But we need to be careful: the overflow window is 270-256=14 items from the oldest region
        // The first 14 items were materialContact (priority 10), so those should be dropped
        XCTAssertEqual(materialContactCount, 100 + 20 - 14, "Should have dropped 14 oldest materialContact items")
    }

    func testNoDropUnderCapacity() async throws {
        let engine = makeEngine()
        try await Task.sleep(nanoseconds: 200_000_000)

        engine.setDrainEnabled(false)

        // Add fewer than cap
        for i in 0..<100 {
            engine.play(.materialContact(material: .solid, secondaryMaterial: .sand, position: CellPosition(x: i, y: 0), intensity: 255, tick: UInt64(i)))
        }

        XCTAssertEqual(engine.pendingCount, 100)
    }
}
