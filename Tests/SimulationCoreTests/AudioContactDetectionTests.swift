import XCTest
@testable import SimulationCore

/// Tests for material contact audio detection at the single commit point in advance().
final class AudioContactDetectionTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }
    private func activeChunk(_ x: Int, _ y: Int) -> ChunkRegion { ChunkRegion(x: x...x, y: y...y) }
    private func cmd(_ tick: UInt64, _ pos: CellPosition, _ mat: Material) -> SimulationCommand {
        SimulationCommand(tick: tick, position: pos, material: mat)
    }

    private final class CountingPlayback: AudioPlayback, @unchecked Sendable {
        private var _events: [AudioEvent] = []
        private let lock = NSLock()
        var events: [AudioEvent] {
            lock.lock()
            defer { lock.unlock() }
            return _events
        }
        func play(_ event: AudioEvent) {
            lock.lock()
            _events.append(event)
            lock.unlock()
        }
        func clear() {
            lock.lock()
            _events.removeAll()
            lock.unlock()
        }
    }

    private func makeSimulation(schedule: SimulationSchedule = SimulationSchedule.scan) throws -> Simulation {
        Simulation(seed: 1, schedule: schedule)
    }

    // MARK: - One-off reactions

    func testLavaWaterProducesSteamEvent() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Enqueue lava and water for tick 1 - lava will fall into water creating steam
        try sim.enqueue(cmd(1, p(0, 0), .lava))
        try sim.enqueue(cmd(1, p(0, 1), .water))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .water)
        XCTAssertEqual(contacts[0].1, .lava)
        XCTAssertEqual(contacts[0].2, p(0, 1))
        XCTAssertEqual(contacts[0].3, 200)
    }

    func testAcidDissolvesSolidProducesEvent() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Enqueue acid above solid for tick 1 - acid falls and dissolves solid
        try sim.enqueue(cmd(1, p(0, 1), .acid))
        try sim.enqueue(cmd(1, p(0, 0), .solid))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .solid)
        XCTAssertEqual(contacts[0].1, .acid)
        XCTAssertEqual(contacts[0].2, p(0, 0))
        XCTAssertEqual(contacts[0].3, 180)
    }

    func testBloodSlimeProducesEvent() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Enqueue blood above slime for tick 1 - blood falls into slime
        try sim.enqueue(cmd(1, p(0, 1), .blood))
        try sim.enqueue(cmd(1, p(0, 0), .slime))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .blood)
        XCTAssertEqual(contacts[0].1, .slime)
        XCTAssertEqual(contacts[0].3, 160)
    }

    func testFireQuenchByWaterProducesEvent() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Enqueue fire and water for tick 1 - water turns to steam, fire quenched
        try sim.enqueue(cmd(1, p(0, 0), .fire))
        try sim.enqueue(cmd(1, p(0, 1), .water))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .water)
        XCTAssertEqual(contacts[0].1, .fire)
        XCTAssertEqual(contacts[0].3, 150)
    }

    func testMagicLiquidTransformProducesEvent() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Enqueue magic liquid above sand for tick 1
        try sim.enqueue(cmd(1, p(0, 1), .magicLiquid))
        try sim.enqueue(cmd(1, p(0, 0), .sand))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .sand)
        XCTAssertEqual(contacts[0].1, .magicLiquid)
        XCTAssertEqual(contacts[0].3, 140)
    }

    // MARK: - Priority tests

    func testPriorityOneOffBeforeSustainedFire() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Place burning fire (sustained) and lava+water (one-off) in same tick
        try sim.enqueue(cmd(1, p(0, 0), .fire))
        try sim.setThermalState(ThermalCellState(heat: 2000, isBurning: true, fireElapsed: 5), at: p(0, 0))
        try sim.enqueue(cmd(1, p(1, 1), .lava))
        try sim.enqueue(cmd(1, p(1, 2), .water))
        try sim.advance(activeChunks: ChunkRegion(x: 0...1, y: 0...1), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8, Bool)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                let isOneOff = !(m == .fire && s == .fire)
                return (m, s, p, i, isOneOff)
            }
            return nil
        }
        // One-off (lava+water) should emit; existing burning fire doesn't emit until rate limit
        XCTAssertEqual(contacts.count, 1)
        XCTAssertTrue(contacts[0].4) // one-off
    }

    func testPriorityCharacterDistance() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Two reactions at different distances from character
        try sim.enqueue(cmd(1, p(0, 1), .lava))
        try sim.enqueue(cmd(1, p(0, 2), .water))
        try sim.enqueue(cmd(1, p(100, 1), .lava))
        try sim.enqueue(cmd(1, p(100, 2), .water))
        try sim.advance(activeChunks: ChunkRegion(x: 0...6, y: 0...1), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        // Closer reaction (at x=0) should come first
        XCTAssertEqual(contacts.count, 2)
        XCTAssertEqual(contacts[0].2.x, 0)
        XCTAssertEqual(contacts[1].2.x, 100)
    }

    func testPriorityBucketOrder() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Two reactions in different buckets (y first, then x)
        try sim.enqueue(cmd(1, p(0, 1), .lava))
        try sim.enqueue(cmd(1, p(0, 2), .water))
        try sim.enqueue(cmd(1, p(0, 17), .lava))
        try sim.enqueue(cmd(1, p(0, 18), .water))
        try sim.advance(activeChunks: ChunkRegion(x: 0...0, y: 0...1), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        // Lower bucket Y first, then X (contact happens at water position where steam forms)
        XCTAssertEqual(contacts.count, 2)
        XCTAssertEqual(contacts[0].2.y, 2)
        XCTAssertEqual(contacts[1].2.y, 18)
    }

    func testPriorityPairOrder() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Same bucket, different pairs - lower primary rawValue first
        // acid(10) + solid(1) → primary=solid(1), secondary=acid(10)
        // lava(8) + water(3) → primary=water(3), secondary=lava(8)
        // solid(1) < water(3), so solid/acid comes first
        try sim.enqueue(cmd(1, p(0, 1), .acid))
        try sim.enqueue(cmd(1, p(0, 0), .solid))
        try sim.enqueue(cmd(1, p(2, 1), .lava))
        try sim.enqueue(cmd(1, p(2, 2), .water))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        // solid(1) < water(3), so solid/acid comes first
        XCTAssertEqual(contacts.count, 2)
        XCTAssertEqual(contacts[0].0, .solid)
        XCTAssertEqual(contacts[0].1, .acid)
        XCTAssertEqual(contacts[1].0, .water)
        XCTAssertEqual(contacts[1].1, .lava)
    }

    func testCap16DropsLowestPriority() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Create 17 reactions in different buckets, only 16 should be kept
        // Use x spacing of 16 to ensure each reaction is in a different bucket
        for i in 0..<17 {
            let x = i * 16
            try sim.enqueue(cmd(1, p(x, 1), .lava))
            try sim.enqueue(cmd(1, p(x, 2), .water))
        }
        try sim.advance(activeChunks: ChunkRegion(x: 0...16, y: 0...1), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 16, "Only 16 events should be kept")
    }

    func testDeduplicationSamePairSameBucket() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Two lava+water reactions in same bucket
        try sim.enqueue(cmd(1, p(0, 1), .lava))
        try sim.enqueue(cmd(1, p(0, 2), .water))
        try sim.enqueue(cmd(1, p(2, 1), .lava))
        try sim.enqueue(cmd(1, p(2, 2), .water))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        // Only one event per (pair, bucket)
        XCTAssertEqual(contacts.count, 1)
    }

    // MARK: - Sustained fire tests

    func testSustainedFireRateLimit() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Place burning fire - should emit at most once per 10 ticks
        try sim.enqueue(cmd(1, p(0, 0), .fire))
        try sim.setThermalState(ThermalCellState(heat: 2000, isBurning: true, fireElapsed: 5), at: p(0, 0))

        // Tick 1 - first emission
        mock.clear()
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))
        var contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1, "First tick should emit")

        // Tick 2-10 - should NOT emit (rate limited)
        for _ in 2...10 {
            mock.clear()
            try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))
            contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
                if case .materialContact(let m, let s, let p, let i, _) = event {
                    return (m, s, p, i)
                }
                return nil
            }
            XCTAssertEqual(contacts.count, 0, "Should not emit during rate limit")
        }

        // Tick 11 - should emit again
        mock.clear()
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))
        contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1, "Should emit after rate limit expires")
    }

    func testSustainedFireMaxInterval() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        // Place burning fire - should emit at least once per 30 ticks
        try sim.enqueue(cmd(1, p(0, 0), .fire))
        try sim.setThermalState(ThermalCellState(heat: 2000, isBurning: true, fireElapsed: 25), at: p(0, 0))

        mock.clear()
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))
        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1, "Should emit at max interval (30 ticks)")
    }

    // MARK: - Integration tests

    func testNoAudioPlaybackNoAllocation() throws {
        var sim = try makeSimulation()
        // No audioPlayback set - should not allocate or crash
        try sim.enqueue(cmd(1, p(0, 1), .lava))
        try sim.enqueue(cmd(1, p(0, 2), .water))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))
        // If we get here without crash, test passes
    }

    func testCharacterPositionNilTreatedAsDistant() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        try sim.enqueue(cmd(1, p(0, 1), .lava))
        try sim.enqueue(cmd(1, p(0, 2), .water))
        // Pass nil characterPosition - should be treated as very distant
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: nil)

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
    }

    func testInjectMaterialContactAudio() throws {
        var sim = try makeSimulation()
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        sim._injectMaterialContactAudio(primary: .lava, secondary: .water, position: p(5, 5), intensity: 123)
        // Advance to drain the injected candidate
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .lava)
        XCTAssertEqual(contacts[0].1, .water)
        XCTAssertEqual(contacts[0].2, p(5, 5))
        XCTAssertEqual(contacts[0].3, 123)
    }

    func testPhasedScheduleEmitsEvents() throws {
        var sim = try makeSimulation(schedule: .phased(workers: 2))
        let mock = CountingPlayback()
        sim.setAudioPlayback(mock)

        try sim.enqueue(cmd(1, p(0, 1), .lava))
        try sim.enqueue(cmd(1, p(0, 2), .water))
        try sim.advance(activeChunks: activeChunk(0, 0), characterPosition: p(0, 0))

        let contacts = mock.events.compactMap { event -> (Material, Material?, CellPosition, UInt8)? in
            if case .materialContact(let m, let s, let p, let i, _) = event {
                return (m, s, p, i)
            }
            return nil
        }
        XCTAssertEqual(contacts.count, 1)
        XCTAssertEqual(contacts[0].0, .water)
        XCTAssertEqual(contacts[0].1, .lava)
    }
}