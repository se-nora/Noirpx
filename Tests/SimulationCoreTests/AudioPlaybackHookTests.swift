import XCTest
@testable import SimulationCore

/// Mock AudioPlayback that records all calls for verification.
final class MockAudioPlayback: AudioPlayback, @unchecked Sendable {
    private(set) var calls: [AudioEvent] = []
    private let lock = NSLock()

    func play(_ event: AudioEvent) {
        lock.lock()
        calls.append(event)
        lock.unlock()
    }

    func recordedCalls() -> [AudioEvent] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    func reset() {
        lock.lock()
        calls.removeAll()
        lock.unlock()
    }
}

final class AudioPlaybackHookTests: XCTestCase {
    private func p(_ x: Int, _ y: Int) -> CellPosition { .init(x: x, y: y) }

    private func makeTestFootprint() -> SpellFootprint {
        SpellFootprint(id: "test", cells: [
            SpellFootprintCell(offset: p(0, 0), material: .fire, isPrimary: true)
        ])
    }

    func testExplosionEmitsAudioEvent() throws {
        var sim = Simulation(seed: 1)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        // Place sand to be destroyed by explosion
        sim.set(.sand, at: p(0, 0), thermal: .zero)

        // Apply explosion at tick 5
        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 200),
            tick: 5,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1, "Exactly one audio event should be emitted")

        if case .explosion(let center, let power, let velocity, let tick) = calls[0] {
            XCTAssertEqual(center, p(0, 0), "Explosion center should match")
            XCTAssertEqual(power, 200, "Explosion power should match input")
            XCTAssertEqual(tick, 5, "Explosion tick should match")
            XCTAssertEqual(velocity, CellVelocity.zero, "Explosion velocity should be zero")
        } else {
            XCTFail("Event should be .explosion case, got \(calls[0])")
        }
    }

    func testSpellCastEmitsAudioEvent() throws {
        var sim = Simulation(seed: 42)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        // Create a valid projectile blueprint with speed
        let footprint = makeTestFootprint()
        let blueprint = ProjectileBlueprint(
            id: "test_spell",
            name: "Test Spell",
            primaryMaterial: .fire,
            footprint: footprint,
            speed: 25600  // 100 cells/tick in Q8
        )

        // Cast spell from origin to target
        let origin = p(10, 10)
        let target = p(20, 10)
        let projectileId = sim.spawnProjectile(blueprint: blueprint, origin: origin, target: target)

        XCTAssertNotEqual(projectileId, 0, "Projectile should be created")

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1, "Exactly one audio event should be emitted for spell cast")

        if case .spellCast(let castOrigin, let spellId, let velocity, let tick) = calls[0] {
            XCTAssertEqual(castOrigin, origin, "Spell cast origin should match")
            XCTAssertEqual(spellId, "test_spell", "Spell ID should match blueprint")
            XCTAssertGreaterThanOrEqual(tick, 0, "Tick should be non-negative")
            XCTAssertEqual(velocity, CellVelocity(dx: 100, dy: 0), "Spell cast velocity should match projectile initial velocity")
        } else {
            XCTFail("Event should be .spellCast case, got \(calls[0])")
        }
    }

    func testAudioPlaybackIsNonBlocking() throws {
        var sim = Simulation(seed: 1)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        // Set up sand to be destroyed
        sim.set(.sand, at: p(0, 0), thermal: .zero)

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0

        // Apply explosion - this should return immediately without blocking
        let startTime = CFAbsoluteTimeGetCurrent()
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 200),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )
        let elapsed = CFAbsoluteTimeGetCurrent() - startTime

        // The call should complete very quickly (well under 1ms)
        // If it blocked on a semaphore or lock for any significant time,
        // this would fail. We just verify it's essentially instant.
        XCTAssertLessThan(elapsed, 0.01, "Audio playback call must be non-blocking (completed in <10ms)")

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1)

        // Verify call order: explosion event recorded
        if case .explosion(let center, let power, let velocity, let tick) = calls[0] {
            XCTAssertEqual(center, p(0, 0))
            XCTAssertEqual(power, 200)
            XCTAssertEqual(tick, 1)
            XCTAssertEqual(velocity, CellVelocity.zero)
        } else {
            XCTFail("Expected .explosion event")
        }
    }

    func testMultipleEventsRecordedInOrder() throws {
        var sim = Simulation(seed: 1)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        // Set up for explosion
        sim.set(.sand, at: p(0, 0), thermal: .zero)

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0

        // First explosion at tick 1
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 200),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // Second explosion at tick 2 (need new sand)
        sim.set(.sand, at: p(5, 5), thermal: .zero)
        explodedCells.removeAll()
        blastCellCount = 0
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(5, 5), radius: 2, power: 150),
            tick: 2,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // Spell cast at tick 3
        let footprint = makeTestFootprint()
        let blueprint = ProjectileBlueprint(
            id: "spell_2",
            name: "Spell Two",
            primaryMaterial: .fire,
            footprint: footprint,
            speed: 25600  // 100 cells/tick in Q8
        )
        _ = sim.spawnProjectile(blueprint: blueprint, origin: p(10, 10), target: p(20, 20))

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 3, "Should have 3 events in order")

        // Verify order
        if case .explosion(let c1, let p1, let v1, let t1) = calls[0] {
            XCTAssertEqual(c1, p(0, 0))
            XCTAssertEqual(p1, 200)
            XCTAssertEqual(v1, CellVelocity.zero)
            XCTAssertEqual(t1, 1)
        } else { XCTFail("Event 0 should be explosion") }

        if case .explosion(let c2, let p2, let v2, let t2) = calls[1] {
            XCTAssertEqual(c2, p(5, 5))
            XCTAssertEqual(p2, 150)
            XCTAssertEqual(v2, CellVelocity.zero)
            XCTAssertEqual(t2, 2)
        } else { XCTFail("Event 1 should be explosion") }

        if case .spellCast(let origin, let spellId, let v3, let t3) = calls[2] {
            XCTAssertEqual(origin, p(10, 10))
            XCTAssertEqual(spellId, "spell_2")
            XCTAssertEqual(v3, CellVelocity(dx: 100, dy: 100))
            XCTAssertGreaterThanOrEqual(t3, 0)
        } else { XCTFail("Event 2 should be spellCast") }
    }

    func testNoAudioPlaybackWhenNil() throws {
        var sim = Simulation(seed: 1)
        // audioPlayback is nil by default - no events should crash

        sim.set(.sand, at: p(0, 0), thermal: .zero)

        var explodedCells: Set<CellPosition> = []
        var blastCellCount = 0
        // This should not crash even with audioPlayback = nil
        _ = sim.applyExplosion(
            input: ExplosionInput(center: p(0, 0), radius: 3, power: 200),
            tick: 1,
            explodedCells: &explodedCells,
            blastCellCount: &blastCellCount
        )

        // No assertion needed - if we reach here without crash, test passes
    }

    func testPlaceholderHooksAreNoOpsWhenUnwired() throws {
        var sim = Simulation(seed: 1)
        let mock = MockAudioPlayback()
        sim.audioPlayback = mock

        // Call placeholder hooks - they should emit events normally
        sim.emitCreatureHurtAudio(creatureId: 1, position: p(0, 0), damage: 1)
        sim.emitCreatureDeathAudio(creatureId: 2, position: p(1, 1))
        sim.emitMaterialContactAudio(material: .water, position: p(2, 2), intensity: 100)
        sim.emitAmbientBedAudio(biome: "test biome")

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 4)

        if case .creatureHurt(let id, let pos, let dmg, let velocity, _) = calls[0] {
            XCTAssertEqual(id, 1)
            XCTAssertEqual(pos, p(0, 0))
            XCTAssertEqual(dmg, 1)
            XCTAssertEqual(velocity, CellVelocity.zero)
        } else { XCTFail("Event 0 should be creatureHurt") }

        if case .creatureDeath(let id, let pos, let velocity, _) = calls[1] {
            XCTAssertEqual(id, 2)
            XCTAssertEqual(pos, p(1, 1))
            XCTAssertEqual(velocity, CellVelocity.zero)
        } else { XCTFail("Event 1 should be creatureDeath") }

if case .materialContact(let mat, let sec, let pos, let intensity, _) = calls[2] {
            XCTAssertEqual(mat, .water)
            XCTAssertNil(sec)
            XCTAssertEqual(pos, p(2, 2))
            XCTAssertEqual(intensity, 100)
        } else { XCTFail("Event 2 should be materialContact") }

        if case .ambientBed(let biome, _) = calls[3] {
            XCTAssertEqual(biome, "test biome")
        } else { XCTFail("Event 3 should be ambientBed") }
    }

    /// Digest parity: injecting an AudioPlayback must not change the
    /// SimulationSnapshot.digest. Two runs with identical input and seed
    /// (one with MockAudioPlayback, one with nil) must produce identical
    /// digests at every tick — audio is presentation-only sidecar state.
    func testDigestParityWithAudioPlayback() throws {
        // Run A: with MockAudioPlayback
        var simA = Simulation(seed: 42)
        let mock = MockAudioPlayback()
        simA.audioPlayback = mock

        // Set up identical initial state for both runs
        for x in 0..<16 {
            for y in 0..<16 {
                simA.set(.sand, at: p(x, y), thermal: .zero)
            }
        }

        var explodedA: Set<CellPosition> = []
        var blastA = 0

        // Run B: without AudioPlayback (nil)
        var simB = Simulation(seed: 42)

        for x in 0..<16 {
            for y in 0..<16 {
                simB.set(.sand, at: p(x, y), thermal: .zero)
            }
        }

        var explodedB: Set<CellPosition> = []
        var blastB = 0

        // Advance both simulations for several ticks, checking digest at each tick
        for tick in 1...10 {
            // Run A: apply explosion and advance
            _ = simA.applyExplosion(
                input: ExplosionInput(center: p(8, 8), radius: 2, power: 200),
                tick: UInt64(tick),
                explodedCells: &explodedA,
                blastCellCount: &blastA
            )
            try simA.advance()
            let digestA = simA.snapshot.digest

            // Run B: identical operations, no audio playback
            _ = simB.applyExplosion(
                input: ExplosionInput(center: p(8, 8), radius: 2, power: 200),
                tick: UInt64(tick),
                explodedCells: &explodedB,
                blastCellCount: &blastB
            )
            try simB.advance()
            let digestB = simB.snapshot.digest

            XCTAssertEqual(
                digestA, digestB,
                "Digest at tick \(tick) must match with/without AudioPlayback (audio is sidecar state)"
            )
        }

        // Also verify the mock received events (sanity: AudioPlayback was actually called)
        let calls = mock.recordedCalls()
        XCTAssertGreaterThan(calls.count, 0, "Mock should have recorded audio events")
    }

    // MARK: - CaveRun ambient audio tests

    func testCaveRunInitEmitsAmbientBedViaSetAudioPlayback() throws {
        var run = try CaveRun(seed: 1, width: 128, height: 64)
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1, "Exactly one ambientBed event should be emitted on setAudioPlayback")
        if case .ambientBed(let biome, _) = calls[0] {
            XCTAssertEqual(biome, "Mossy Surface", "Biome should match run's biomeName")
        } else {
            XCTFail("Event should be .ambientBed, got \(calls[0])")
        }
    }

    func testCaveRunEnterSanctuaryEmitsAmbientStop() throws {
        var run = try CaveRun(seed: 1, width: 128, height: 64)
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)
        mock.reset()

        // Complete level and enter sanctuary. `enterSanctuary` emits ambientStop
        // on the run's simulation (which carries the injected mock) before the
        // simulation is swapped for the sanctuary world.
        run.levelComplete = true
        let sanctuaryRun = run.nextLevel(unlockedSpellIds: [])
        XCTAssertNotNil(sanctuaryRun, "nextLevel should return sanctuary run")

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1, "Exactly one ambientStop event should be emitted on enterSanctuary")
        if case .ambientStop = calls[0] {
            // tick is the pre-swap simulation tick; no further assertion needed.
        } else {
            XCTFail("Event should be .ambientStop, got \(calls[0])")
        }
    }

    func testCaveRunExitSanctuaryNewRunEmitsAmbientBed() throws {
        // Set up a sanctuary run
        var run = try CaveRun(seed: 1, width: 128, height: 64)
        run.levelComplete = true
        guard var sanctuaryRun = run.nextLevel(unlockedSpellIds: []) else {
            XCTFail("nextLevel should return sanctuary run")
            return
        }

        // Exit sanctuary to get a new run for the next level
        guard let nextLevelRun = sanctuaryRun.exitSanctuary() else {
            XCTFail("exitSanctuary should return next level run")
            return
        }

        // Attach audio to the new run — should emit ambientBed for the new biome
        let mock = MockAudioPlayback()
        var newRun = nextLevelRun
        newRun.setAudioPlayback(mock)

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 1, "Exactly one ambientBed event should be emitted on setAudioPlayback")
        if case .ambientBed(let biome, _) = calls[0] {
            XCTAssertEqual(biome, "Collapsed Mine", "Biome should match new run's biomeName")
        } else {
            XCTFail("Event should be .ambientBed, got \(calls[0])")
        }
    }

    func testAmbientStopEventConstruction() throws {
        let stop1 = AudioEvent.ambientStop(tick: 42)
        let stop2 = AudioEvent.ambientStop(tick: 42)
        let stop3 = AudioEvent.ambientStop(tick: 43)

        // Equatable
        XCTAssertEqual(stop1, stop2, "Same tick should be equal")
        XCTAssertNotEqual(stop1, stop3, "Different tick should not be equal")

        // Hashable
        var set = Set<AudioEvent>()
        set.insert(stop1)
        set.insert(stop2)
        set.insert(stop3)
        XCTAssertEqual(set.count, 2, "Set should deduplicate equal events")

        // Sendable: just compile-check that it conforms
        let _: any Sendable = stop1
    }
}