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
        sim.setAudioPlayback(mock)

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
        sim.setAudioPlayback(mock)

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
        sim.setAudioPlayback(mock)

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
        XCTAssertLessThan(elapsed, 0.1, "Audio playback call must be non-blocking (completed in <100ms)")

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
        sim.setAudioPlayback(mock)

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
        sim.setAudioPlayback(mock)

        // Call placeholder hooks - they should emit events normally
<<<<<<< Updated upstream
        sim.emitCreatureHurtAudio(creatureId: 1, position: p(0, 0), damage: 1, velocity: .zero, kind: .crawler)
        sim.emitCreatureDeathAudio(creatureId: 2, position: p(1, 1), velocity: .zero, kind: .basher)
        sim.emitMaterialContactAudio(material: .water, position: p(2, 2), intensity: 100)
=======
        sim.emitCreatureHurtAudio(creatureId: 1, position: p(0, 0), damage: 1, velocity: .zero)
        sim.emitCreatureDeathAudio(creatureId: 2, position: p(1, 1), velocity: .zero)
        sim._injectMaterialContactAudio(primary: .water, secondary: .water, position: p(2, 2), intensity: 100)
>>>>>>> Stashed changes
        sim.emitAmbientBedAudio(biome: "test biome")

        let calls = mock.recordedCalls()
        XCTAssertEqual(calls.count, 4)

        if case .creatureHurt(let id, let pos, let dmg, let velocity, let kind, _) = calls[0] {
            XCTAssertEqual(id, 1)
            XCTAssertEqual(pos, p(0, 0))
            XCTAssertEqual(dmg, 1)
            XCTAssertEqual(velocity, CellVelocity.zero)
            XCTAssertEqual(kind, .crawler)
        } else { XCTFail("Event 0 should be creatureHurt") }

        if case .creatureDeath(let id, let pos, let velocity, let kind, _) = calls[1] {
            XCTAssertEqual(id, 2)
            XCTAssertEqual(pos, p(1, 1))
            XCTAssertEqual(velocity, CellVelocity.zero)
            XCTAssertEqual(kind, .basher)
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

    // MARK: - CaveRun creature audio wiring tests

    /// Finds a position with solid ground (material below is solid) in the generated world.
    /// Verifies the creature's body would fit above the ground without overlapping solid cells.
    private func findSolidGround(in world: CaveWorld, near position: CellPosition, radius: Int = 80) -> CellPosition? {
        let creatureWidth = 4
        let creatureHeight = 3
        for dy in -radius...radius {
            for dx in -radius...radius {
                let testPos = CellPosition(x: position.x + dx, y: position.y + dy)
                // Check that every column of the creature's body has solid ground below
                var allGrounded = true
                for col in 0..<creatureWidth {
                    let footX = testPos.x + col
                    var foundSolidBelow = false
                    for footOffset in 1...1 {
                        let below = CellPosition(x: footX, y: testPos.y - footOffset)
                        if let material = world.cells[below], material.blocksCharacter {
                            foundSolidBelow = true
                            break
                        }
                    }
                    if !foundSolidBelow {
                        allGrounded = false
                        break
                    }
                }
                guard allGrounded else { continue }

                // Verify body cells at/above ground position are empty (no rock overlap)
                var fits = true
                for col in 0..<creatureWidth {
                    for dy2 in 0..<creatureHeight {
                        let bodyCell = CellPosition(x: testPos.x + col, y: testPos.y + dy2)
                        if world.material(at: bodyCell) != .empty {
                            fits = false
                            break
                        }
                    }
                    if !fits { break }
                }
                if fits {
                    return CellPosition(x: testPos.x, y: testPos.y)
                }
            }
        }
        return nil
    }

    private func makeRunWithCreature(seed: UInt64 = 1) throws -> (CaveRun, MockAudioPlayback, UInt64, CellPosition) {
        var run = try CaveRun(seed: seed, width: 256, height: 128)
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)

        // Find solid ground near spawn to place the creature
        let spawn = run.world.spawn
        let ground = findSolidGround(in: run.world, near: spawn) ?? spawn
        // Place crawler (width 4, height 3) on ground
        let pos = CellPosition(x: ground.x, y: ground.y)
        let creatureId = try XCTUnwrap(run.addCreature(kind: .crawler, at: pos))
        return (run, mock, creatureId, pos)
    }

    func testCaveRunProjectileHitEmitsCreatureHurtAudio() throws {
        var (run, mock, creatureId, pos) = try makeRunWithCreature()

        // Clear stale paths/explosion, inject projectile paths, then advance creatures
        run.mutateSimulation { sim in
            sim.lastProjectilePaths.removeAll(keepingCapacity: true)
            sim.lastExplosionDamage = nil

            sim.lastProjectilePaths = [
                (projectileId: 42, cells: [CellPosition(x: pos.x - 10, y: pos.y), CellPosition(x: pos.x, y: pos.y), CellPosition(x: pos.x + 10, y: pos.y)],
                 damageType: .fire, damageBonus: 0)
            ]
        }
        run.advanceCreatures()

        // Verify creature hurt audio event was emitted for OUR creature
        let calls = mock.recordedCalls()
        let hurtCalls = calls.compactMap { event -> (UInt64, CellPosition, Int, CellVelocity?, Creature.Kind, UInt64)? in
            if case .creatureHurt(let id, let position, let damage, let velocity, let kind, let tick) = event, id == creatureId {
                return (id, position, damage, velocity, kind, tick)
            }
            return nil
        }
        XCTAssertGreaterThanOrEqual(hurtCalls.count, 1, "At least one creatureHurt event should be emitted for our creature")
        if let (id, position, damage, _, kind, tick) = hurtCalls.first {
            XCTAssertEqual(id, creatureId, "Creature ID should match")
            XCTAssertEqual(position, pos, "Position should match creature position")
            XCTAssertGreaterThan(damage, 0, "Damage should be positive")
            XCTAssertEqual(kind, .crawler, "Kind should match creature species")
            XCTAssertEqual(tick, run.currentTick, "Tick should match current tick")
        }
    }

    func testCaveRunExplosionEmitsCreatureHurtAudio() throws {
        var (run, mock, creatureId, pos) = try makeRunWithCreature()
        let injectionTick = run.currentTick

        // Clear stale paths/explosion, inject explosion damage, then advance creatures
        run.mutateSimulation { sim in
            sim.lastProjectilePaths.removeAll(keepingCapacity: true)
            sim.lastExplosionDamage = nil
        }
        run.mutateSimulation { sim in
            sim.lastExplosionDamage = ExplosionDamageEvent(
                center: pos,
                power: 200,
                tick: injectionTick,
                damageType: .explosive
            )
        }
        run.advanceCreatures()

        // Verify creature hurt audio event was emitted for OUR creature
        let calls = mock.recordedCalls()
        let hurtCalls = calls.compactMap { event -> (UInt64, CellPosition, Int, CellVelocity?, Creature.Kind, UInt64)? in
            if case .creatureHurt(let id, let position, let damage, let velocity, let kind, let tick) = event, id == creatureId {
                return (id, position, damage, velocity, kind, tick)
            }
            return nil
        }
        XCTAssertGreaterThanOrEqual(hurtCalls.count, 1, "At least one creatureHurt event should be emitted for our creature for explosion")
        if let (id, position, damage, _, kind, tick) = hurtCalls.first {
            XCTAssertEqual(id, creatureId, "Creature ID should match")
            XCTAssertEqual(position, pos, "Position should match creature position")
            XCTAssertGreaterThan(damage, 0, "Damage should be positive")
            XCTAssertEqual(kind, .crawler, "Kind should match creature species")
            XCTAssertEqual(tick, run.currentTick, "Tick should match current tick")
        }
    }

    func testCaveRunCreatureDeathEmitsCreatureDeathAudio() throws {
        var (run, mock, creatureId, pos) = try makeRunWithCreature()
        let injectionTick = run.currentTick

        // Clear stale paths/explosion, inject lethal explosion, then advance creatures.
        // Creature dies during advanceCreatures (wasAlive=true → alive=false),
        // death block emits death audio.
        run.mutateSimulation { sim in
            sim.lastProjectilePaths.removeAll(keepingCapacity: true)
            sim.lastExplosionDamage = nil
        }
        run.mutateSimulation { sim in
            sim.lastExplosionDamage = ExplosionDamageEvent(
                center: pos,
                power: 999,
                tick: injectionTick,
                damageType: .explosive
            )
        }
        run.advanceCreatures()

        // Verify creature death audio event was emitted for OUR creature
        let calls = mock.recordedCalls()
        let deathCalls = calls.compactMap { event -> (UInt64, CellPosition, CellVelocity?, Creature.Kind, UInt64)? in
            if case .creatureDeath(let id, let position, let velocity, let kind, let tick) = event, id == creatureId {
                return (id, position, velocity, kind, tick)
            }
            return nil
        }
        XCTAssertEqual(deathCalls.count, 1, "Exactly one creatureDeath event should be emitted for our creature on death")
        if let (id, position, _, kind, tick) = deathCalls.first {
            XCTAssertEqual(id, creatureId, "Creature ID should match")
            XCTAssertEqual(position, pos, "Position should match creature position")
            XCTAssertEqual(kind, .crawler, "Kind should match creature species")
            XCTAssertEqual(tick, run.currentTick, "Tick should match current tick")
        }
    }

    func testCaveRunAlreadyDeadNoDeathAudio() throws {
        var (run, mock, creatureId, pos) = try makeRunWithCreature()
        let injectionTick = run.currentTick

        // Clear stale paths/explosion, inject lethal explosion, then advance creatures.
        // Creature dies during advanceCreatures, death audio emitted.
        run.mutateSimulation { sim in
            sim.lastProjectilePaths.removeAll(keepingCapacity: true)
            sim.lastExplosionDamage = nil
        }
        run.mutateSimulation { sim in
            sim.lastExplosionDamage = ExplosionDamageEvent(
                center: pos,
                power: 999,
                tick: injectionTick,
                damageType: .explosive
            )
        }
        run.advanceCreatures()
        mock.reset()

        // Second advanceCreatures: creature already dead, NO death audio should fire
        run.advanceCreatures()

        let calls = mock.recordedCalls()
        let deathCalls = calls.compactMap { event -> Bool in
            if case .creatureDeath(let id, _, _, _, _) = event, id == creatureId { return true }
            return false
        }
        XCTAssertEqual(deathCalls.count, 0, "No death event should be emitted for our already-dead creature")
    }

    func testCaveRunImmuneDamageNoCreatureHurtAudio() throws {
        var run = try CaveRun(seed: 1, width: 256, height: 128)
        let mock = MockAudioPlayback()
        run.setAudioPlayback(mock)

        // Use a fire-immune creature (emberwing has elemental defense = fire immune)
        // Find solid ground near spawn to place the creature
        let spawn = run.world.spawn
        let ground = findSolidGround(in: run.world, near: spawn) ?? spawn
        let pos = CellPosition(x: ground.x, y: ground.y)
        let creatureId = try XCTUnwrap(run.addCreature(kind: .emberwing, at: pos))
        let injectionTick = run.currentTick

        // Clear stale paths/explosion, inject fire explosion, then advance creatures
        run.mutateSimulation { sim in
            sim.lastProjectilePaths.removeAll(keepingCapacity: true)
            sim.lastExplosionDamage = nil
        }
        run.mutateSimulation { sim in
            sim.lastExplosionDamage = ExplosionDamageEvent(
                center: pos,
                power: 200,
                tick: injectionTick,
                damageType: .fire
            )
        }
        run.advanceCreatures()

        // Verify NO creatureHurt event for immune creature
        let calls = mock.recordedCalls()
        let hurtCount = calls.filter { event in
            if case .creatureHurt(let id, _, _, _, _, _) = event {
                return id == creatureId
            }
            return false
        }.count
        XCTAssertEqual(hurtCount, 0, "No creatureHurt event should be emitted for immune creature")
    }

    func testCaveRunMaterialHazardEmitsCreatureHurtAudio() throws {
        var (run, mock, creatureId, pos) = try makeRunWithCreature()

        // Set fire material at creature position
        run.mutateSimulation { sim in
            sim.set(.fire, at: pos, thermal: .zero)
        }

        // Advance creatures to apply material hazard damage (creature.advance applies material damage)
        run.advanceCreatures()

        // Verify creature hurt audio event was emitted for material damage for OUR creature
        let calls = mock.recordedCalls()
        let hurtCalls = calls.compactMap { event -> (UInt64, CellPosition, Int, CellVelocity?, Creature.Kind, UInt64)? in
            if case .creatureHurt(let id, let position, let damage, let velocity, let kind, let tick) = event, id == creatureId {
                return (id, position, damage, velocity, kind, tick)
            }
            return nil
        }
        XCTAssertGreaterThanOrEqual(hurtCalls.count, 1, "At least one creatureHurt event should be emitted for material hazard for our creature")
        if let (id, position, damage, _, kind, tick) = hurtCalls.first {
            XCTAssertEqual(id, creatureId, "Creature ID should match")
            XCTAssertEqual(position, pos, "Position should match creature position")
            XCTAssertGreaterThan(damage, 0, "Damage should be positive")
            XCTAssertEqual(kind, .crawler, "Kind should match creature species")
            XCTAssertEqual(tick, run.currentTick, "Tick should match current tick")
        }
    }

    /// Digest parity: injecting an AudioPlayback into CaveRun must not change the
    /// sessionDigest. Two runs with identical input and seed (one with MockAudioPlayback,
    /// one without) must produce identical digests at every tick — audio is presentation-only sidecar state.
    func testCaveRunDigestParityWithAudioPlayback() throws {
        // Run A: with MockAudioPlayback
        var runA = try CaveRun(seed: 42, width: 256, height: 128)
        let mock = MockAudioPlayback()
        runA.setAudioPlayback(mock)

        // Run B: without AudioPlayback (nil)
        var runB = try CaveRun(seed: 42, width: 256, height: 128)

        // Advance both runs for several ticks, checking digest at each tick
        for _ in 1...10 {
            try runA.advance(horizontal: 0, jump: false)
            let digestA = runA.sessionDigest

            try runB.advance(horizontal: 0, jump: false)
            let digestB = runB.sessionDigest

            XCTAssertEqual(
                digestA, digestB,
                "Digest must match with/without AudioPlayback (audio is sidecar state)"
            )
        }

        // Also verify the mock received events (sanity: AudioPlayback was actually called)
        let calls = mock.recordedCalls()
        XCTAssertGreaterThan(calls.count, 0, "Mock should have recorded audio events")
    }

    // MARK: - Per-species creature vocal kind

    /// Injects a lethal explosion centered on the creature's body, then advances creatures.
    private func explodeCreature(_ creatureId: UInt64, in run: inout CaveRun) throws {
        let creature = try XCTUnwrap(run.creatures.first { $0.id == creatureId && $0.alive })
        let center = creature.center
        let tick = run.currentTick
        run.mutateSimulation { sim in
            sim.lastProjectilePaths.removeAll(keepingCapacity: true)
            sim.lastExplosionDamage = ExplosionDamageEvent(center: center, power: 999, tick: tick, damageType: .explosive)
        }
        run.advanceCreatures()
    }

    private func hurtKinds(for creatureId: UInt64, in calls: [AudioEvent]) -> [Creature.Kind] {
        calls.compactMap { event in
            if case .creatureHurt(let id, _, _, _, let kind, _) = event, id == creatureId { return kind }
            return nil
        }
    }

    private func deathKinds(for creatureId: UInt64, in calls: [AudioEvent]) -> [Creature.Kind] {
        calls.compactMap { event in
            if case .creatureDeath(let id, _, _, let kind, _) = event, id == creatureId { return kind }
            return nil
        }
    }

    func testCreatureAudioKindMatchesEverySpecies() throws {
        for kind in Creature.Kind.allCases {
            var run = try CaveRun(seed: 1, width: 256, height: 128)
            let mock = MockAudioPlayback()
            run.setAudioPlayback(mock)
            let spawn = run.world.spawn
            let ground = findSolidGround(in: run.world, near: spawn) ?? spawn
            let creatureId = try XCTUnwrap(run.addCreature(kind: kind, at: ground))

            try explodeCreature(creatureId, in: &run)

            let calls = mock.recordedCalls()
            let hurt = hurtKinds(for: creatureId, in: calls)
            let deaths = deathKinds(for: creatureId, in: calls)
            XCTAssertGreaterThanOrEqual(hurt.count, 1, "\(kind) should emit a creatureHurt event")
            XCTAssertEqual(deaths.count, 1, "\(kind) should emit exactly one creatureDeath event")
            XCTAssertEqual(hurt + deaths, Array(repeating: kind, count: hurt.count + deaths.count),
                           "Every \(kind) hurt and death event should carry \(kind)")
        }
    }

    func testSplitOnDeathParentAndChildKinds() throws {
        let pairs: [(parent: Creature.Kind, child: Creature.Kind)] = [(.broodmaw, .broodmite), (.splitwing, .splitling)]
        for (parentKind, childKind) in pairs {
            XCTAssertEqual(species(for: parentKind).splitProfile?.childKind, childKind)

            var run = try CaveRun(seed: 1, width: 256, height: 128)
            let mock = MockAudioPlayback()
            run.setAudioPlayback(mock)
            let spawn = run.world.spawn
            let ground = findSolidGround(in: run.world, near: spawn) ?? spawn
            let parentId = try XCTUnwrap(run.addCreature(kind: parentKind, at: ground))

            let idsBeforeSplit = Set(run.creatures.map(\.id))
            try explodeCreature(parentId, in: &run)
            XCTAssertEqual(deathKinds(for: parentId, in: mock.recordedCalls()), [parentKind],
                           "\(parentKind) death should carry \(parentKind)")

            let child = try XCTUnwrap(run.creatures.first {
                $0.kind == childKind && $0.alive && !idsBeforeSplit.contains($0.id)
            })
            mock.reset()
            try explodeCreature(child.id, in: &run)
            XCTAssertEqual(deathKinds(for: child.id, in: mock.recordedCalls()), [childKind],
                           "\(childKind) death should carry \(childKind)")
        }
    }
}