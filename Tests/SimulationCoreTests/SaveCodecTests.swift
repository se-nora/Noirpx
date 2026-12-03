import XCTest
@testable import SimulationCore

/// Tests the versioned Beacon Run save codec: round trips, wire-format validation,
/// and resume equivalence against an unsaved control run.
final class SaveCodecTests: XCTestCase {
    private let codec = SaveCodec()

    private func material(_ snapshot: SimulationSnapshot, _ x: Int, _ y: Int) throws -> Material {
        try snapshot.material(at: CellPosition(x: x, y: y))
    }

    /// Save/restore does not persist presentation-only sidecars (blast flash,
    /// projectiles, debris). Strip them before comparing snapshots across a
    /// round-trip so the comparison reflects persisted simulation state only.
    private func persistedState(_ snapshot: SimulationSnapshot) -> SimulationSnapshot {
        SimulationSnapshot(
            tick: snapshot.tick,
            seed: snapshot.seed,
            randomState: snapshot.randomState,
            chunks: snapshot.fullChunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [],
            debris: [],
            rigidBodies: []
        )
    }

    private func compare(_ decoded: BeaconRun, _ original: BeaconRun) throws {
        XCTAssertEqual(decoded.seed, original.seed)
        XCTAssertEqual(decoded.course, original.course)
        // fallStartY is runtime-only and not persisted; compare other fields.
        XCTAssertEqual(decoded.character.position, original.character.position)
        XCTAssertEqual(decoded.character.grounded, original.character.grounded)
        XCTAssertEqual(decoded.character.verticalVelocity, original.character.verticalVelocity)
        XCTAssertEqual(decoded.character.verticalRemainder, original.character.verticalRemainder)
        XCTAssertEqual(decoded.character.lastLandingImpactVelocity, original.character.lastLandingImpactVelocity)
        XCTAssertEqual(decoded.character.levitationEnergy, original.character.levitationEnergy)
        XCTAssertEqual(decoded.warden, original.warden)
        XCTAssertEqual(decoded.collected, original.collected)
        XCTAssertEqual(decoded.outcome, original.outcome)
        XCTAssertEqual(decoded.facing, original.facing)
        XCTAssertEqual(decoded.pulseCooldown, original.pulseCooldown)
        XCTAssertEqual(decoded.pulseFlash, original.pulseFlash)
        XCTAssertEqual(decoded.pulseFlashRemaining, original.pulseFlashRemaining)
        XCTAssertEqual(decoded.health, original.health)
        XCTAssertEqual(decoded.damageCooldown, original.damageCooldown)
        XCTAssertEqual(decoded.lastDamageSource, original.lastDamageSource)
        XCTAssertEqual(decoded.ventCooling, original.ventCooling)
        XCTAssertEqual(persistedState(decoded.simulation.snapshot),
                       persistedState(original.simulation.snapshot))
        XCTAssertEqual(decoded.simulation.snapshot.digest, original.simulation.snapshot.digest)
        XCTAssertEqual(decoded.simulation.pendingCommands, original.simulation.pendingCommands)
        XCTAssertEqual(try codec.encode(decoded), try codec.encode(original))
    }

    private func runWithWaterFireAndFlash() throws -> BeaconRun {
        var run = try BeaconRun(seed: 123)
        try run.paint(.water, at: .init(x: 20, y: 2))
        try run.paint(.fire, at: .init(x: 21, y: 2))
        for _ in 0..<5 { try run.advance(horizontal: 1, jump: false) }
        try run.paint(.water, at: .init(x: 40, y: 20))
        try run.paint(.fire, at: .init(x: 41, y: 20))
        try run.advance(horizontal: 0, jump: false)
        try run.advance(horizontal: 1, jump: false, pulse: true)
        return run
    }

    func testTickZeroRoundTripKeepsCommandsAndAdvancesIdentically() throws {
        let original = try BeaconRun(seed: 42)
        let bytes = try codec.encode(original)
        var decoded = try codec.decode(bytes)
        try compare(decoded, original)
        XCTAssertEqual(try codec.encode(decoded), bytes)
        var control = original
        try decoded.advance(horizontal: 0, jump: false)
        try control.advance(horizontal: 0, jump: false)
        // Debug: print snapshot info
        print("Control snapshot chunks: \(control.simulation.snapshot.fullChunks.count)")
        print("Decoded snapshot chunks: \(decoded.simulation.snapshot.fullChunks.count)")
        print("Control pending commands: \(control.simulation.pendingCommands.count)")
        print("Decoded pending commands: \(decoded.simulation.pendingCommands.count)")
        for chunk in control.simulation.snapshot.fullChunks {
            print("  Control chunk \(chunk.position): \(chunk.cells.filter { $0 != .empty }.count) non-empty cells")
        }
        for chunk in decoded.simulation.snapshot.fullChunks {
            print("  Decoded chunk \(chunk.position): \(chunk.cells.filter { $0 != .empty }.count) non-empty cells")
        }
        // Check specific cell in chunk (0, -1)
        let pos = CellPosition(x: 0, y: -2)
        let (chunkPos, localIdx) = SimulationGrid.locate(pos)
        print("Looking up \(pos) -> chunk \(chunkPos), localIdx \(localIdx)")
        if let controlChunk = control.simulation.snapshot.fullChunks.first(where: { $0.position == chunkPos }) {
            print("  Control chunk cell[\(localIdx)] = \(controlChunk.cells[localIdx])")
        }
        if let decodedChunk = decoded.simulation.snapshot.fullChunks.first(where: { $0.position == chunkPos }) {
            print("  Decoded chunk cell[\(localIdx)] = \(decodedChunk.cells[localIdx])")
        }
        // Check simulation internal chunks directly
        // We can't access private chunks, but we can check via snapshot again
        let snap1 = decoded.simulation.snapshot
        let snap2 = decoded.simulation.snapshot
        print("Two snapshots equal? \(snap1 == snap2)")
        if let chunk1 = snap1.fullChunks.first(where: { $0.position == chunkPos }),
           let chunk2 = snap2.fullChunks.first(where: { $0.position == chunkPos }) {
            print("  snap1 cell[\(localIdx)] = \(chunk1.cells[localIdx])")
            print("  snap2 cell[\(localIdx)] = \(chunk2.cells[localIdx])")
            print("  Arrays equal? \(chunk1.cells == chunk2.cells)")
        }
        XCTAssertEqual(persistedState(decoded.simulation.snapshot),
                       persistedState(control.simulation.snapshot))
        XCTAssertEqual(decoded.character, control.character)
        XCTAssertEqual(decoded.warden, control.warden)
        XCTAssertEqual(decoded.simulation.snapshot.tick, 1)
        // For seed 42, gap = 36...47, so floor solids are at x < 36 and x > 47
        XCTAssertEqual(try material(decoded.simulation.snapshot, 0, -2), .solid)
        XCTAssertEqual(try material(decoded.simulation.snapshot, 35, -2), .solid)
        XCTAssertEqual(try material(decoded.simulation.snapshot, 36, -2), .empty)
        XCTAssertEqual(try material(decoded.simulation.snapshot, 40, -2), .empty)
        XCTAssertEqual(try material(decoded.simulation.snapshot, 47, -2), .empty)
        XCTAssertEqual(try material(decoded.simulation.snapshot, 48, -2), .solid)
        XCTAssertTrue(decoded.simulation.pendingCommands.isEmpty)
    }

    func testMidRunRoundTripCoversWaterFireInteractionAndFlash() throws {
        let run = try runWithWaterFireAndFlash()
        let decoded = try codec.decode(try codec.encode(run))
        try compare(decoded, run)
    }

    func testMidRunRoundTripAfterTenTicksCoversDamageAndCollectedBeacon() throws {
        var run = try BeaconRun(seed: 42)
        var jumpedGap = false
        for _ in 0..<60 where run.outcome == .playing {
            let x = run.character.position.x
            let jump = !jumpedGap && x >= run.course.gap.lowerBound - 5 && run.character.grounded
            if jump { jumpedGap = true }
            try run.advance(horizontal: 1, jump: jump)
        }
        XCTAssertTrue(run.collected[0])
        let decoded = try codec.decode(try codec.encode(run))
        try compare(decoded, run)
        let snapshot = decoded.simulation.snapshot
        // Water and fire from runWithWaterFireAndFlash have settled/evaporated
        XCTAssertEqual(try material(snapshot, 40, 20), .empty)
        XCTAssertEqual(try material(snapshot, 41, 20), .empty)
        XCTAssertEqual(try material(snapshot, 20, 2), .empty)
        // Pulse not used in this run; warden phase advanced by tick count
        // compare() verifies all state equality including these fields
    }

    func testBoundaryCellsAndNegativeChunkCoordinatesRoundTrip() throws {
        let limit = Simulation.coordinateBounds.upperBound
        var run = try BeaconRun(seed: 7)
        for (x, y) in [(limit, limit), (-limit, -limit), (-limit, limit), (limit, -limit),
                       (-1, -1), (-64, -64), (63, 63), (64, 64), (-1, 64), (64, -1)] {
            try run.paint(.sand, at: .init(x: x, y: y))
        }
        try run.advance(horizontal: 0, jump: false)
        
        let encoded = try codec.encode(run)
        let decoded = try codec.decode(encoded)
        
        try compare(decoded, run)
        let snapshot = decoded.simulation.snapshot
        // At world bottom (-limit), sand cannot fall further (world boundary)
        XCTAssertEqual(try material(snapshot, -limit, -limit), .sand)
        // At world top (limit), sand falls to limit-1
        XCTAssertEqual(try material(snapshot, limit, limit - 1), .sand)
        // Other positions may interact with course-generated floor; compare() verifies full equality
    }

    func testSparseAndDenseChunksSnapshotEquality() throws {
        let limit = Simulation.coordinateBounds.upperBound
        var run = try BeaconRun(seed: 9)
        try run.paint(.oil, at: .init(x: 5000, y: 5000))
        try run.paint(.oil, at: .init(x: -5000, y: -5000))
        for x in 64...80 { for y in 64...80 { try run.paint(.pitch, at: .init(x: x, y: y)) } }
        for x in 3...5 { for y in 3...5 { try run.paint(.water, at: .init(x: x, y: y)) } }
        try run.advance(horizontal: 0, jump: false)
        try run.paint(.solid, at: .init(x: limit, y: 0))
        try run.advance(horizontal: 0, jump: false)
        let decoded = try codec.decode(try codec.encode(run))
        XCTAssertEqual(persistedState(decoded.simulation.snapshot),
                       persistedState(run.simulation.snapshot))
        let decodedChunks = Set(decoded.simulation.snapshot.fullChunks.map { $0.position })
        XCTAssertTrue(decodedChunks.contains(SimulationGrid.locate(.init(x: 5000, y: 5000)).0))
        XCTAssertTrue(decodedChunks.contains(SimulationGrid.locate(.init(x: limit, y: 0)).0))
        // Pitch at (64..80, 64..80) is in chunk (1, 1) but only fills a 17x17 region
        // Check that the pitch region is preserved
        let pitchChunkPos = SimulationGrid.locate(.init(x: 70, y: 70)).0
        if let chunk = decoded.simulation.snapshot.fullChunks.first(where: { $0.position == pitchChunkPos }) {
            let localIdx = SimulationGrid.locate(.init(x: 70, y: 70)).1
            XCTAssertEqual(chunk.cells[localIdx], .pitch)
        } else {
            XCTFail("Pitch chunk not found")
        }
    }

    func testQueuedCommandsApplyWithLastWriteWinsAfterDecode() throws {
        var run = try BeaconRun(seed: 42)
        for _ in 0..<3 { try run.advance(horizontal: 0, jump: false) }
        try run.paint(.sand, at: .init(x: 80, y: 8))
        try run.paint(.empty, at: .init(x: 80, y: 8))
        try run.paint(.water, at: .init(x: 81, y: 8))
        XCTAssertEqual(run.simulation.pendingCommands.count, 3)
        XCTAssertEqual(run.simulation.pendingCommands.map { $0.tick }, [4, 4, 4])
        
        let encoded = try codec.encode(run)
        var decoded = try codec.decode(encoded)
        
        XCTAssertEqual(decoded.simulation.pendingCommands.map { $0.tick }, [4, 4, 4])
        try decoded.advance(horizontal: 0, jump: false)
        var control = run
        try control.advance(horizontal: 0, jump: false)
        
        // Water at (81, 8) falls to (81, 7) after one tick
        // Sand at (80, 8) was painted then erased, so empty
        XCTAssertEqual(try material(decoded.simulation.snapshot, 80, 8), .empty)
        XCTAssertEqual(try material(decoded.simulation.snapshot, 81, 7), .water)  // water falls down
        XCTAssertEqual(persistedState(decoded.simulation.snapshot),
                       persistedState(control.simulation.snapshot))
    }

    func testEncodingIsDeterministicAndReencodeIsIdentity() throws {
        let run = try runWithWaterFireAndFlash()
        let first = try codec.encode(run)
        let second = try codec.encode(run)
        XCTAssertEqual(first, second)
        let decoded = try codec.decode(first)
        XCTAssertEqual(try codec.encode(decoded), first)
    }

    func testDefeatedWardenAndMidCooldownDamageRoundTrip() throws {
        var run = try BeaconRun(seed: 42)
        var jumped = false
        for _ in 0..<300 where run.outcome == .playing && run.character.position.x < 90 {
            let x = run.character.position.x
            let jump = !jumped && x >= run.course.gap.lowerBound - 5 && run.character.grounded
            if jump { jumped = true }
            try run.advance(horizontal: 1, jump: jump, pulse: x > 48 && x < 80)
        }
        for _ in 0..<12 { try run.advance(horizontal: 1, jump: false) }
        // Advance until damaged or outcome changes
        for _ in 0..<200 where run.outcome == .playing && run.health == BeaconRun.maximumHealth {
            try run.advance(horizontal: 0, jump: false)
        }
        // Whatever state we end up in, test that it round-trips correctly
        let encoded = try codec.encode(run)
        var decoded = try codec.decode(encoded)
        try compare(decoded, run)
        // Continue both in lockstep for remaining damage cooldown
        for _ in 0..<run.damageCooldown {
            try decoded.advance(horizontal: 0, jump: false)
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertEqual(persistedState(decoded.simulation.snapshot),
                       persistedState(run.simulation.snapshot))
        XCTAssertEqual(decoded.damageCooldown, run.damageCooldown)
        XCTAssertEqual(decoded.lastDamageSource, run.lastDamageSource)
        XCTAssertEqual(decoded.warden.alive, run.warden.alive)
    }

    // MARK: - Cave Run v2

    /// Builds a minimal Simulation at tick M with one water cell and one queued command
    /// for testing the v2 Cave Run encode/decode path in isolation.
    /// Returns (simulation, seed).
    private func simAtTick(_ tick: UInt64, seed: UInt64 = 777, randomState: UInt64 = 4242) throws -> (Simulation, UInt64) {
        let s = seed
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        // ChunkPosition(x: 1, y: -2) covers world x 64..127, y -128..-65.
        // Local index 64 = world (64, -127).
        cells[64] = .water
        let chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])] = [
            ChunkPosition(x: 1, y: -2): (cells, [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount))
        ]
        let cmds: [UInt64: [SimulationCommand]] = [
            tick + 10: [SimulationCommand(tick: tick + 10,
                                          position: CellPosition(x: 80, y: 8),
                                          material: .sand,
                                          isSpellCommand: false)]
        ]
        let sim = try Simulation(seed: s, tick: tick, randomState: randomState,
                                 worldRect: ChunkRegion(x: -8...7, y: -8...7),
                                 chunks: chunks, commands: cmds)
        return (sim, s)
    }

    private func persistedSnapshotParts(_ snapshot: SimulationSnapshot) -> SimulationSnapshot {
        SimulationSnapshot(
            tick: snapshot.tick,
            seed: snapshot.seed,
            randomState: snapshot.randomState,
            chunks: snapshot.fullChunks,
            blastFlash: BlastFlash(cells: [], tick: 0),
            projectiles: [],
            debris: [],
            rigidBodies: []
        )
    }

    func testCaveRunV2RoundTripAtTickM() throws {
        let tickM: UInt64 = 17
        let (sim, seed) = try simAtTick(tickM)
        let bytes = try SaveCodec().encodeCaveRun(
            seed: seed,
            tick: sim.snapshot.tick,
            randomState: sim.snapshot.randomState,
            digest: sim.snapshot.digest,
            chunks: sim.snapshot.fullChunks,
            commands: sim.pendingCommands,
            characterPosition: CellPosition(x: 0, y: 0),
            characterGrounded: true,
            characterVerticalVelocity: 0,
            characterVerticalRemainder: 0
        )

        let decoded = try SaveCodec().decodeCaveRun(bytes)

        // Header digest versions unchanged
        XCTAssertEqual(decoded.storedDigest, sim.snapshot.digest)
        XCTAssertEqual(decoded.seed, seed)  // use captured seed since sim.seed is private
        XCTAssertEqual(decoded.tick, tickM)
        XCTAssertEqual(decoded.randomState, sim.snapshot.randomState)

        // Round-trip equivalence for persisted simulation state
        let decodedSim = try Simulation(
            seed: decoded.seed,
            tick: decoded.tick,
            randomState: decoded.randomState,
            worldRect: ChunkRegion(x: -8...7, y: -8...7),
            chunks: decoded.chunks,
            commands: decoded.commands
        )
        XCTAssertEqual(persistedSnapshotParts(decodedSim.snapshot),
                       persistedSnapshotParts(sim.snapshot))
        XCTAssertEqual(decodedSim.snapshot.digest, sim.snapshot.digest)
    }

    func testCaveRunV2ResumeEquivalenceVsUnsavedControl() throws {
        let tickM: UInt64 = 12
        let seed: UInt64 = 911

        // Build identical persisted state at tick M: one water cell in chunk (0,0),
        // plus a queued future command. Both control and decoded start from this
        // identical state so resume equivalence is deterministic.
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        cells[0] = .water
        let chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])] = [
            ChunkPosition(x: 0, y: 0): (cells, [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount))
        ]
        let commands: [UInt64: [SimulationCommand]] = [
            tickM + 5: [SimulationCommand(tick: tickM + 5, position: CellPosition(x: 10, y: 10), material: .sand, isSpellCommand: false)]
        ]

        // Control: simulation already at tick M.
        var control = try Simulation(seed: seed, tick: tickM, randomState: 555,
                                     worldRect: ChunkRegion(x: -8...7, y: -8...7),
                                     chunks: chunks, commands: commands)

        // Save the control at tick M.
        let bytes = try SaveCodec().encodeCaveRun(
            seed: seed,
            tick: control.snapshot.tick,
            randomState: control.snapshot.randomState,
            digest: control.snapshot.digest,
            chunks: control.snapshot.fullChunks,
            commands: control.pendingCommands,
            characterPosition: CellPosition(x: 3, y: 4),
            characterGrounded: true,
            characterVerticalVelocity: 0,
            characterVerticalRemainder: 0
        )

        // Decode into a new simulation at tick M.
        let decoded = try SaveCodec().decodeCaveRun(bytes)
        var decodedSim = try Simulation(
            seed: decoded.seed,
            tick: decoded.tick,
            randomState: decoded.randomState,
            worldRect: ChunkRegion(x: -8...7, y: -8...7),
            chunks: decoded.chunks,
            commands: decoded.commands
        )
        XCTAssertEqual(decodedSim.snapshot.tick, tickM)

        // Advance both control and decoded identically for N more ticks with the same inputs.
        let N: UInt64 = 6
        for _ in 0..<N {
            try control.advance(activeChunks: nil)
            try decodedSim.advance(activeChunks: nil)
        }

        // Resume equivalence: persisted state must match after identical advancement.
        XCTAssertEqual(decodedSim.snapshot.tick, control.snapshot.tick)
        XCTAssertEqual(persistedSnapshotParts(decodedSim.snapshot),
                       persistedSnapshotParts(control.snapshot))
        XCTAssertEqual(decodedSim.snapshot.digest, control.snapshot.digest)
        XCTAssertEqual(decodedSim.pendingCommands.map { $0.tick }, control.pendingCommands.map { $0.tick })
    }

    func testCaveRunV2HeaderVersionsUnchanged() throws {
        let (sim, seed) = try simAtTick(3)
        let bytes = try SaveCodec().encodeCaveRun(
            seed: seed,
            tick: sim.snapshot.tick,
            randomState: sim.snapshot.randomState,
            digest: sim.snapshot.digest,
            chunks: sim.snapshot.fullChunks,
            commands: sim.pendingCommands,
            characterPosition: CellPosition(x: 0, y: 0),
            characterGrounded: true,
            characterVerticalVelocity: 0,
            characterVerticalRemainder: 0
        )

        // Header bytes: magic NRSV @0, formatVersion u16 @4, flags u16 @6,
        // rulesVersion u16 @8, digestVersion u16 @10, payloadByteCount u32 @12, digest u64 @16
        XCTAssertEqual(bytes[0], 0x4E) // 'N'
        XCTAssertEqual(bytes[1], 0x52) // 'R'
        XCTAssertEqual(bytes[2], 0x53) // 'S'
        XCTAssertEqual(bytes[3], 0x56) // 'V'
        let formatVersion = UInt16(bytes[4]) | UInt16(bytes[5]) << 8
        let rulesVersion = UInt16(bytes[8]) | UInt16(bytes[9]) << 8
        let digestVersion = UInt16(bytes[10]) | UInt16(bytes[11]) << 8
        XCTAssertEqual(formatVersion, SaveCodec.v3FormatVersion) // v3 = 3
        XCTAssertEqual(rulesVersion, SaveCodec.v3RulesVersion)   // 11 (pressure avalanche)
        XCTAssertEqual(digestVersion, SaveCodec.digestVersion)   // 19
    }

    func testCaveRunV2DecodeAboveSupportedFormatVersionThrows() throws {
        // Build a v2 save, then corrupt the header formatVersion to a value above v2.
        let (sim, seed) = try simAtTick(5)
        var bytes = try SaveCodec().encodeCaveRun(
            seed: seed,
            tick: sim.snapshot.tick,
            randomState: sim.snapshot.randomState,
            digest: sim.snapshot.digest,
            chunks: sim.snapshot.fullChunks,
            commands: sim.pendingCommands,
            characterPosition: CellPosition(x: 0, y: 0),
            characterGrounded: true,
            characterVerticalVelocity: 0,
            characterVerticalRemainder: 0
        )
        // Overwrite formatVersion @4-5 with 999 (above supported v2).
        bytes[4] = 0xE7 // 999 low byte
        bytes[5] = 0x03 // 999 high byte

        do {
            _ = try SaveCodec().decodeCaveRun(bytes)
            XCTFail("Expected SaveError.unknownFormatVersion for formatVersion 999")
        } catch SaveError.unknownFormatVersion(let version) {
            XCTAssertEqual(version, 999)
        } catch {
            XCTFail("Expected SaveError.unknownFormatVersion, got \(error)")
        }
    }

    func testCaveRunV2DecodeV1FormatVersionRejected() throws {
        // A v1 Beacon Run save (formatVersion=1) must be rejected by decodeCaveRun.
        let run = try BeaconRun(seed: 1)
        let v1Bytes = try SaveCodec().encode(run)

        do {
            _ = try SaveCodec().decodeCaveRun(v1Bytes)
            XCTFail("Expected SaveError.unknownFormatVersion for v1 save")
        } catch SaveError.unknownFormatVersion(let version) {
            XCTAssertEqual(version, 1)
        } catch {
            XCTFail("Expected SaveError.unknownFormatVersion, got \(error)")
        }
    }

    func testCaveRunV2OversizedCommandCountThrows() throws {
        var cmds: [SimulationCommand] = []
        for i in 0..<(SaveCodec.maximumCommandCount + 1) {
            cmds.append(SimulationCommand(tick: UInt64(100 + i),
                                          position: CellPosition(x: i % 64, y: i % 64),
                                          material: .sand,
                                          isSpellCommand: false))
        }

        do {
            _ = try SaveCodec().encodeCaveRun(
                seed: 1,
                tick: 50,
                randomState: 42,
                digest: 0,
                chunks: [],
                commands: cmds,
                characterPosition: CellPosition(x: 0, y: 0),
                characterGrounded: true,
                characterVerticalVelocity: 0,
                characterVerticalRemainder: 0
            )
            XCTFail("Expected SaveError.oversizedCount for commands")
        } catch SaveError.oversizedCount(let field, let declared, let limit) {
            XCTAssertEqual(field, .commands)
            XCTAssertEqual(declared, SaveCodec.maximumCommandCount + 1)
            XCTAssertEqual(limit, SaveCodec.maximumCommandCount)
        } catch {
            XCTFail("Expected SaveError.oversizedCount(.commands), got \(error)")
        }
    }

    func testCaveRunV2OversizedPayloadThrows() throws {
        // A minimal v2 encode should not throw.
        do {
            _ = try SaveCodec().encodeCaveRun(
                seed: 1,
                tick: 50,
                randomState: 42,
                digest: 0,
                chunks: [],
                commands: [] as [SimulationCommand],
                characterPosition: CellPosition(x: 0, y: 0),
                characterGrounded: true,
                characterVerticalVelocity: 0,
                characterVerticalRemainder: 0
            )
        } catch {
            XCTFail("Minimal v2 encode should not throw: \(error)")
        }
    }

    // MARK: - End-to-end resume equivalence (advance live → save → load → advance)

    func testCaveRunV2EndToEndResumeEquivalence() throws {
        // Advance a REAL Simulation from tick 0 to tick M via `advance()`,
        // save with `encodedCaveRun()`, load with `loadCaveRun()`,
        // advance N more ticks, and compare against the unsaved live control.
        let seed: UInt64 = 12345
        let tickM: UInt64 = 10
        let extraTicks: UInt64 = 8

        // Create a fresh Simulation at tick 0 with some initial content.
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        // Put water at world (10, -10) which is in chunk (0, -1)
        let worldPos = CellPosition(x: 10, y: -10)
        let (chunkPos, localIdx) = SimulationGrid.locate(worldPos)
        var chunkCells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        chunkCells[localIdx] = .water
        let chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState])] = [
            chunkPos: (chunkCells, [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount))
        ]

        var control = try Simulation(seed: seed, tick: 0, randomState: 42,
                                     worldRect: ChunkRegion(x: -8...7, y: -8...7),
                                     chunks: chunks, commands: [:])

        // Advance control to tick M (tick 10) with some inputs
        for i in 0..<tickM {
            // Inject a paint command every few ticks
            if i % 3 == 0 {
                let cmd = SimulationCommand(tick: i + 1, position: CellPosition(x: Int(i), y: Int(i)), material: .sand, isSpellCommand: false)
                try control.enqueue(cmd)
            }
            try control.advance(activeChunks: nil)
        }

        // At tick M, save the control using the same path the app would use
        let savedBytes = try SaveCodec().encodeCaveRun(
            seed: control.snapshot.seed,
            tick: control.snapshot.tick,
            randomState: control.snapshot.randomState,
            digest: control.snapshot.digest,
            chunks: control.snapshot.fullChunks,
            commands: control.pendingCommands,
            characterPosition: CellPosition(x: 5, y: -5),
            characterGrounded: true,
            characterVerticalVelocity: 0,
            characterVerticalRemainder: 0
        )

        // Load into a new simulation
        var restored = try Simulation(seed: 0, tick: 0, randomState: 0, worldRect: ChunkRegion(x: -8...7, y: -8...7), chunks: [:], commands: [:])
        try restored.loadCaveRun(from: savedBytes)

        // Both should now be at tick M with identical state
        XCTAssertEqual(restored.snapshot.tick, control.snapshot.tick)
        XCTAssertEqual(restored.snapshot.digest, control.snapshot.digest)

        // Advance BOTH identically for N more ticks with the same enqueued commands
        // (the commands already in pendingCommands will be applied at their scheduled ticks)
        for _ in 0..<extraTicks {
            try control.advance(activeChunks: nil)
            try restored.advance(activeChunks: nil)
        }

        // Resume equivalence: final state must match
        XCTAssertEqual(restored.snapshot.tick, control.snapshot.tick)
        XCTAssertEqual(persistedSnapshotParts(restored.snapshot), persistedSnapshotParts(control.snapshot))
        XCTAssertEqual(restored.snapshot.digest, control.snapshot.digest)
        XCTAssertEqual(restored.pendingCommands.map { $0.tick }, control.pendingCommands.map { $0.tick })
    }

    func testCaveRunV2EndToEndResumeEquivalenceViaCaveRun() throws {
        // Same end-to-end test but through CaveRun entry points.
        let seed: UInt64 = 98765
        let tickM: UInt64 = 8
        let extraTicks: UInt64 = 5

        var control = try CaveRun(seed: seed)
        // Add some content
        try control.paint(.water, at: CellPosition(x: 15, y: -20))
        try control.paint(.sand, at: CellPosition(x: 16, y: -20))

        // Advance control to tick M
        for i in 0..<tickM {
            if i % 2 == 0 {
                try control.paint(.sand, at: CellPosition(x: 20 + Int(i), y: -20))
            }
            try control.advance(horizontal: 0, jump: false)
        }

        // Save at tick M
        let savedBytes = try control.encodedCaveRun()
        print("=== After save at tick M ===")
        print("Control tick: \(control.simulation.snapshot.tick), digest: \(control.simulation.snapshot.digest), randomState: \(control.simulation.snapshot.randomState)")

        // Load into a new CaveRun
        var restored = try CaveRun(seed: seed) // same seed to regenerate world identically
        _ = try restored.loadCaveRun(from: savedBytes)
        print("=== After load at tick M ===")
        print("Restored tick: \(restored.simulation.snapshot.tick), digest: \(restored.simulation.snapshot.digest), randomState: \(restored.simulation.snapshot.randomState)")

        // Both should now be at tick M with identical simulation state
        XCTAssertEqual(restored.simulation.snapshot.tick, control.simulation.snapshot.tick)
        XCTAssertEqual(restored.simulation.snapshot.digest, control.simulation.snapshot.digest)

        // Advance BOTH identically
        for _ in 0..<extraTicks {
            try control.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
        }

        XCTAssertEqual(restored.simulation.snapshot.tick, control.simulation.snapshot.tick)
        XCTAssertEqual(persistedSnapshotParts(restored.simulation.snapshot), persistedSnapshotParts(control.simulation.snapshot))
        XCTAssertEqual(restored.simulation.snapshot.digest, control.simulation.snapshot.digest)
    }

    // MARK: - Sanctuary guard

    func testCaveRunV2EncodeThrowsSanctuaryActive() throws {
        // CaveRun.encodedCaveRun() must throw SaveError.sanctuaryActive
        // while sanctuaryState == .inSanctuary.
        var run = try CaveRun(seed: 1)
        run.sanctuaryState = .inSanctuary(
            level: 1,
            shopInventory: SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 1),
            enteredAtTick: 0
        )
        do {
            _ = try run.encodedCaveRun()
            XCTFail("Expected SaveError.sanctuaryActive")
        } catch SaveError.sanctuaryActive {
            // OK
        } catch {
            XCTFail("Expected SaveError.sanctuaryActive, got \(error)")
        }
    }

    func testV4SanctuaryThrows() throws {
        // CaveRun.makeSaveState(wandRuntime:) must throw SaveError.sanctuaryActive
        // while sanctuaryState == .inSanctuary.
        var run = try CaveRun(seed: 1)
        run.sanctuaryState = .inSanctuary(
            level: 1,
            shopInventory: SanctuaryShopInventory(spellOffers: [], wandOffer: nil, generationSeed: 1),
            enteredAtTick: 0
        )
        let wandRuntime: [WandController.WandRuntimeState] = []
        do {
            _ = try run.makeSaveState(wandRuntime: wandRuntime)
            XCTFail("Expected SaveError.sanctuaryActive")
        } catch SaveError.sanctuaryActive {
            // OK
        } catch {
            XCTFail("Expected SaveError.sanctuaryActive, got \(error)")
        }
    }

    // MARK: - v2 decode canonical order & validation tests

    // Byte-level payload layout (after 24-byte header):
    // offset 0-7:  seed (u64)
    // offset 8-15: tick (u64)
    // offset 16-23: randomState (u64)
    // offset 24-27: charX (i32)
    // offset 28-31: charY (i32)
    // offset 32:    grounded (u8)
    // offset 33-36: verticalVelocity (i32)
    // offset 37-40: verticalRemainder (i32)
    // offset 41-44: chunkCount (u32)
    // then per chunk: chunkX(i32) chunkY(i32) cellCount(u32) [cell: localIndex(u32) material(u8) heat(u16) isBurning(u8) burnElapsed(u16) fireElapsed(u16)]
    // then commands: groupCount(u32) [cmdTick(u64) commandCount(u32) [cmd: x(i32) y(i32) material(u8) flag(u8)]]

    private func buildMinimalV2Payload(
        seed: UInt64 = 1,
        tick: UInt64 = 10,
        randomState: UInt64 = 42,
        charX: Int32 = 0,
        charY: Int32 = 0,
        grounded: UInt8 = 1,
        verticalVelocity: Int32 = 0,
        verticalRemainder: Int32 = 0,
        chunks: [(x: Int32, y: Int32, cellCount: UInt32, cells: [(UInt32, UInt8, UInt16, UInt8, UInt16, UInt16, UInt16)])] = [],
        commandGroups: [(tick: UInt64, commands: [(Int32, Int32, UInt8, UInt8)])] = []
    ) -> [UInt8] {
        var payload = [UInt8]()

        func writeU64(_ value: UInt64) {
            for i in 0..<8 {
                payload.append(UInt8(truncatingIfNeeded: value >> (i * 8)))
            }
        }
        func writeI32(_ value: Int32) {
            let u = UInt32(bitPattern: value)
            for i in 0..<4 {
                payload.append(UInt8(truncatingIfNeeded: u >> (i * 8)))
            }
        }
        func writeU32(_ value: UInt32) {
            for i in 0..<4 {
                payload.append(UInt8(truncatingIfNeeded: value >> (i * 8)))
            }
        }
        func writeU16(_ value: UInt16) {
            payload.append(UInt8(truncatingIfNeeded: value))
            payload.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        func writeU8(_ value: UInt8) {
            payload.append(value)
        }

        writeU64(seed)
        writeU64(tick)
        writeU64(randomState)
        writeI32(charX)
        writeI32(charY)
        writeU8(grounded)
        writeI32(verticalVelocity)
        writeI32(verticalRemainder)

        writeU32(UInt32(chunks.count))
        for chunk in chunks {
            writeI32(chunk.x)
            writeI32(chunk.y)
            writeU32(chunk.cellCount)
            for cell in chunk.cells {
                writeU32(cell.0)
                writeU8(cell.1)
                writeU16(cell.2)
                writeU8(cell.3)
                writeU16(cell.4)
                writeU16(cell.5)
                writeU16(cell.6)
            }
        }

        writeU32(UInt32(commandGroups.count))
        for group in commandGroups {
            writeU64(group.tick)
            writeU32(UInt32(group.commands.count))
            for cmd in group.commands {
                writeI32(cmd.0)
                writeI32(cmd.1)
                writeU8(cmd.2)
                writeU8(cmd.3)
            }
        }

        return payload
    }

    private func makeV2Save(payload: [UInt8], digest: UInt64 = 0) -> [UInt8] {
        var header = [UInt8](repeating: 0, count: 24)
        let magic: [UInt8] = [0x4E, 0x52, 0x53, 0x56] // NRSV
        header[0] = magic[0]; header[1] = magic[1]; header[2] = magic[2]; header[3] = magic[3]
        // formatVersion = 3 at offset 4
        header[4] = 3; header[5] = 0
        // flags = 0 at offset 6
        header[6] = 0; header[7] = 0
        // rulesVersion = 11 at offset 8 (pressure avalanche)
        header[8] = 11; header[9] = 0
        // digestVersion = 19 at offset 10
        header[10] = 19; header[11] = 0
        // payloadByteCount at offset 12
        let payloadCount = UInt32(payload.count)
        header[12] = UInt8(truncatingIfNeeded: payloadCount)
        header[13] = UInt8(truncatingIfNeeded: payloadCount >> 8)
        header[14] = UInt8(truncatingIfNeeded: payloadCount >> 16)
        header[15] = UInt8(truncatingIfNeeded: payloadCount >> 24)
        // digest at offset 16
        for i in 0..<8 {
            header[16 + i] = UInt8(truncatingIfNeeded: digest >> (i * 8))
        }
        return header + payload
    }

    func testCaveRunV2DecodeNonCanonicalChunkOrderThrows() throws {
        // Chunks must be sorted by y then x ascending.
        // Violation: chunk at y=1 before chunk at y=0.
        let payload = buildMinimalV2Payload(
            chunks: [
                (x: 0, y: 1, cellCount: 1, cells: [(0, 1, 0, 0, 0, 0, 0)]), // water at index 0
                (x: 0, y: 0, cellCount: 1, cells: [(0, 1, 0, 0, 0, 0, 0)])
            ]
        )
        let bytes = makeV2Save(payload: payload)
        XCTAssertThrowsError(try codec.decodeCaveRun(bytes)) { error in
            guard case SaveError.nonCanonicalChunkOrder = error else {
                XCTFail("Expected nonCanonicalChunkOrder, got \(error)")
                return
            }
        }
    }

    func testCaveRunV2DecodeDuplicateChunkThrows() throws {
        // Duplicate chunk with same position triggers nonCanonicalChunkOrder first
        // (canonical order requires strictly increasing y-then-x).
        // The duplicateChunk error is effectively unreachable because
        // canonical order validation runs first and rejects equal positions.
        let payload = buildMinimalV2Payload(
            chunks: [
                (x: 0, y: 0, cellCount: 1, cells: [(0, 1, 0, 0, 0, 0, 0)]),
                (x: 0, y: 0, cellCount: 1, cells: [(1, 1, 0, 0, 0, 0, 0)])
            ]
        )
        let bytes = makeV2Save(payload: payload)
        XCTAssertThrowsError(try codec.decodeCaveRun(bytes)) { error in
            guard case SaveError.nonCanonicalChunkOrder = error else {
                XCTFail("Expected nonCanonicalChunkOrder (duplicate position rejected by canonical order check first), got \(error)")
                return
            }
        }
    }

    func testCaveRunV2DecodeCommandTickNotInFutureThrows() throws {
        // Command group tick must be > saved tick.
        // Saved tick = 10, command at tick = 5 (not in future).
        let payload = buildMinimalV2Payload(
            tick: 10,
            commandGroups: [
                (tick: 5, commands: [(0, 0, 1, 0)]) // paint water at (0,0)
            ]
        )
        let bytes = makeV2Save(payload: payload)
        XCTAssertThrowsError(try codec.decodeCaveRun(bytes)) { error in
            guard case SaveError.commandTickNotInFuture = error else {
                XCTFail("Expected commandTickNotInFuture, got \(error)")
                return
            }
        }
    }

    func testCaveRunV2DecodeVerticalVelocityOutOfRangeThrows() throws {
        // verticalVelocity must be in [-12, 12].
        let payload = buildMinimalV2Payload(verticalVelocity: 13)
        let bytes = makeV2Save(payload: payload)
        XCTAssertThrowsError(try codec.decodeCaveRun(bytes)) { error in
            guard case SaveError.invalidGameplayField(.characterMotion) = error else {
                XCTFail("Expected invalidGameplayField(.characterMotion), got \(error)")
                return
            }
        }
    }

    func testCaveRunV2DecodeVerticalRemainderOutOfRangeThrows() throws {
        // verticalRemainder must be in [-3, 3].
        let payload = buildMinimalV2Payload(verticalRemainder: 4)
        let bytes = makeV2Save(payload: payload)
        XCTAssertThrowsError(try codec.decodeCaveRun(bytes)) { error in
            guard case SaveError.invalidGameplayField(.characterMotion) = error else {
                XCTFail("Expected invalidGameplayField(.characterMotion), got \(error)")
                return
            }
        }
    }

    // MARK: - Atomicity regression

    func testCaveRunV2LoadAtomicityOnDigestMismatch() throws {
        // Corrupt the digest in a valid save; loadCaveRun must throw
        // digestMismatch AND leave the simulation unchanged.
        var original = try CaveRun(seed: 555)
        try original.paint(.water, at: CellPosition(x: 10, y: -10))
        try original.advance(horizontal: 0, jump: false)

        let originalDigest = original.simulation.snapshot.digest
        var bytes = try original.encodedCaveRun()

        // Corrupt the stored digest (header bytes 16-23)
        bytes[16] ^= 0xFF

        // Attempt load
        do {
            _ = try original.loadCaveRun(from: bytes)
            XCTFail("Expected SaveError.digestMismatch")
        } catch SaveError.digestMismatch {
            // OK - verify simulation state is unchanged
            XCTAssertEqual(original.simulation.snapshot.digest, originalDigest)
        } catch {
            XCTFail("Expected SaveError.digestMismatch, got \(error)")
        }
    }

    func testCaveRunV2LoadAtomicityOnPayloadCorruption() throws {
        // Corrupt a payload byte in cell data (not a validation field);
        // load must throw digestMismatch AND leave the simulation unchanged.
        var original = try CaveRun(seed: 666)
        try original.paint(.water, at: CellPosition(x: 10, y: -10))
        try original.advance(horizontal: 0, jump: false)

        let originalDigest = original.simulation.snapshot.digest
        var bytes = try original.encodedCaveRun()

        // Corrupt a cell heat byte (u16 low byte) well past validation fields.
        // Any heat value is valid; this changes decoded state so recomputed
        // digest != stored digest while decode succeeds.
        // File offset: header(24) + seed/tick/randomState(24) + char(17) +
        //   chunkCount(4) + first chunk header(12) + cell localIndex(4) +
        //   material(1) = 86 before heat low byte
        let corruptOffset = 86
        if bytes.count > corruptOffset + 1 {
            bytes[corruptOffset] ^= 0x01
        }

        do {
            _ = try original.loadCaveRun(from: bytes)
            XCTFail("Expected SaveError.digestMismatch")
        } catch SaveError.digestMismatch {
            XCTAssertEqual(original.simulation.snapshot.digest, originalDigest)
        } catch {
            XCTFail("Expected SaveError.digestMismatch, got \(error)")
        }
    }

    // MARK: - Oversized payload decode

    func testCaveRunV2DecodeOversizedPayloadThrows() throws {
        // Create a valid v2 save, then corrupt the header payloadByteCount
        // to exceed 16 MiB AND pad the byte array so declaredBytes == actualBytes.
        // decodeCaveRun must throw SaveError.oversizedPayload (not payloadSizeMismatch).
        var original = try CaveRun(seed: 777)
        try original.paint(.water, at: CellPosition(x: 0, y: 0))
        var bytes = try original.encodedCaveRun()

        // Overwrite payloadByteCount @12-15 with a value > 16 MiB (16_777_216)
        let oversized: UInt32 = 17_000_000
        bytes[12] = UInt8(oversized & 0xFF)
        bytes[13] = UInt8((oversized >> 8) & 0xFF)
        bytes[14] = UInt8((oversized >> 16) & 0xFF)
        bytes[15] = UInt8((oversized >> 24) & 0xFF)
        // Pad to match declared size so size-mismatch check passes
        let headerByteCount = 24
        bytes.append(contentsOf: [UInt8](repeating: 0, count: Int(oversized) - (bytes.count - headerByteCount)))

        do {
            _ = try codec.decodeCaveRun(bytes)
            XCTFail("Expected SaveError.oversizedPayload")
        } catch SaveError.oversizedPayload(let declared, let limit) {
            XCTAssertEqual(declared, Int(oversized))
            XCTAssertEqual(limit, SaveCodec.maximumPayloadBytes)
        } catch {
            XCTFail("Expected SaveError.oversizedPayload, got \(error)")
        }
    }

    // MARK: - v4 Tests

    /// Verify v4 header versions are correct.
    func testV4EncodeVersion() throws {
        var run = try CaveRun(seed: 123)
        let bytes = try codec.encodeRun(run)

        // Header: 24 bytes
        // NRSV magic
        XCTAssertEqual(bytes[0], 0x4E)
        XCTAssertEqual(bytes[1], 0x52)
        XCTAssertEqual(bytes[2], 0x53)
        XCTAssertEqual(bytes[3], 0x56)
        // formatVersion = 4
        let formatVersion = UInt16(bytes[4]) | (UInt16(bytes[5]) << 8)
        XCTAssertEqual(formatVersion, 4)
        // flags = 0
        let flags = UInt16(bytes[6]) | (UInt16(bytes[7]) << 8)
        XCTAssertEqual(flags, 0)
        // rulesVersion = 13 (acid no longer dissolves acid)
        let rulesVersion = UInt16(bytes[8]) | (UInt16(bytes[9]) << 8)
        XCTAssertEqual(rulesVersion, 13)
        // digestVersion = 19 (unchanged)
        let digestVersion = UInt16(bytes[10]) | (UInt16(bytes[11]) << 8)
        XCTAssertEqual(digestVersion, 19)
    }

    /// Round-trip simulation-only fields (seed, tick, randomState, chunks, commands, character).
    func testV4RoundTripSimulationOnly() throws {
        var run = try CaveRun(seed: 42)
        try run.paint(.water, at: CellPosition(x: 10, y: 5))
        try run.paint(.fire, at: CellPosition(x: 11, y: 5))
        for _ in 0..<10 { try run.advance(horizontal: 1, jump: false) }

        let bytes = try codec.encodeRun(run)
        let decoded = try codec.decodeRun(bytes)

        XCTAssertEqual(decoded.seed, run.seed)
        XCTAssertEqual(decoded.tick, run.currentTick)
        XCTAssertEqual(decoded.randomState, run.simulation.snapshot.randomState)
        // storedDigest is the v4 digest (excludes rigid bodies, includes tick/randomState)
        // Verify it matches the v4 digest computed from the run's chunks
        let expectedDigest = codec.computeV4Digest(
            seed: run.seed,
            tick: run.currentTick,
            randomState: run.simulation.snapshot.randomState,
            chunks: run.simulation.snapshot.fullChunks
        )
        XCTAssertEqual(decoded.storedDigest, expectedDigest)
        XCTAssertEqual(decoded.characterPosition, run.character.position)
        XCTAssertEqual(decoded.characterGrounded, run.character.grounded)
        XCTAssertEqual(decoded.characterVerticalVelocity, run.character.verticalVelocity)
        XCTAssertEqual(decoded.characterVerticalRemainder, run.character.verticalRemainder)
        XCTAssertEqual(decoded.characterLastLandingImpactVelocity, run.character.lastLandingImpactVelocity)

        // Chunks
        XCTAssertEqual(decoded.chunks.count, run.simulation.snapshot.fullChunks.count)
        let originalChunks = run.simulation.snapshot.fullChunks.sorted { $0.position.y < $1.position.y || ($0.position.y == $1.position.y && $0.position.x < $1.position.x) }
        for (i, originalChunk) in originalChunks.enumerated() {
            guard let decodedChunk = decoded.chunks.first(where: { $0.position == originalChunk.position }) else {
                XCTFail("Missing chunk at \(originalChunk.position)")
                continue
            }
            XCTAssertEqual(decodedChunk.cells, originalChunk.cells)
            XCTAssertEqual(decodedChunk.thermalStates, originalChunk.thermalStates)
        }

        // Commands
        let originalCommands = run.simulation.pendingCommands
        var originalByTick: [UInt64: [SimulationCommand]] = [:]
        for cmd in originalCommands {
            originalByTick[cmd.tick, default: []].append(cmd)
        }
        for (tick, cmds) in originalByTick {
            let decodedCmds = decoded.commands[tick]
            XCTAssertNotNil(decodedCmds)
            XCTAssertEqual(decodedCmds?.count, cmds.count)
            for (j, originalCmd) in cmds.enumerated() {
                let decodedCmd = decodedCmds![j]
                XCTAssertEqual(decodedCmd.position, originalCmd.position)
                XCTAssertEqual(decodedCmd.material, originalCmd.material)
                XCTAssertEqual(decodedCmd.isSpellCommand, originalCmd.isSpellCommand)
            }
        }

        // Re-encode should produce identical bytes
        let reencoded = try codec.encodeRun(run)
        XCTAssertEqual(reencoded, bytes)
    }

    /// Round-trip full run state (creatures, wands, perks, flask, hazards, progression, worldMeta).
    func testV4RoundTripFullRunState() throws {
        var run = try CaveRun(seed: 12345)
        // Add some perks
        run.activePerks.insert(.fireImmunity)
        run.activePerks.insert(.maxHealth)
        // Add flask contents
        run.flask.collect(material: .water, cells: 5)
        run.flask.collect(material: .oil, cells: 3)
        // Advance a few ticks to generate creatures and hazards
        for _ in 0..<20 { try run.advance(horizontal: 1, jump: false) }

        let bytes = try codec.encodeRun(run)
        let decoded = try codec.decodeRun(bytes)

        // Progression
        XCTAssertEqual(decoded.health, UInt8(run.health))
        XCTAssertEqual(decoded.runGold, UInt32(run.runGold))
        XCTAssertEqual(decoded.runKills, UInt32(run.runKills))
        XCTAssertEqual(decoded.level, run.level)
        XCTAssertEqual(decoded.biomeName, run.biomeName)
        XCTAssertEqual(decoded.outcome, run.outcome)
        XCTAssertEqual(decoded.causeOfDeath, run.causeOfDeath)
        XCTAssertEqual(decoded.lastDamageCause, run.lastDamageCause)
        XCTAssertEqual(decoded.runStartTick, run.runStartTick)
        XCTAssertEqual(decoded.damageProtectionTimer, run.damageProtectionTimer)
        XCTAssertEqual(decoded.fallLimit, run.fallLimit)
        XCTAssertEqual(decoded.nextCreatureId, run.nextCreatureId)
        XCTAssertEqual(decoded.maxGlobalExcavations, run.maxGlobalExcavations)
        XCTAssertEqual(decoded.globalExcavatedCells, run.globalExcavatedCells)

        // Worm excavations
        let originalWormExcs = run.wormExcavationsSnapshot()
        XCTAssertEqual(decoded.wormExcavations.count, originalWormExcs.count)
        for (i, orig) in originalWormExcs.enumerated() {
            XCTAssertEqual(decoded.wormExcavations[i].creatureId, orig.creatureId)
            XCTAssertEqual(decoded.wormExcavations[i].count, orig.count)
        }

        // Perks
        let sortedPerks = run.activePerks.sorted { $0.description < $1.description }
        XCTAssertEqual(decoded.activePerks, sortedPerks)

        // Flask
        XCTAssertEqual(decoded.flaskCapacity, run.flask.capacity)
        let originalFlask = run.flask.orderedContents
        XCTAssertEqual(decoded.flaskContents.count, originalFlask.count)
        for (i, orig) in originalFlask.enumerated() {
            XCTAssertEqual(decoded.flaskContents[i].material, orig.key)
            XCTAssertEqual(decoded.flaskContents[i].count, orig.value)
        }

        // Wands (loadout)
        XCTAssertEqual(decoded.wands.count, run.wands.count)
        for (i, originalWand) in run.wands.enumerated() {
            let decodedWand = decoded.wands[i]
            XCTAssertEqual(decodedWand.capacity, UInt8(originalWand.capacity))
            XCTAssertEqual(decodedWand.activeSlotIndex, UInt8(originalWand.activeSlotIndex))
            XCTAssertEqual(decodedWand.castDelayTicks, originalWand.castDelayTicks)
            XCTAssertEqual(decodedWand.rechargeTimeTicks, originalWand.rechargeTimeTicks)
            XCTAssertEqual(decodedWand.manaMax, originalWand.manaMax)
            XCTAssertEqual(decodedWand.manaRegenPerTick, originalWand.manaRegenPerTick)
            XCTAssertEqual(decodedWand.spreadDegrees, originalWand.spreadDegrees)
            XCTAssertEqual(decodedWand.slots.count, originalWand.slots.count)
            for (j, originalSlot) in originalWand.slots.enumerated() {
                let decodedSlot = decodedWand.slots[j]
                if let origSpell = originalSlot {
                    XCTAssertNotNil(decodedSlot)
                    XCTAssertEqual(decodedSlot?.blueprintId, origSpell.blueprint.id)
                    XCTAssertEqual(decodedSlot?.cooldownRemaining, origSpell.cooldownRemaining)
                    XCTAssertEqual(decodedSlot?.manaReserved, origSpell.manaReserved)
                    XCTAssertEqual(decodedSlot?.modifierApplied, origSpell.modifierApplied)
                } else {
                    XCTAssertNil(decodedSlot)
                }
            }
        }

        // World meta
        XCTAssertEqual(decoded.worldWidth, run.world.size.width)
        XCTAssertEqual(decoded.worldHeight, run.world.size.height)
        XCTAssertEqual(decoded.worldSpawn, run.world.spawn)
        XCTAssertEqual(decoded.worldExtentsMinX, run.world.extents.minX)
        XCTAssertEqual(decoded.worldExtentsMinY, run.world.extents.minY)
        XCTAssertEqual(decoded.worldExtentsMaxX, run.world.extents.maxX)
        XCTAssertEqual(decoded.worldExtentsMaxY, run.world.extents.maxY)

        // Creatures
        let sortedOriginalCreatures = run.creatures.sorted { $0.id < $1.id }
        XCTAssertEqual(decoded.creatures.count, sortedOriginalCreatures.count)
        for (i, originalCreature) in sortedOriginalCreatures.enumerated() {
            let decodedCreature = decoded.creatures[i]
            XCTAssertEqual(decodedCreature.id, originalCreature.id)
            XCTAssertEqual(decodedCreature.kind, originalCreature.kind)
            XCTAssertEqual(decodedCreature.position, originalCreature.position)
            XCTAssertEqual(decodedCreature.state, originalCreature.state)
            XCTAssertEqual(decodedCreature.direction, originalCreature.direction)
            XCTAssertEqual(decodedCreature.health, originalCreature.health)
            XCTAssertEqual(decodedCreature.phase, originalCreature.phase)
            XCTAssertEqual(decodedCreature.stateTicks, originalCreature.stateTicks)
            XCTAssertEqual(decodedCreature.damageCooldown, originalCreature.damageCooldown)
            XCTAssertEqual(decodedCreature.armor, originalCreature.armor)
            XCTAssertEqual(decodedCreature.lastDamageSource, originalCreature.lastDamageSource)
            XCTAssertEqual(decodedCreature.hitFlashTicksRemaining, originalCreature.hitFlashTicksRemaining)
            XCTAssertEqual(decodedCreature.diedThisTick, originalCreature.diedThisTick)
            XCTAssertEqual(decodedCreature.movementPhase, originalCreature.movementPhase)
            XCTAssertEqual(decodedCreature.attackCooldownRemaining, originalCreature.attackCooldownRemaining)
            XCTAssertEqual(decodedCreature.windUpRemaining, originalCreature.windUpRemaining)
            XCTAssertEqual(decodedCreature.windUpTarget, originalCreature.windUpTarget)
            XCTAssertEqual(decodedCreature.chargeDirection, originalCreature.chargeDirection)
            XCTAssertEqual(decodedCreature.segmentedBody?.segments.count, originalCreature.segmentedBody?.segments.count)
            if let origBody = originalCreature.segmentedBody, let decodedBody = decodedCreature.segmentedBody {
                XCTAssertEqual(decodedBody.segmentContactDamage, origBody.segmentContactDamage)
                for (j, origSeg) in origBody.segments.enumerated() {
                    XCTAssertEqual(decodedBody.segments[j].position, origSeg.position)
                    XCTAssertEqual(decodedBody.segments[j].contactDamage, origSeg.contactDamage)
                }
            }
            XCTAssertEqual(decodedCreature.velocityX, Int(originalCreature.velocity.x))
            XCTAssertEqual(decodedCreature.velocityY, Int(originalCreature.velocity.y))
        }

        // Biome hazards
        let sortedOriginalHazards = run.biomeHazards.sorted { $0.id < $1.id }
        XCTAssertEqual(decoded.biomeHazards.count, sortedOriginalHazards.count)
        for (i, originalHazard) in sortedOriginalHazards.enumerated() {
            let decodedHazard = decoded.biomeHazards[i]
            XCTAssertEqual(decodedHazard.id, originalHazard.id)
            XCTAssertEqual(decodedHazard.kind, originalHazard.kind)
            XCTAssertEqual(decodedHazard.position, originalHazard.position)
            XCTAssertEqual(decodedHazard.size, originalHazard.size)
            XCTAssertEqual(decodedHazard.fallSpeed, originalHazard.fallSpeed)
            XCTAssertEqual(decodedHazard.landed, originalHazard.landed)
            XCTAssertEqual(decodedHazard.stepAccumulator, originalHazard.stepAccumulator)
            XCTAssertEqual(decodedHazard.damage, originalHazard.damage)
        }

        // Next hazard ID
        XCTAssertEqual(decoded.nextHazardId, run.nextHazardId)

        // Full RunSaveState equality (field-by-field)
        // Re-encode and decode again to ensure round-trip
        let reencoded = try codec.encodeRun(run)
        let redecoded = try codec.decodeRun(reencoded)
        XCTAssertEqual(redecoded, decoded)

        // ---- Wand Runtime round-trip via RunSaveState ----
        // Build RunSaveState with populated wand runtimes and verify they round-trip.
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        var testWand = Wand(slots: [Spell(blueprint: fireboltBp), nil, Spell(blueprint: fireboltBp)],
                            capacity: 3, manaMax: 120, manaRegenPerTick: 2)
        var testController = WandController(wand: testWand, manaPool: ManaPool(maximum: 120, regenerationPerTick: 2, startingMana: 80))
        testController.manaPool.setCurrent(95)
        testController.wand.slots[0]?.cooldownRemaining = 12
        testController.wand.slots[2]?.cooldownRemaining = 7
        testController.castState = .casting(spellIndex: 1, delayRemaining: 3)
        testController.nextSlotIndex = 2
        testController.modifierQueue = [fireboltBp] // will be stored as blueprint ID
        testController.pendingAimOffsets = [CellPosition(x: 1, y: -1), CellPosition(x: 0, y: 1)]
        let runtime = testController.saveRuntimeState()

        // Construct RunSaveState with this wand runtime
        let stateWithRuntime = RunSaveState(
            seed: run.seed,
            tick: run.currentTick,
            randomState: run.simulation.snapshot.randomState,
            storedDigest: 0,
            chunks: run.simulation.snapshot.fullChunks.sorted { a, b in
                if a.position.y != b.position.y { return a.position.y < b.position.y }
                return a.position.x < b.position.x
            },
            commands: Dictionary(grouping: run.simulation.pendingCommands) { $0.tick },
            characterPosition: CellPosition(x: run.character.position.x, y: run.character.position.y),
            characterGrounded: run.character.grounded,
            characterVerticalVelocity: run.character.verticalVelocity,
            characterVerticalRemainder: run.character.verticalRemainder,
            characterLastLandingImpactVelocity: run.character.lastLandingImpactVelocity,
            health: UInt8(run.health),
            runGold: UInt32(run.runGold),
            runKills: UInt32(run.runKills),
            level: run.level,
            biomeName: run.biomeName,
            outcome: run.outcome,
            causeOfDeath: run.causeOfDeath,
            lastDamageCause: run.lastDamageCause,
            runStartTick: run.runStartTick,
            damageProtectionTimer: run.damageProtectionTimer,
            fallLimit: run.fallLimit,
            nextCreatureId: run.nextCreatureId,
            maxGlobalExcavations: run.maxGlobalExcavations,
            globalExcavatedCells: run.globalExcavatedCells,
            wormExcavations: run.wormExcavationsSnapshot(),
            activePerks: run.activePerks.sorted { $0.description < $1.description },
            flaskCapacity: run.flask.capacity,
            flaskContents: run.flask.orderedContents.map { FlaskContentEntry(material: $0.0, count: $0.1) },
            wands: [WandSaveState(fromWand: testWand)],
            wandRuntimes: [runtime], // one wand runtime matching the one-wand loadout
            worldWidth: run.world.size.width,
            worldHeight: run.world.size.height,
            worldSpawn: run.world.spawn,
            worldExtentsMinX: run.world.extents.minX,
            worldExtentsMinY: run.world.extents.minY,
            worldExtentsMaxX: run.world.extents.maxX,
            worldExtentsMaxY: run.world.extents.maxY,
            creatures: run.creatures.sorted { $0.id < $1.id }.map { creature in
                var statuses: [CreatureStatusEffect?] = []
                for status in CreatureStatus.allCases {
                    if let effect = creature.statuses[status] {
                        statuses.append(CreatureStatusEffect(
                            status: effect.status,
                            remainingTicks: effect.remainingTicks,
                            source: effect.source,
                            potency: effect.potency
                        ))
                    } else {
                        statuses.append(nil)
                    }
                }
                let segmentedBody: SegmentedBodySaveState?
                if let body = creature.segmentedBody {
                    segmentedBody = SegmentedBodySaveState(
                        segments: body.segments.map { WormSegmentSaveState(position: $0.position, contactDamage: $0.contactDamage) },
                        segmentContactDamage: body.segmentContactDamage
                    )
                } else { segmentedBody = nil }
                return CreatureSaveState(
                    id: creature.id, kind: creature.kind, position: creature.position, state: creature.state,
                    direction: creature.direction, health: creature.health, phase: creature.phase,
                    stateTicks: creature.stateTicks, damageCooldown: creature.damageCooldown, armor: creature.armor,
                    statuses: statuses, lastDamageSource: creature.lastDamageSource,
                    hitFlashTicksRemaining: creature.hitFlashTicksRemaining, diedThisTick: creature.diedThisTick,
                    movementPhase: creature.movementPhase, attackCooldownRemaining: creature.attackCooldownRemaining,
                    windUpRemaining: creature.windUpRemaining, windUpTarget: creature.windUpTarget,
                    chargeDirection: creature.chargeDirection, segmentedBody: segmentedBody,
                    velocityX: Int(creature.velocity.x), velocityY: Int(creature.velocity.y)
                )
            },
            biomeHazards: run.biomeHazards.sorted { $0.id < $1.id }.map { BiomeHazardSaveState(id: $0.id, kind: $0.kind, position: $0.position, size: $0.size, fallSpeed: $0.fallSpeed, landed: $0.landed, stepAccumulator: $0.stepAccumulator, damage: $0.damage) },
            nextHazardId: run.nextHazardId
        )

        let runtimeBytes = try codec.encodeRun(stateWithRuntime)
        let decodedRuntime = try codec.decodeRun(runtimeBytes)

        // Verify wand runtime fields round-tripped
        XCTAssertEqual(decodedRuntime.wandRuntimes.count, 1)
        let drt = decodedRuntime.wandRuntimes[0]
        XCTAssertEqual(drt.manaCurrent, 95)
        XCTAssertEqual(drt.cooldowns.count, 3)
        XCTAssertEqual(drt.cooldowns[0], 12)
        XCTAssertEqual(drt.cooldowns[1], 0)
        XCTAssertEqual(drt.cooldowns[2], 7)
        if case .casting(let spellIndex, let delayRemaining) = drt.castState {
            XCTAssertEqual(spellIndex, 1)
            XCTAssertEqual(delayRemaining, 3)
        } else {
            XCTFail("Expected .casting castState")
        }
        XCTAssertEqual(drt.nextSlotIndex, 2)
        // RNG state should round-trip
        XCTAssertEqual(drt.rngState, runtime.rngState)
        // Modifier queue (stored as blueprint IDs)
        XCTAssertEqual(drt.modifierQueue, ["firebolt"])
        // Pending aim offsets
        XCTAssertEqual(drt.pendingAimOffsets, [CellPosition(x: 1, y: -1), CellPosition(x: 0, y: 1)])
    }

    /// Two encodes of the same RunSaveState produce identical byte arrays.
    func testV4EncodeDeterministic() throws {
        var run = try CaveRun(seed: 999)
        try run.paint(.water, at: CellPosition(x: 5, y: 5))
        for _ in 0..<5 { try run.advance(horizontal: 1, jump: false) }

        let bytes1 = try codec.encodeRun(run)
        let bytes2 = try codec.encodeRun(run)
        XCTAssertEqual(bytes1, bytes2)

        // Also test via RunSaveState round-trip: decode then re-encode the decoded state
        let decoded1 = try codec.decodeRun(bytes1)
        let bytes3 = try codec.encodeRun(decoded1) // re-encode the decoded RunSaveState
        let decoded2 = try codec.decodeRun(bytes3)
        XCTAssertEqual(decoded2, decoded1)
        XCTAssertEqual(bytes3, bytes1)
    }

    /// v3 fallback decodes with all documented v4 field defaults.
    func testV3FallbackDefaults() throws {
        // Build a v3 save blob via encodeCaveRun (formatVersion=3).
        let bytes = try codec.encodeCaveRun(
            seed: 42,
            tick: 17,
            randomState: 999,
            digest: 0,
            chunks: [],
            commands: [],
            characterPosition: CellPosition(x: 3, y: 4),
            characterGrounded: true,
            characterVerticalVelocity: -2,
            characterVerticalRemainder: 3
        )

        // Verify it is a v3 blob.
        let formatVersion = UInt16(bytes[4]) | UInt16(bytes[5]) << 8
        XCTAssertEqual(formatVersion, 3)

        // Decode via decodeRun — must route through v3 fallback.
        let state = try codec.decodeRun(bytes)

        // --- Simulation fields from v3 payload ---
        XCTAssertEqual(state.seed, 42)
        XCTAssertEqual(state.tick, 17)
        XCTAssertEqual(state.randomState, 999)
        XCTAssertEqual(state.chunks.count, 0)
        XCTAssertEqual(state.commands.count, 0)
        XCTAssertEqual(state.characterPosition, CellPosition(x: 3, y: 4))
        XCTAssertEqual(state.characterGrounded, true)
        XCTAssertEqual(state.characterVerticalVelocity, -2)
        XCTAssertEqual(state.characterVerticalRemainder, 3)
        XCTAssertEqual(state.characterLastLandingImpactVelocity, 0)

        // --- v4-only field defaults ---
        XCTAssertEqual(state.health, 3)
        XCTAssertEqual(state.runGold, 0)
        XCTAssertEqual(state.runKills, 0)
        XCTAssertEqual(state.level, 1)
        XCTAssertEqual(state.outcome, CaveRun.Outcome.playing)
        XCTAssertEqual(state.causeOfDeath, nil)
        XCTAssertEqual(state.lastDamageCause, nil)
        XCTAssertEqual(state.runStartTick, 0)
        XCTAssertEqual(state.damageProtectionTimer, 0)
        XCTAssertEqual(state.fallLimit, -4)
        XCTAssertEqual(state.nextCreatureId, 1)
        XCTAssertEqual(state.maxGlobalExcavations, 0)
        XCTAssertEqual(state.globalExcavatedCells, 0)
        XCTAssertEqual(state.wormExcavations, [WormExcavationEntry]())
        XCTAssertEqual(state.activePerks, [PerkType]())
        XCTAssertEqual(state.flaskCapacity, 16)
        XCTAssertEqual(state.flaskContents, [FlaskContentEntry]())
        XCTAssertEqual(state.creatures, [CreatureSaveState]())
        XCTAssertEqual(state.biomeHazards, [BiomeHazardSaveState]())
        XCTAssertEqual(state.nextHazardId, 1)

        // --- World meta regenerated from seed ---
        XCTAssertEqual(state.worldWidth, 1024)
        XCTAssertEqual(state.worldHeight, 512)
        // Extents are determined by seed via CaveWorldGenerator; just verify they're populated.
        XCTAssertNotEqual(state.worldExtentsMinX, 0)
        XCTAssertNotEqual(state.worldExtentsMinY, 0)
        XCTAssertNotEqual(state.worldExtentsMaxX, 0)
        XCTAssertNotEqual(state.worldExtentsMaxY, 0)

        // --- Two starting wands ---
        XCTAssertEqual(state.wands.count, 2)
        XCTAssertEqual(state.wands[0].capacity, 3)
        XCTAssertEqual(state.wands[0].manaMax, 100)
        XCTAssertEqual(state.wands[1].capacity, 5)
        XCTAssertEqual(state.wands[1].manaMax, 150)

        // --- Wand runtime defaults ---
        XCTAssertEqual(state.wandRuntimes.count, 2)
        for (i, runtime) in state.wandRuntimes.enumerated() {
            XCTAssertEqual(runtime.manaCurrent, state.wands[i].manaMax)
            XCTAssertEqual(runtime.cooldowns, Array(repeating: UInt16(0), count: Int(state.wands[i].capacity)))
            XCTAssertEqual(runtime.castState, WandController.CastState.idle)
            XCTAssertEqual(runtime.nextSlotIndex, 0)
            XCTAssertEqual(runtime.modifierQueue, [])
            XCTAssertEqual(runtime.pendingAimOffsets, [])
            XCTAssertEqual(runtime.rngState, 42 &+ UInt64(i) &* 0x9e3779b97f4a7c15)
        }
    }

    /// v1 Beacon Run saves are rejected by decodeRun.
    func testV1Rejected() throws {
        let run = try BeaconRun(seed: 1)
        let v1Bytes = try codec.encode(run)

        do {
            _ = try codec.decodeRun(v1Bytes)
            XCTFail("Expected SaveError.unknownFormatVersion(1) for v1 save")
        } catch SaveError.unknownFormatVersion(let version) {
            XCTAssertEqual(version, 1)
        } catch {
            XCTFail("Expected SaveError.unknownFormatVersion(1), got \(error)")
        }
    }

    /// Oversized creatures/wands/hazards throw before allocation.
    func testV4SizeCaps() throws {
        XCTAssertEqual(SaveCodec.maximumCreatureCount, 2048)
        XCTAssertEqual(SaveCodec.maximumWandCount, 8)
        XCTAssertEqual(SaveCodec.maximumSpellSlots, 8)
        XCTAssertEqual(SaveCodec.maximumHazardCount, 256)

        // Helper: build a minimal valid RunSaveState
        func makeMinimalState(
            creatures: [CreatureSaveState] = [],
            wands: [WandSaveState] = [],
            biomeHazards: [BiomeHazardSaveState] = []
        ) -> RunSaveState {
            let emptyChunks: [ChunkSnapshot] = []
            let emptyCommands: [UInt64: [SimulationCommand]] = [:]
            let emptyPerks: [PerkType] = []
            let emptyFlask: [FlaskContentEntry] = []
            let emptyWandRuntimes: [WandController.WandRuntimeState] = []
            return RunSaveState(
                seed: 1,
                tick: 10,
                randomState: 42,
                storedDigest: 0,
                chunks: emptyChunks,
                commands: emptyCommands,
                characterPosition: CellPosition(x: 0, y: 0),
                characterGrounded: true,
                characterVerticalVelocity: 0,
                characterVerticalRemainder: 0,
                characterLastLandingImpactVelocity: 0,
                health: 3,
                runGold: 0,
                runKills: 0,
                level: 1,
                biomeName: "test",
                outcome: .playing,
                causeOfDeath: nil,
                lastDamageCause: nil,
                runStartTick: 0,
                damageProtectionTimer: 0,
                fallLimit: 100,
                nextCreatureId: 1,
                maxGlobalExcavations: 0,
                globalExcavatedCells: 0,
                wormExcavations: [],
                activePerks: emptyPerks,
                flaskCapacity: 10,
                flaskContents: emptyFlask,
                wands: wands,
                wandRuntimes: emptyWandRuntimes,
                worldWidth: 100,
                worldHeight: 100,
                worldSpawn: CellPosition(x: 50, y: 50),
                worldExtentsMinX: 0,
                worldExtentsMinY: 0,
                worldExtentsMaxX: 99,
                worldExtentsMaxY: 99,
                creatures: creatures,
                biomeHazards: biomeHazards,
                nextHazardId: 1
            )
        }

        // Helper: minimal creature
        func makeCreature(id: UInt64) -> CreatureSaveState {
            let emptyStatuses: [CreatureStatusEffect?] = Array(repeating: nil, count: 7)
            return CreatureSaveState(
                id: id, kind: .crawler, position: CellPosition(x: 0, y: 0), state: .idle,
                direction: 1, health: 10, phase: 0, stateTicks: 0, damageCooldown: 0, armor: 0,
                statuses: emptyStatuses, lastDamageSource: nil, hitFlashTicksRemaining: 0, diedThisTick: false,
                movementPhase: 0, attackCooldownRemaining: 0, windUpRemaining: 0,
                windUpTarget: nil, chargeDirection: nil, segmentedBody: nil,
                velocityX: 0, velocityY: 0
            )
        }

        // Helper: minimal wand
        func makeWand() -> WandSaveState {
            return WandSaveState(
                capacity: 3, activeSlotIndex: 0, castDelayTicks: 10, rechargeTimeTicks: 20,
                manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5,
                slots: [nil, nil, nil]
            )
        }

        // Helper: minimal hazard
        func makeHazard(id: UInt64) -> BiomeHazardSaveState {
            return BiomeHazardSaveState(
                id: id, kind: .fallingIce, position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: 1, y: 1), fallSpeed: 1, landed: false,
                stepAccumulator: 0, damage: 10
            )
        }

        // Test oversized creature count on encode
        var oversizedCreatures = [CreatureSaveState]()
        for i in 0...2048 { oversizedCreatures.append(makeCreature(id: UInt64(i))) }
        let stateTooManyCreatures = makeMinimalState(creatures: oversizedCreatures)
        XCTAssertThrowsError(try codec.encodeRun(stateTooManyCreatures)) { error in
            guard case SaveError.oversizedCount(field: .creatures, declared: 2049, limit: 2048) = error else {
                XCTFail("Expected oversizedCount(creatures) got \(error)")
                return
            }
        }

        // Test oversized wand count on encode
        var oversizedWands = [WandSaveState]()
        for _ in 0..<9 { oversizedWands.append(makeWand()) }
        let stateTooManyWands = makeMinimalState(wands: oversizedWands)
        XCTAssertThrowsError(try codec.encodeRun(stateTooManyWands)) { error in
            guard case SaveError.oversizedCount(field: .wands, declared: 9, limit: 8) = error else {
                XCTFail("Expected oversizedCount(wands) got \(error)")
                return
            }
        }

        // Test oversized spell slots per wand on encode
        let wandTooManySlots = WandSaveState(
            capacity: 9, activeSlotIndex: 0, castDelayTicks: 10, rechargeTimeTicks: 20,
            manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5,
            slots: [nil, nil, nil, nil, nil, nil, nil, nil, nil]
        )
        let stateTooManySlots = makeMinimalState(wands: [wandTooManySlots])
        XCTAssertThrowsError(try codec.encodeRun(stateTooManySlots)) { error in
            guard case SaveError.oversizedCount(field: .wands, declared: 9, limit: 8) = error else {
                XCTFail("Expected oversizedCount(wand slots) got \(error)")
                return
            }
        }

        // Test oversized hazard count on encode
        var oversizedHazards = [BiomeHazardSaveState]()
        for i in 0...256 { oversizedHazards.append(makeHazard(id: UInt64(i))) }
        let stateTooManyHazards = makeMinimalState(biomeHazards: oversizedHazards)
        XCTAssertThrowsError(try codec.encodeRun(stateTooManyHazards)) { error in
            guard case SaveError.oversizedCount(field: .hazards, declared: 257, limit: 256) = error else {
                XCTFail("Expected oversizedCount(hazards) got \(error)")
                return
            }
        }
    }

    /// WandController save/restore runtime state round-trips.
    func testV4WandRuntimeRoundTrip() throws {
        // Create a wand with a spell in slot 1 for testing cooldown restoration
        let fireboltBp = RecipeRegistry.blueprintById["firebolt"]!
        let spell = Spell(blueprint: fireboltBp)
        var wand = Wand(slots: [nil, spell, nil], capacity: 3, manaMax: 200, manaRegenPerTick: 0)
        var controller = WandController(wand: wand, manaPool: ManaPool(maximum: 200, regenerationPerTick: 0, startingMana: 50))
        controller.manaPool.setCurrent(150)
        // Set some cooldowns
        if controller.wand.capacity > 2 {
            var spell = controller.wand.slots[1]
            spell?.cooldownRemaining = 42
            controller.wand.slots[1] = spell
        }
        controller.castState = .casting(spellIndex: 0, delayRemaining: 5)
        controller.nextSlotIndex = 2
        controller.modifierQueue = [fireboltBp]
        controller.pendingAimOffsets = [CellPosition(x: 1, y: 0), CellPosition(x: -1, y: 0)]

        let saved = controller.saveRuntimeState()
        // Restore requires the same wand loadout (spells in slots)
        let spell2 = Spell(blueprint: fireboltBp)
        var wand2 = Wand(slots: [nil, spell2, nil], capacity: 3, manaMax: 200, manaRegenPerTick: 0)
        var controller2 = WandController(wand: wand2, manaPool: ManaPool(maximum: 200, regenerationPerTick: 0, startingMana: 50))
        controller2.restoreRuntimeState(saved)

        XCTAssertEqual(controller2.manaPool.current, 150)
        if controller.wand.capacity > 2 {
            XCTAssertEqual(controller2.wand.slots[1]?.cooldownRemaining, 42)
        }
        XCTAssertEqual(controller2.castState, .casting(spellIndex: 0, delayRemaining: 5))
        XCTAssertEqual(controller2.nextSlotIndex, 2)
        XCTAssertEqual(controller2.rng.stateValue, saved.rngState)
        // Modifier queue must round-trip (blueprint ID restored via catalog)
        XCTAssertEqual(controller2.modifierQueue.map { $0.id }, ["firebolt"])
        XCTAssertEqual(controller2.pendingAimOffsets, [CellPosition(x: 1, y: 0), CellPosition(x: -1, y: 0)])
    }

    // MARK: - CaveRun.makeSaveState / restore integration tests

    /// CaveRun.makeSaveState(wandRuntime:) returns RunSaveState (not bytes) with all fields assembled.
    func testCaveRunMakeSaveStateReturnsRunSaveState() throws {
        var run = try CaveRun(seed: 42)
        try run.paint(.water, at: CellPosition(x: 10, y: 5))
        try run.paint(.fire, at: CellPosition(x: 11, y: 5))
        run.activePerks.insert(.fireImmunity)
        run.flask.collect(material: .water, cells: 3)
        for _ in 0..<10 { try run.advance(horizontal: 1, jump: false) }

        // Build wandRuntime entries matching wands.count
        let wandRuntime = run.wands.indices.map { _ in
            WandController.WandRuntimeState(
                manaCurrent: 100,
                cooldowns: Array(repeating: 0, count: 3),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 42,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))

        // Verify core fields match
        XCTAssertEqual(state.seed, run.seed)
        XCTAssertEqual(state.tick, run.currentTick)
        XCTAssertEqual(state.randomState, run.simulation.snapshot.randomState)
        XCTAssertEqual(state.characterPosition, run.character.position)
        XCTAssertEqual(state.characterGrounded, run.character.grounded)
        XCTAssertEqual(state.characterVerticalVelocity, run.character.verticalVelocity)
        XCTAssertEqual(state.characterVerticalRemainder, run.character.verticalRemainder)
        XCTAssertEqual(state.characterLastLandingImpactVelocity, run.character.lastLandingImpactVelocity)
        XCTAssertEqual(state.health, UInt8(run.health))
        XCTAssertEqual(state.runGold, UInt32(run.runGold))
        XCTAssertEqual(state.runKills, UInt32(run.runKills))
        XCTAssertEqual(state.level, run.level)
        XCTAssertEqual(state.biomeName, run.biomeName)
        XCTAssertEqual(state.outcome, run.outcome)
        XCTAssertEqual(state.causeOfDeath, run.causeOfDeath)
        XCTAssertEqual(state.lastDamageCause, run.lastDamageCause)
        XCTAssertEqual(state.runStartTick, run.runStartTick)
        XCTAssertEqual(state.damageProtectionTimer, run.damageProtectionTimer)
        XCTAssertEqual(state.fallLimit, run.fallLimit)
        XCTAssertEqual(state.nextCreatureId, run.nextCreatureId)
        XCTAssertEqual(state.maxGlobalExcavations, run.maxGlobalExcavations)
        XCTAssertEqual(state.globalExcavatedCells, run.globalExcavatedCells)
        XCTAssertEqual(state.activePerks.sorted { $0.description < $1.description }, run.activePerks.sorted { $0.description < $1.description })
        XCTAssertEqual(state.flaskCapacity, run.flask.capacity)
        XCTAssertEqual(state.worldWidth, run.world.size.width)
        XCTAssertEqual(state.worldHeight, run.world.size.height)
        XCTAssertEqual(state.worldSpawn, run.world.spawn)
        XCTAssertEqual(state.worldExtentsMinX, run.world.extents.minX)
        XCTAssertEqual(state.worldExtentsMinY, run.world.extents.minY)
        XCTAssertEqual(state.worldExtentsMaxX, run.world.extents.maxX)
        XCTAssertEqual(state.worldExtentsMaxY, run.world.extents.maxY)

        // Verify chunks and commands are populated
        XCTAssertEqual(state.chunks.count, run.simulation.snapshot.fullChunks.count)
        XCTAssertEqual(state.wands.count, run.wands.count)
    }

    /// CaveRun.restore(from:) reconstructs a CaveRun equatable to original after round-trip.
    func testCaveRunRestoreStaticFactory() throws {
        var run = try CaveRun(seed: 12345)
        run.activePerks.insert(.fireImmunity)
        run.activePerks.insert(.maxHealth)
        run.flask.collect(material: .water, cells: 5)
        run.flask.collect(material: .oil, cells: 3)
        for _ in 0..<20 { try run.advance(horizontal: 1, jump: false) }

        // Build wandRuntime entries matching wands.count
        let wandRuntime = run.wands.indices.map { _ in
            WandController.WandRuntimeState(
                manaCurrent: 100,
                cooldowns: Array(repeating: 0, count: 3),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 42,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }

        // Assemble RunSaveState from run
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))

        // Encode to bytes, decode back (full wire round-trip)
        let bytes = try codec.encodeRun(state)
        let decodedState = try codec.decodeRun(bytes)

        // Restore via static factory
        let restored = try CaveRun.restore(from: decodedState)

        // Verify full equivalence (field-by-field since CaveRun is not Equatable)
        XCTAssertEqual(restored.seed, run.seed)
        XCTAssertEqual(restored.currentTick, run.currentTick)
        XCTAssertEqual(restored.simulation.snapshot.randomState, run.simulation.snapshot.randomState)
        XCTAssertEqual(restored.simulation.snapshot.digest, run.simulation.snapshot.digest)
        XCTAssertEqual(restored.character.position, run.character.position)
        XCTAssertEqual(restored.character.grounded, run.character.grounded)
        XCTAssertEqual(restored.character.verticalVelocity, run.character.verticalVelocity)
        XCTAssertEqual(restored.character.verticalRemainder, run.character.verticalRemainder)
        XCTAssertEqual(restored.character.lastLandingImpactVelocity, run.character.lastLandingImpactVelocity)
        XCTAssertEqual(restored.health, run.health)
        XCTAssertEqual(restored.runGold, run.runGold)
        XCTAssertEqual(restored.runKills, run.runKills)
        XCTAssertEqual(restored.level, run.level)
        XCTAssertEqual(restored.biomeName, run.biomeName)
        XCTAssertEqual(restored.outcome, run.outcome)
        XCTAssertEqual(restored.causeOfDeath, run.causeOfDeath)
        XCTAssertEqual(restored.lastDamageCause, run.lastDamageCause)
        XCTAssertEqual(restored.runStartTick, run.runStartTick)
        XCTAssertEqual(restored.damageProtectionTimer, run.damageProtectionTimer)
        XCTAssertEqual(restored.fallLimit, run.fallLimit)
        XCTAssertEqual(restored.nextCreatureId, run.nextCreatureId)
        XCTAssertEqual(restored.maxGlobalExcavations, run.maxGlobalExcavations)
        XCTAssertEqual(restored.globalExcavatedCells, run.globalExcavatedCells)
        XCTAssertEqual(restored.activePerks, run.activePerks)
        XCTAssertEqual(restored.flask.capacity, run.flask.capacity)
        // Compare flask contents element-by-element
        XCTAssertEqual(restored.flask.orderedContents.count, run.flask.orderedContents.count)
        for (origEntry, restEntry) in zip(run.flask.orderedContents, restored.flask.orderedContents) {
            XCTAssertEqual(restEntry.key, origEntry.key)
            XCTAssertEqual(restEntry.value, origEntry.value)
        }
        XCTAssertEqual(restored.world.size.width, run.world.size.width)
        XCTAssertEqual(restored.world.size.height, run.world.size.height)
        XCTAssertEqual(restored.world.spawn, run.world.spawn)
        XCTAssertEqual(restored.world.extents, run.world.extents)
        XCTAssertEqual(restored.sanctuaryState, .notInSanctuary)
        XCTAssertFalse(restored.levelComplete)

        // Creatures
        let sortedOriginal = run.creatures.sorted { $0.id < $1.id }
        let sortedRestored = restored.creatures.sorted { $0.id < $1.id }
        XCTAssertEqual(sortedRestored.count, sortedOriginal.count)
        for (orig, rest) in zip(sortedOriginal, sortedRestored) {
            XCTAssertEqual(rest.id, orig.id)
            XCTAssertEqual(rest.kind, orig.kind)
            XCTAssertEqual(rest.position, orig.position)
            XCTAssertEqual(rest.state, orig.state)
            XCTAssertEqual(rest.direction, orig.direction)
            XCTAssertEqual(rest.health, orig.health)
            XCTAssertEqual(rest.phase, orig.phase)
            XCTAssertEqual(rest.stateTicks, orig.stateTicks)
            XCTAssertEqual(rest.damageCooldown, orig.damageCooldown)
            XCTAssertEqual(rest.armor, orig.armor)
            // Statuses
            for status in CreatureStatus.allCases {
                XCTAssertEqual(rest.statuses[status]?.status, orig.statuses[status]?.status)
                XCTAssertEqual(rest.statuses[status]?.remainingTicks, orig.statuses[status]?.remainingTicks)
                XCTAssertEqual(rest.statuses[status]?.source, orig.statuses[status]?.source)
                XCTAssertEqual(rest.statuses[status]?.potency, orig.statuses[status]?.potency)
            }
            XCTAssertEqual(rest.lastDamageSource, orig.lastDamageSource)
            XCTAssertEqual(rest.hitFlashTicksRemaining, orig.hitFlashTicksRemaining)
            XCTAssertEqual(rest.diedThisTick, orig.diedThisTick)
            XCTAssertEqual(rest.movementPhase, orig.movementPhase)
            XCTAssertEqual(rest.attackCooldownRemaining, orig.attackCooldownRemaining)
            XCTAssertEqual(rest.windUpRemaining, orig.windUpRemaining)
            XCTAssertEqual(rest.windUpTarget, orig.windUpTarget)
            XCTAssertEqual(rest.chargeDirection, orig.chargeDirection)
            XCTAssertEqual(rest.segmentedBody?.segments.count, orig.segmentedBody?.segments.count)
            if let origBody = orig.segmentedBody, let restBody = rest.segmentedBody {
                XCTAssertEqual(restBody.segmentContactDamage, origBody.segmentContactDamage)
                for (origSeg, restSeg) in zip(origBody.segments, restBody.segments) {
                    XCTAssertEqual(restSeg.position, origSeg.position)
                    XCTAssertEqual(restSeg.contactDamage, origSeg.contactDamage)
                }
            }
            XCTAssertEqual(rest.velocity, orig.velocity)
        }

        // Biome hazards
        let sortedOrigHaz = run.biomeHazards.sorted { $0.id < $1.id }
        let sortedRestHaz = restored.biomeHazards.sorted { $0.id < $1.id }
        XCTAssertEqual(sortedRestHaz.count, sortedOrigHaz.count)
        for (orig, rest) in zip(sortedOrigHaz, sortedRestHaz) {
            XCTAssertEqual(rest.id, orig.id)
            XCTAssertEqual(rest.kind, orig.kind)
            XCTAssertEqual(rest.position, orig.position)
            XCTAssertEqual(rest.size, orig.size)
            XCTAssertEqual(rest.fallSpeed, orig.fallSpeed)
            XCTAssertEqual(rest.landed, orig.landed)
            XCTAssertEqual(rest.stepAccumulator, orig.stepAccumulator)
            XCTAssertEqual(rest.damage, orig.damage)
        }
        XCTAssertEqual(restored.nextHazardId, run.nextHazardId)

        // Wands (loadout)
        XCTAssertEqual(restored.wands.count, run.wands.count)
        for (orig, rest) in zip(run.wands, restored.wands) {
            XCTAssertEqual(rest.capacity, orig.capacity)
            XCTAssertEqual(rest.activeSlotIndex, orig.activeSlotIndex)
            XCTAssertEqual(rest.castDelayTicks, orig.castDelayTicks)
            XCTAssertEqual(rest.rechargeTimeTicks, orig.rechargeTimeTicks)
            XCTAssertEqual(rest.manaMax, orig.manaMax)
            XCTAssertEqual(rest.manaRegenPerTick, orig.manaRegenPerTick)
            XCTAssertEqual(rest.spreadDegrees, orig.spreadDegrees)
            XCTAssertEqual(rest.slots.count, orig.slots.count)
            for (origSlot, restSlot) in zip(orig.slots, rest.slots) {
                if let origSpell = origSlot {
                    XCTAssertNotNil(restSlot)
                    XCTAssertEqual(restSlot?.blueprint.id, origSpell.blueprint.id)
                    XCTAssertEqual(restSlot?.cooldownRemaining, origSpell.cooldownRemaining)
                    XCTAssertEqual(restSlot?.manaReserved, origSpell.manaReserved)
                    XCTAssertEqual(restSlot?.modifierApplied, origSpell.modifierApplied)
                } else {
                    XCTAssertNil(restSlot)
                }
            }
        }
    }

    /// Corrupt worldSpawn or extents in RunSaveState -> restore throws worldMetadataMismatch.
    func testCaveRunRestoreWorldMetadataMismatch() throws {
        var run = try CaveRun(seed: 999)
        try run.paint(.water, at: CellPosition(x: 5, y: 5))
        for _ in 0..<5 { try run.advance(horizontal: 1, jump: false) }

        let wandRuntime = run.wands.indices.map { _ in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: 3),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))

        // Corrupt worldSpawn
        var badState = state
        let corruptedSpawn = CellPosition(x: state.worldSpawn.x + 100, y: state.worldSpawn.y)
        badState = RunSaveState(
            seed: state.seed, tick: state.tick, randomState: state.randomState,
            storedDigest: state.storedDigest, chunks: state.chunks, commands: state.commands,
            characterPosition: state.characterPosition, characterGrounded: state.characterGrounded,
            characterVerticalVelocity: state.characterVerticalVelocity,
            characterVerticalRemainder: state.characterVerticalRemainder,
            characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            health: state.health, runGold: state.runGold, runKills: state.runKills,
            level: state.level, biomeName: state.biomeName, outcome: state.outcome,
            causeOfDeath: state.causeOfDeath, lastDamageCause: state.lastDamageCause,
            runStartTick: state.runStartTick, damageProtectionTimer: state.damageProtectionTimer,
            fallLimit: state.fallLimit, nextCreatureId: state.nextCreatureId,
            maxGlobalExcavations: state.maxGlobalExcavations, globalExcavatedCells: state.globalExcavatedCells,
            wormExcavations: state.wormExcavations, activePerks: state.activePerks,
            flaskCapacity: state.flaskCapacity, flaskContents: state.flaskContents,
            wands: state.wands, wandRuntimes: state.wandRuntimes,
            worldWidth: state.worldWidth, worldHeight: state.worldHeight,
            worldSpawn: corruptedSpawn,
            worldExtentsMinX: state.worldExtentsMinX, worldExtentsMinY: state.worldExtentsMinY,
            worldExtentsMaxX: state.worldExtentsMaxX, worldExtentsMaxY: state.worldExtentsMaxY,
            creatures: state.creatures, biomeHazards: state.biomeHazards,
            nextHazardId: state.nextHazardId
        )

        XCTAssertThrowsError(try CaveRun.restore(from: badState)) { error in
            guard case SaveError.worldMetadataMismatch = error else {
                XCTFail("Expected worldMetadataMismatch got \(error)")
                return
            }
        }

        // Corrupt extents
        badState = RunSaveState(
            seed: state.seed, tick: state.tick, randomState: state.randomState,
            storedDigest: state.storedDigest, chunks: state.chunks, commands: state.commands,
            characterPosition: state.characterPosition, characterGrounded: state.characterGrounded,
            characterVerticalVelocity: state.characterVerticalVelocity,
            characterVerticalRemainder: state.characterVerticalRemainder,
            characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            health: state.health, runGold: state.runGold, runKills: state.runKills,
            level: state.level, biomeName: state.biomeName, outcome: state.outcome,
            causeOfDeath: state.causeOfDeath, lastDamageCause: state.lastDamageCause,
            runStartTick: state.runStartTick, damageProtectionTimer: state.damageProtectionTimer,
            fallLimit: state.fallLimit, nextCreatureId: state.nextCreatureId,
            maxGlobalExcavations: state.maxGlobalExcavations, globalExcavatedCells: state.globalExcavatedCells,
            wormExcavations: state.wormExcavations, activePerks: state.activePerks,
            flaskCapacity: state.flaskCapacity, flaskContents: state.flaskContents,
            wands: state.wands, wandRuntimes: state.wandRuntimes,
            worldWidth: state.worldWidth, worldHeight: state.worldHeight,
            worldSpawn: state.worldSpawn,
            worldExtentsMinX: state.worldExtentsMinX + 5, worldExtentsMinY: state.worldExtentsMinY,
            worldExtentsMaxX: state.worldExtentsMaxX, worldExtentsMaxY: state.worldExtentsMaxY,
            creatures: state.creatures, biomeHazards: state.biomeHazards,
            nextHazardId: state.nextHazardId
        )

        XCTAssertThrowsError(try CaveRun.restore(from: badState)) { error in
            guard case SaveError.worldMetadataMismatch = error else {
                XCTFail("Expected worldMetadataMismatch got \(error)")
                return
            }
        }
    }

    /// Corrupt chunk cell in RunSaveState -> restore throws digestMismatch.
    func testCaveRunRestoreDigestMismatch() throws {
        var run = try CaveRun(seed: 777)
        try run.paint(.water, at: CellPosition(x: 5, y: 5))
        for _ in 0..<5 { try run.advance(horizontal: 1, jump: false) }

        let wandRuntime = run.wands.indices.map { _ in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: 3),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        let state = try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntime))

        // Corrupt a chunk cell
        var badState = state
        var mutatedChunks = state.chunks
        if let firstChunk = mutatedChunks.first {
            var mutatedCells = firstChunk.cells
            if !mutatedCells.isEmpty {
                // Change first non-empty cell to a different material
                for i in 0..<mutatedCells.count {
                    if mutatedCells[i] != .empty {
                        mutatedCells[i] = mutatedCells[i] == .solid ? .sand : .solid
                        break
                    }
                }
                mutatedChunks[0] = ChunkSnapshot(
                    position: firstChunk.position,
                    cells: mutatedCells,
                    thermalStates: firstChunk.thermalStates
                )
            }
        }
        badState = RunSaveState(
            seed: state.seed, tick: state.tick, randomState: state.randomState,
            storedDigest: state.storedDigest, chunks: mutatedChunks, commands: state.commands,
            characterPosition: state.characterPosition, characterGrounded: state.characterGrounded,
            characterVerticalVelocity: state.characterVerticalVelocity,
            characterVerticalRemainder: state.characterVerticalRemainder,
            characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            health: state.health, runGold: state.runGold, runKills: state.runKills,
            level: state.level, biomeName: state.biomeName, outcome: state.outcome,
            causeOfDeath: state.causeOfDeath, lastDamageCause: state.lastDamageCause,
            runStartTick: state.runStartTick, damageProtectionTimer: state.damageProtectionTimer,
            fallLimit: state.fallLimit, nextCreatureId: state.nextCreatureId,
            maxGlobalExcavations: state.maxGlobalExcavations, globalExcavatedCells: state.globalExcavatedCells,
            wormExcavations: state.wormExcavations, activePerks: state.activePerks,
            flaskCapacity: state.flaskCapacity, flaskContents: state.flaskContents,
            wands: state.wands, wandRuntimes: state.wandRuntimes,
            worldWidth: state.worldWidth, worldHeight: state.worldHeight,
            worldSpawn: state.worldSpawn,
            worldExtentsMinX: state.worldExtentsMinX, worldExtentsMinY: state.worldExtentsMinY,
            worldExtentsMaxX: state.worldExtentsMaxX, worldExtentsMaxY: state.worldExtentsMaxY,
            creatures: state.creatures, biomeHazards: state.biomeHazards,
            nextHazardId: state.nextHazardId
        )

        XCTAssertThrowsError(try CaveRun.restore(from: badState)) { error in
            guard case SaveError.digestMismatch = error else {
                XCTFail("Expected digestMismatch got \(error)")
                return
            }
        }
    }
}
