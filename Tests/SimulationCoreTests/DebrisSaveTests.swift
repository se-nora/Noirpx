import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Live debris in the run digests and in both save formats: Cave Run saves
/// ("NRSV") and streamed run saves ("NRSW").
final class DebrisSaveTests: DebrisSaveTestCase {
    /// Most ticks each leg of the streamed route may take.
    private static let legTickLimit = 2_000

    // MARK: - Resume

    func testCaveRunResumeMatchesUninterrupted() throws {
        var run = try settledCaveRun()
        let pocket = try XCTUnwrap(try enclosedRock(in: run), "a rock cell enclosed by rock")
        try run.paint(.water, at: pocket)
        try run.advance(horizontal: 0, jump: false)
        let center = bodyCenter(of: run.character)
        run.mutateSimulation {
            $0.restoreDebris(DebrisState(particles: [
                particle(1, .sand, at: center, velocityY: 512),
                particle(2, .solid, at: center, velocityX: 128, velocityY: 512),
                particle(3, .solid, at: pocket, lifetime: 0),
                particle(4, .sand, at: center, velocityX: -128, velocityY: 384),
            ], nextId: 10))
        }
        for _ in 0..<2 { try run.advance(horizontal: 0, jump: false) }
        let saved = run.simulation.debrisState
        XCTAssertEqual(saved.particles.map(\.id), [1, 2, 3, 4])
        XCTAssertEqual(saved.particles.map(\.lifetimeTicks), [118, 118, 0, 118], "three fly and one waits")

        let decoded = try caveCodec.decodeRun(try caveCodec.encodeRun(saveState(of: run)))
        XCTAssertEqual(decoded.debris, saved)
        var restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(restored.simulation.debrisState, saved)
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)

        for tick in 1...200 where !run.simulation.debrisState.particles.isEmpty {
            if tick == 20 {
                XCTAssertEqual(run.simulation.debrisState.particles.map(\.id), [3], "the flying debris has landed")
                try run.paint(.empty, at: pocket)
                try restored.paint(.empty, at: pocket)
            }
            try run.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "tick \(tick)")
            XCTAssertEqual(restored.simulation.debrisState, run.simulation.debrisState, "tick \(tick)")
        }
        XCTAssertEqual(restored.simulation.debrisState, DebrisState(nextId: 10), "all debris has landed")
        XCTAssertEqual(try restored.simulation.snapshot.material(at: pocket), .solid)
    }

    /// One save holds both the boss block of an engaged fight and debris flying
    /// and waiting.
    func testBossLevelResumeMatchesUninterrupted() throws {
        try skipUnlessSlowTier()
        var run = try CaveRun(seed: DailyWorld.seed, level: CaveRun.bossLevel)
        XCTAssertTrue(run.placeCharacterInBossArena())
        run.testSetHealth(100)
        try run.advance(horizontal: 0, jump: false)
        XCTAssertEqual(run.boss?.status, .engaged)
        let pocket = try XCTUnwrap(try enclosedRock(in: run), "a rock cell enclosed by rock")
        try run.paint(.water, at: pocket)
        run.testSetHealth(100)
        try run.advance(horizontal: 0, jump: false)
        let center = bodyCenter(of: run.character)
        run.mutateSimulation {
            $0.restoreDebris(DebrisState(particles: [
                particle(1, .sand, at: center, velocityY: 512),
                particle(2, .solid, at: pocket, lifetime: 0),
            ], nextId: 10))
        }
        run.testSetHealth(100)
        try run.advance(horizontal: 0, jump: false)
        let saved = run.simulation.debrisState
        XCTAssertEqual(saved.particles.map(\.lifetimeTicks), [119, 0], "one flies and one waits")

        let decoded = try caveCodec.decodeRun(try caveCodec.encodeRun(saveState(of: run)))
        XCTAssertNotNil(decoded.boss)
        XCTAssertEqual(decoded.debris, saved)
        var restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)

        for tick in 1...200 where !run.simulation.debrisState.particles.isEmpty {
            if tick == 20 {
                XCTAssertEqual(run.simulation.debrisState.particles.map(\.id), [2], "the flying debris has landed")
                try run.paint(.empty, at: pocket)
                try restored.paint(.empty, at: pocket)
            }
            run.testSetHealth(100)
            restored.testSetHealth(100)
            try run.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "tick \(tick)")
        }
        XCTAssertEqual(run.simulation.debrisState, DebrisState(nextId: 10), "all debris has landed")
        XCTAssertEqual(restored.simulation.debrisState, run.simulation.debrisState)
    }

    /// The run is saved a chunk ring away from its start with debris flying
    /// beside the character, waiting in a sealed pocket above it and held in
    /// the evicted start chunk, then walks back until all of it has landed.
    /// The script plays in the first band whose gallery carries it.
    func testStreamedRunResumeMatchesUninterrupted() throws {
        try skipUnlessSlowTier()
        try GalleryBandTestSupport.inFirstCarryingBand("STREAMED-DEBRIS-RESUME", seed: StreamedRunTests.seed) { band in
            try resumeWithDebris(band: band)
        }
    }

    /// Plays that script in `band`'s gallery. Throws
    /// `GalleryBandTestSupport.Unwalkable` where the gallery's shape stops it.
    private func resumeWithDebris(band: Int) throws {
        var camera = StreamedRunCamera()
        var run = try galleryRun(band: band, camera: &camera)
        GalleryBandTestSupport.keepAlive(&run)
        let homeCell = bodyCenter(of: run.character)
        let homeChunk = ChunkPosition(cell: homeCell)
        var right = GalleryController(direction: 1, band: band, generator: run.world.generator)
        var isHomeEvicted = false
        // A body resting over a cavern would fall out of the gallery.
        func standsInGallery() -> Bool {
            let position = run.character.position
            let floor = run.world.generator.galleryCenterY(band: band, atX: position.x)
                - StreamedWorldGenerator.galleryHalfHeight
            return run.character.grounded && position.y >= floor - 8
        }
        for _ in 0..<Self.legTickLimit where !isHomeEvicted || !standsInGallery() {
            let input = right.input(for: run.character)
            let report = try run.advance(horizontal: input.horizontal, jump: input.jump,
                                         heldJump: input.heldJump) { camera.residency(focus: $0) }
            isHomeEvicted = isHomeEvicted || report.evicted.contains(homeChunk)
        }
        guard standsInGallery(), isHomeEvicted else {
            // Staying resident past the keep gap is a failure, not the gallery's shape.
            let visible = camera.residency(focus: run.focus).visible
            XCTAssertTrue(isHomeEvicted
                          || StreamedWorld.chunkGap(homeChunk, to: visible) <= StreamedWorld.priorityKeepGap,
                          "the start chunk is evicted past the keep gap")
            throw GalleryBandTestSupport.Unwalkable(reason: "the walk right stops at \(run.character.position), "
                                                    + (isHomeEvicted ? "off the gallery floor"
                                                                     : "the start chunk resident"), in: run)
        }
        try settle(&run, camera: &camera)
        GalleryBandTestSupport.restoreSavableHealth(&run)

        guard let pocket = try enclosedRock(above: run) else {
            throw GalleryBandTestSupport.Unwalkable(reason: "no rock ceiling above \(run.character.position)",
                                                    in: run)
        }
        XCTAssertTrue(try run.paint(.water, at: pocket))
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        let center = bodyCenter(of: run.character)
        let held = particle(4, .sand, at: homeCell, velocityX: 128, velocityY: 256)
        run = try injecting(DebrisState(particles: [
            particle(1, .sand, at: center, velocityY: 512),
            particle(2, .solid, at: center, velocityX: 128, velocityY: 512),
            particle(3, .solid, at: pocket, lifetime: 0),
            held,
        ], nextId: 10), into: run)
        for _ in 0..<2 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }

        let saved = run.world.simulation.debrisState
        XCTAssertEqual(saved.particles.map(\.id), [1, 2, 3, 4])
        XCTAssertEqual(saved.particles.map(\.lifetimeTicks), [118, 118, 0, 120], "two fly, one waits, one is held")
        XCTAssertEqual(saved.particles.last, held)
        XCTAssertFalse(run.residentChunks.contains(homeChunk), "the held particle's chunk is not resident")
        XCTAssertEqual(run.character.liquidRemainderXQ8, 0, "a save keeps no liquid carry")
        XCTAssertEqual(run.character.liquidRemainderYQ8, 0, "a save keeps no liquid carry")

        let bytes = try streamedCodec.encode(run, wands: .streamedRunStart(seed: run.seed))
        var restored = try streamedCodec.decode(bytes, workers: 4).run
        restored.testDisableCreatures()
        XCTAssertEqual(restored.world.simulation.debrisState, saved)
        XCTAssertEqual(restored.stateDigest, run.stateDigest)

        var restoredCamera = StreamedRunCamera()
        var left = GalleryController(direction: -1, band: band, generator: run.world.generator)
        var hasHomeReturned = false
        for tick in 1...Self.legTickLimit where !run.world.simulation.debrisState.particles.isEmpty {
            if tick == 5 {
                XCTAssertTrue(try run.paint(.empty, at: pocket))
                XCTAssertTrue(try restored.paint(.empty, at: pocket))
            }
            let input = left.input(for: run.character)
            let expected = try run.advance(horizontal: input.horizontal, jump: input.jump,
                                           heldJump: input.heldJump) { camera.residency(focus: $0) }
            let report = try restored.advance(horizontal: input.horizontal, jump: input.jump,
                                              heldJump: input.heldJump) { restoredCamera.residency(focus: $0) }
            XCTAssertEqual(report.installed, expected.installed, "tick \(tick)")
            XCTAssertEqual(report.evicted, expected.evicted, "tick \(tick)")
            XCTAssertEqual(restored.stateDigest, run.stateDigest, "tick \(tick)")
            hasHomeReturned = hasHomeReturned || run.residentChunks.contains(homeChunk)
            if !hasHomeReturned {
                XCTAssertTrue(run.world.simulation.debrisState.particles.contains(held),
                              "held debris waits for its chunk: tick \(tick)")
            }
        }
        // Only a start chunk that never came back, its debris still held, can
        // be the gallery's shape.
        if !hasHomeReturned && run.world.simulation.debrisState.particles.contains(held) {
            let gap = StreamedWorld.chunkGap(homeChunk, to: camera.residency(focus: run.focus).visible)
            XCTAssertGreaterThan(gap, StreamedWorld.priorityLoadGap, "the start chunk is missing inside the load range")
            throw GalleryBandTestSupport.Unwalkable(
                reason: "the walk left stops at \(run.character.position), the start chunk \(gap) chunks out of view",
                in: run)
        }
        XCTAssertTrue(hasHomeReturned, "the start chunk came back")
        XCTAssertEqual(run.world.simulation.debrisState, DebrisState(nextId: 10), "all debris has landed")
        XCTAssertEqual(restored.world.simulation.debrisState, run.world.simulation.debrisState)
    }

    /// Debris whose only empty cells are the player's body waits there, and
    /// still does on the first tick after a resume, before anything else has
    /// told the restored world where the body is.
    func testResumeWithDebrisAgainstPlayerBody() throws {
        var cave = try settledCaveRun()
        for cell in ring(around: cave.character) { try cave.paint(.solid, at: cell) }
        try cave.advance(horizontal: 0, jump: false)
        for cell in cave.character.bodyCells {
            XCTAssertEqual(try cave.simulation.snapshot.material(at: cell), .empty)
        }
        let caveBody = bodyCenter(of: cave.character)
        let caveDebris = DebrisState(particles: [particle(1, .solid, at: caveBody, lifetime: 0)], nextId: 2)
        cave.mutateSimulation { $0.restoreDebris(caveDebris) }
        try cave.advance(horizontal: 0, jump: false)
        XCTAssertEqual(cave.simulation.debrisState, caveDebris)
        var restoredCave = try CaveRun.restore(
            from: try caveCodec.decodeRun(try caveCodec.encodeRun(saveState(of: cave))))
        let caveLid = lid(over: cave.character)
        for tick in 1...12 {
            if tick == 11 {
                XCTAssertEqual(cave.simulation.debrisState, caveDebris, "it never rests in the body")
                try cave.paint(.empty, at: caveLid)
                try restoredCave.paint(.empty, at: caveLid)
            }
            try cave.advance(horizontal: 0, jump: false)
            try restoredCave.advance(horizontal: 0, jump: false)
            XCTAssertEqual(restoredCave.simulation.debrisState, cave.simulation.debrisState, "tick \(tick)")
            XCTAssertEqual(restoredCave.sessionDigest, cave.sessionDigest, "tick \(tick)")
        }
        XCTAssertEqual(restoredCave.simulation.debrisState.particles, [])
        XCTAssertEqual(try restoredCave.simulation.snapshot.material(at: caveLid), .solid)

        var camera = StreamedRunCamera()
        var streamed = try galleryRun(band: Self.streamedBand, camera: &camera)
        for cell in ring(around: streamed.character) { XCTAssertTrue(try streamed.paint(.solid, at: cell)) }
        try streamed.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        for cell in streamed.character.bodyCells {
            XCTAssertEqual(try streamed.snapshot.material(at: cell), .empty)
        }
        let body = bodyCenter(of: streamed.character)
        let debris = DebrisState(particles: [particle(1, .solid, at: body, lifetime: 0)], nextId: 2)
        streamed = try injecting(debris, into: streamed)
        try streamed.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(streamed.world.simulation.debrisState, debris)
        let bytes = try streamedCodec.encode(streamed, wands: .streamedRunStart(seed: streamed.seed))
        var restored = try streamedCodec.decode(bytes).run
        restored.testDisableCreatures()
        var restoredCamera = StreamedRunCamera()
        let streamedLid = lid(over: streamed.character)
        for tick in 1...12 {
            if tick == 11 {
                XCTAssertEqual(streamed.world.simulation.debrisState, debris, "it never rests in the body")
                XCTAssertTrue(try streamed.paint(.empty, at: streamedLid))
                XCTAssertTrue(try restored.paint(.empty, at: streamedLid))
            }
            try streamed.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            try restored.advance(horizontal: 0, jump: false) { restoredCamera.residency(focus: $0) }
            XCTAssertEqual(restored.world.simulation.debrisState, streamed.world.simulation.debrisState,
                           "tick \(tick)")
            XCTAssertEqual(restored.stateDigest, streamed.stateDigest, "tick \(tick)")
        }
        XCTAssertEqual(restored.world.simulation.debrisState.particles, [])
        XCTAssertEqual(try restored.snapshot.material(at: streamedLid), .solid)
    }

    // MARK: - Digest

    /// Each value of the debris state moves both run digests to its own value,
    /// and none of them moves the world digest.
    func testDigestCoversEveryDebrisField() throws {
        let cell = CellPosition(x: 1_000, y: -1_000)
        let first = particle(3, .sand, at: cell, velocityX: 5, velocityY: 6)
        let second = particle(7, .sand, at: cell, lifetime: 0)
        func state(_ changed: DebrisParticle) -> DebrisState {
            DebrisState(particles: [changed, second], nextId: 9)
        }
        func changed(_ change: (inout DebrisParticle) -> Void) -> DebrisState {
            var copy = first
            change(&copy)
            return state(copy)
        }
        let states: [DebrisState] = [
            DebrisState(),
            DebrisState(nextId: 2),
            state(first),
            DebrisState(particles: [first, second], nextId: 10),
            DebrisState(particles: [first], nextId: 9),
            state(particle(4, .sand, at: cell, velocityX: 5, velocityY: 6)),
            state(particle(3, .solid, at: cell, velocityX: 5, velocityY: 6)),
            state(particle(3, .sand, at: cell, velocityX: 5, velocityY: 6, gravity: 127)),
            changed { $0.position.x += 1 },
            changed { $0.position.y += 1 },
            changed { $0.velocity.x += 1 },
            changed { $0.velocity.y += 1 },
            changed { $0.lifetimeTicks -= 1 },
            changed { $0.age += 1 },
            state(particle(3, .sand, at: cell, velocityX: 5, velocityY: 6, origin: .thrown)),
        ] + Self.queuedThrowStates

        var cave = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let caveWorldDigest = cave.simulation.snapshot.digest
        var caveDigests: Set<UInt64> = []
        var streamedDigests: Set<UInt64> = []
        var streamedWorldDigests: Set<UInt64> = []
        for state in states {
            cave.mutateSimulation { $0.restoreDebris(state) }
            XCTAssertEqual(cave.simulation.snapshot.digest, caveWorldDigest)
            caveDigests.insert(cave.sessionDigest)
            let streamed = try streamedRun(debris: state)
            streamedWorldDigests.insert(streamed.snapshot.digest)
            streamedDigests.insert(streamed.stateDigest)
        }
        XCTAssertEqual(caveDigests.count, states.count)
        XCTAssertEqual(streamedDigests.count, states.count)
        XCTAssertEqual(streamedWorldDigests.count, 1)
    }

    /// Queued throws that each differ from the first in one value, in their
    /// order, or in their number.
    private static let queuedThrowStates: [DebrisState] = {
        let first = MaterialThrow(cells: CellRect(minX: 1_000, minY: -1_000, maxX: 1_005, maxY: -996),
                                  impulse: FixedPoint(x: 64, y: 512), cellLimit: 4, matter: .liquid)
        let second = MaterialThrow(cells: CellRect(minX: 1_010, minY: -1_000, maxX: 1_015, maxY: -996),
                                   impulse: FixedPoint(x: -64, y: 512), cellLimit: 4, matter: .sand)
        let changes: [(inout MaterialThrow) -> Void] = [
            { $0.cells = CellRect(minX: 1_001, minY: -1_000, maxX: 1_005, maxY: -996) },
            { $0.cells = CellRect(minX: 1_000, minY: -999, maxX: 1_005, maxY: -996) },
            { $0.cells = CellRect(minX: 1_000, minY: -1_000, maxX: 1_006, maxY: -996) },
            { $0.cells = CellRect(minX: 1_000, minY: -1_000, maxX: 1_005, maxY: -995) },
            { $0.impulse.x = -64 },
            { $0.impulse.y = 513 },
            { $0.cellLimit = 5 },
            { $0.matter = .sand },
        ]
        let changed = changes.map { change in
            var copy = first
            change(&copy)
            return DebrisState(queuedThrows: [copy])
        }
        return [
            DebrisState(queuedThrows: [first]),
            DebrisState(queuedThrows: [first, second]),
            DebrisState(queuedThrows: [second, first]),
        ] + changed
    }()

    /// Debris the search budget defers, and debris in flight, are the same on
    /// every tick for 1, 2 and 4 workers.
    func testDebrisDigestsMatchAcrossWorkerCounts() throws {
        let waitingCount = 100
        var simulations = try [1, 2, 4].map { workers in
            var simulation = Simulation(seed: 1, schedule: try .phased(workers: workers))
            for y in -1...211 {
                for x in -1...128 {
                    let isWall = x < 0 || x > 127 || y < 0 || y > 210
                    if isWall || y < 200 {
                        simulation.set(isWall ? .sanctuaryWall : .water, at: CellPosition(x: x, y: y))
                    }
                }
            }
            let waiting = (0..<waitingCount).map {
                particle(UInt64($0 + 1), .solid, at: CellPosition(x: $0, y: 0), lifetime: 0)
            }
            let flying = (0..<8).map {
                particle(UInt64(waitingCount + $0 + 1), .sand, at: CellPosition(x: 20 + $0 * 12, y: 202),
                         velocityX: Int32($0 * 128 - 448), velocityY: 512)
            }
            simulation.restoreDebris(DebrisState(particles: waiting + flying, nextId: 200))
            return simulation
        }

        var tick = 0
        while tick < 200, !simulations[0].debrisState.particles.isEmpty {
            tick += 1
            for index in simulations.indices { try simulations[index].advance() }
            if tick == 1 {
                let deferred = simulations[0].debrisState.particles.count { $0.lifetimeTicks == 0 }
                // A search enters 400 row pieces: two chunks wide, 200 rows deep.
                XCTAssertEqual(deferred, waitingCount - (debrisSearchRowsPerTick + 399) / 400)
                XCTAssertGreaterThan(deferred, 0, "the budget defers some of the waiting debris")
            }
            assertSameTick(simulations, tick: tick)
        }
        XCTAssertEqual(simulations[0].debrisState, DebrisState(nextId: 200), "all debris has landed")
    }

    /// Debris thrown by real explosions in, beside and away from water is the
    /// same on every tick for 1, 2 and 4 workers until it has landed.
    func testBlastDebrisDigestsMatchAcrossWorkerCounts() throws {
        var simulations = try [1, 2, 4].map { workers in
            var simulation = Simulation(seed: 1, schedule: try .phased(workers: workers))
            // A tank across chunk edges: a sand bed, a pool over its left half.
            for y in -1...121 {
                for x in -1...128 {
                    if x < 0 || x > 127 || y < 0 || y > 120 {
                        simulation.set(.sanctuaryWall, at: CellPosition(x: x, y: y))
                    } else if y < 40 {
                        simulation.set(.sand, at: CellPosition(x: x, y: y))
                    } else if y < 56 && x < 64 {
                        simulation.set(.water, at: CellPosition(x: x, y: y))
                    }
                }
            }
            for x in [32, 64, 96] {
                simulation.pendingExplosions.append(
                    ExplosionInput(center: CellPosition(x: x, y: 39), radius: 6, power: 300))
            }
            return simulation
        }

        var tick = 0
        var spawned: UInt64 = 0
        var airborneAfterFirstTick = 0
        repeat {
            tick += 1
            for index in simulations.indices { try simulations[index].advance() }
            let state = simulations[0].debrisState
            if tick == 1 {
                spawned = state.nextId - 1
                airborneAfterFirstTick = state.particles.count
            }
            assertSameTick(simulations, tick: tick)
        } while tick < 300 && !simulations[0].debrisState.particles.isEmpty

        XCTAssertGreaterThan(spawned, 0, "the blasts spawn debris")
        XCTAssertGreaterThan(airborneAfterFirstTick, 0, "some blast debris is still in flight after its first tick")
        XCTAssertEqual(simulations[0].debrisState.particles, [], "all debris has landed")
    }

    private func assertSameTick(_ simulations: [Simulation], tick: Int, line: UInt = #line) {
        for simulation in simulations.dropFirst() {
            XCTAssertEqual(simulation.snapshot.digest, simulations[0].snapshot.digest, "tick \(tick)", line: line)
            XCTAssertEqual(digest(of: simulation.debrisState), digest(of: simulations[0].debrisState),
                           "tick \(tick)", line: line)
            XCTAssertEqual(simulation.debrisState, simulations[0].debrisState, "tick \(tick)", line: line)
        }
    }

    // MARK: - Formats

    /// Saves from before the debris block, or from before it held origins and
    /// queued throws, are refused, not migrated.
    func testPreviousFormatsAreRejected() throws {
        let cave = try caveEncoding()
        let versionNine = editingRunContent(cave.bytes) {
            $0.remove(at: cave.block.upperBound - 1)
            $0.replaceSubrange(4..<6, with: littleEndian(UInt16(9)))
        }
        let versionEight = editingRunContent(cave.bytes) {
            $0.removeSubrange(cave.block)
            $0.replaceSubrange(4..<6, with: littleEndian(UInt16(8)))
        }
        let beacon = try caveCodec.encode(try BeaconRun(seed: DailyWorld.seed))
        func relabelled(_ bytes: [UInt8], _ version: UInt16, at offset: Int) -> [UInt8] {
            var copy = bytes
            copy.replaceSubrange(offset..<(offset + 2), with: littleEndian(version))
            return copy
        }
        assertCaveDecodeThrows(versionNine, .unknownFormatVersion(9), "a version 9 layout")
        assertCaveDecodeThrows(versionEight, .unknownFormatVersion(8), "a version 8 layout")
        assertCaveDecodeThrows(formatSevenProjection(versionEight), .unknownFormatVersion(7), "a version 7 layout")
        assertCaveDecodeThrows(relabelled(cave.bytes, 9, at: 4), .unknownFormatVersion(9), "labelled 9")
        assertCaveDecodeThrows(relabelled(cave.bytes, 33, at: 8), .unsupportedRulesVersion(33), "rules 33")
        assertCaveDecodeThrows(relabelled(cave.bytes, 22, at: 10), .unsupportedDigestVersion(22), "digest 22")
        XCTAssertThrowsError(try caveCodec.decode(relabelled(beacon, 33, at: 8))) {
            XCTAssertEqual($0 as? SaveError, .unsupportedRulesVersion(33))
        }
        XCTAssertThrowsError(try caveCodec.decode(relabelled(beacon, 22, at: 10))) {
            XCTAssertEqual($0 as? SaveError, .unsupportedDigestVersion(22))
        }

        let streamed = try streamedEncoding()
        let versionFive = relabelled(Array(streamed.bytes[..<streamed.block.lowerBound]), 5, at: 4)
        assertStreamedDecodeThrows(versionFive, .unknownFormatVersion(5), "a version 5 layout")
        var versionSeven = streamed.bytes
        versionSeven.remove(at: streamed.block.upperBound - 1)
        assertStreamedDecodeThrows(relabelled(versionSeven, 7, at: 4), .unknownFormatVersion(7), "a version 7 layout")
        assertStreamedDecodeThrows(relabelled(streamed.bytes, 7, at: 4), .unknownFormatVersion(7), "labelled 7")
    }

    func testMalformedDebrisBlocksAreRejected() throws {
        let cave = try caveEncoding()
        let streamed = try streamedEncoding()

        let limits = DebrisState(particles: [
            particle(3, .sand, at: Self.sharedCell, velocityX: 512, velocityY: 512),
            particle(7, .solid, at: Self.sharedCell, velocityX: -512, velocityY: -15_872, lifetime: 1),
            particle(8, .solid, at: Self.sharedCell, lifetime: 0, age: 120),
        ], nextId: 9)
        XCTAssertEqual(try caveCodec.decodeRun(replacing(cave, with: limits)).debris, limits)
        XCTAssertEqual(try streamedCodec.decode(replacing(streamed, with: limits)).run.world.simulation.debrisState,
                       limits)
        XCTAssertEqual(try streamedCodec.encode(try streamedRun(debris: limits), wands: Self.wand),
                       replacing(streamed, with: limits), "both sides write the documented layout")
        var limitsCave = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        limitsCave.mutateSimulation { $0.restoreDebris(limits) }
        XCTAssertEqual(try caveCodec.encodeRun(saveState(of: limitsCave)), replacing(cave, with: limits),
                       "both sides write the documented layout")

        for malformed in Self.malformedStates {
            try assertRejectedByCaveRun(malformed.state, id: malformed.id, cave, malformed.label)
            try assertRejectedByStreamedRun(malformed.state, id: malformed.id, streamed, malformed.label)
        }
        for (x, y) in [(1_000_001, 0), (-1_000_001, 0), (0, 1_000_001), (0, -1_000_001)] {
            try assertRejectedByCaveRun(outside(x, y), id: 7, cave, "cell (\(x), \(y))")
        }
        for (x, y) in [(-1, -1_000), (16_384, -1_000), (1_000, 0), (1_000, -32_769)] {
            try assertRejectedByStreamedRun(outside(x, y), id: 7, streamed, "cell (\(x), \(y))")
        }

        let full = block(DebrisState(particles: [Self.flying], nextId: 9, queuedThrows: [Self.queuedThrow]))
        XCTAssertEqual(full.count, 71)
        for cut in 0..<full.count {
            let caveCut = editingRunContent(cave.bytes) {
                $0.replaceSubrange(cave.block.lowerBound..., with: full[..<cut])
            }
            assertCaveTruncated(caveCut, "cut at debris byte \(cut)")
            assertStreamedDecodeThrows(Array(streamed.bytes[..<streamed.block.lowerBound]) + full[..<cut],
                                       .truncated(.debris), "cut at debris byte \(cut)")
        }
        // A count the remaining bytes cannot hold is refused before reading particles.
        let overcounted = littleEndian(UInt64(9)) + littleEndian(UInt32.max) + full[12...]
        assertCaveTruncated(replacing(cave, with: overcounted), "count above the bytes")
        assertStreamedDecodeThrows(replacing(streamed, with: overcounted), .truncated(.debris),
                                   "count above the bytes")
        var unknownMaterial = full
        unknownMaterial[20] = 255
        assertCaveDecodeThrows(replacing(cave, with: unknownMaterial), .unknownMaterial(255), "material")
        assertStreamedDecodeThrows(replacing(streamed, with: unknownMaterial), .unknownMaterial(255), "material")
    }

    // MARK: - Malformed states

    private static let flying = particle(3, .sand, at: sharedCell, velocityX: 5, velocityY: 6)
    private static let resting = particle(7, .solid, at: sharedCell, lifetime: 0)
    private static let queuedThrow = MaterialThrow(
        cells: CellRect(minX: 1_000, minY: -1_000, maxX: 1_005, maxY: -996),
        impulse: FixedPoint(x: 64, y: 512), cellLimit: 4, matter: .liquid)

    /// States both formats refuse, each with one defect, and the id they name.
    private static let malformedStates: [(label: String, state: DebrisState, id: UInt64)] = {
        func state(_ first: DebrisParticle, _ second: DebrisParticle = resting) -> DebrisState {
            DebrisState(particles: [first, second], nextId: 9)
        }
        func changed(_ particle: DebrisParticle, _ change: (inout DebrisParticle) -> Void) -> DebrisParticle {
            var copy = particle
            change(&copy)
            return copy
        }
        func thrown(_ x: Int32, _ y: Int32) -> DebrisState {
            state(particle(3, .sand, at: sharedCell, velocityX: x, velocityY: y))
        }
        let tooMany = (1...UInt64(maxLiveDebris + 1)).map { particle($0, .sand, at: sharedCell, lifetime: 0) }
        return [
            ("513 particles", DebrisState(particles: tooMany, nextId: 600), 0),
            ("next id 0", DebrisState(nextId: 0), 0),
            ("next id 0 with particles", DebrisState(particles: [flying, resting], nextId: 0), 0),
            ("id 0", state(particle(0, .sand, at: sharedCell)), 0),
            ("repeated id", state(flying, particle(3, .solid, at: sharedCell, lifetime: 0)), 3),
            ("descending ids", state(flying, particle(2, .solid, at: sharedCell, lifetime: 0)), 2),
            ("id at the next id", state(flying, particle(9, .solid, at: sharedCell, lifetime: 0)), 9),
            ("empty", state(particle(3, .empty, at: sharedCell)), 3),
            ("indestructible", state(particle(3, .sanctuaryWall, at: sharedCell)), 3),
            ("gravity", state(particle(3, .sand, at: sharedCell, gravity: 127)), 3),
            ("lifetime above a flight", state(particle(3, .sand, at: sharedCell, lifetime: 121, age: 0)), 3),
            ("flying age", state(changed(flying) { $0.age = 1 }), 3),
            ("velocity x", thrown(513, 0), 3),
            ("velocity -x", thrown(-513, 0), 3),
            ("velocity y", thrown(0, 15_873), 3),
            ("velocity -y", thrown(0, -15_873), 3),
            ("smallest velocity", thrown(.min, .min), 3),
            ("waiting age", state(flying, changed(resting) { $0.age = 121 }), 7),
            ("waiting velocity x", state(flying, changed(resting) { $0.velocity.x = 1 }), 7),
            ("waiting velocity y", state(flying, changed(resting) { $0.velocity.y = -1 }), 7),
            ("waiting position x", state(flying, changed(resting) { $0.position.x += 1 }), 7),
            ("waiting position y", state(flying, changed(resting) { $0.position.y += 1 }), 7),
        ]
    }()

    private func outside(_ x: Int, _ y: Int) -> DebrisState {
        DebrisState(particles: [particle(7, .solid, at: CellPosition(x: x, y: y), lifetime: 0)], nextId: 9)
    }

    private func assertCaveTruncated(_ bytes: [UInt8], _ label: String, line: UInt = #line) {
        XCTAssertThrowsError(try caveCodec.decodeRun(bytes), label, line: line) { error in
            guard case SaveError.truncatedInput(let needed, let available) = error else {
                return XCTFail("\(label): expected truncatedInput, got \(error)", line: line)
            }
            XCTAssertGreaterThan(needed, available, label, line: line)
            XCTAssertEqual(available, bytes.count - SaveChecksum.byteCount,
                           "\(label): the checksum is not content", line: line)
        }
    }

    // MARK: - Fixtures

    private func digest(of state: DebrisState) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        state.appendDigest(to: &hash)
        return hash
    }

    /// A cell in the middle of the body, low enough that debris thrown up
    /// from it at 512 stays inside the body.
    private func bodyCenter(of character: FixtureCharacter) -> CellPosition {
        CellPosition(x: character.position.x + FixtureCharacter.width / 2, y: character.position.y + 2)
    }

    /// The cells around the body, corners included.
    private func ring(around character: FixtureCharacter) -> [CellPosition] {
        let body = character.bodyRect
        return (body.minY - 1...body.maxY + 1).flatMap { y in
            (body.minX - 1...body.maxX + 1).map { CellPosition(x: $0, y: y) }
        }.filter { !character.contains($0) }
    }

    /// The cell above the body's middle column.
    private func lid(over character: FixtureCharacter) -> CellPosition {
        CellPosition(x: character.position.x + FixtureCharacter.width / 2,
                     y: character.position.y + FixtureCharacter.height)
    }

    private func isEnclosedRock(_ cell: CellPosition, in snapshot: SimulationSnapshot) throws -> Bool {
        for dy in -1...1 {
            for dx in -1...1
            where try snapshot.material(at: CellPosition(x: cell.x + dx, y: cell.y + dy)) != .solid {
                return false
            }
        }
        return true
    }

    private func enclosedRock(in run: CaveRun) throws -> CellPosition? {
        let extents = run.world.extents
        for y in (extents.minY + 1)..<extents.maxY {
            for x in (extents.minX + 1)..<extents.maxX {
                let cell = CellPosition(x: x, y: y)
                if try isEnclosedRock(cell, in: run.simulation.snapshot) { return cell }
            }
        }
        return nil
    }

    /// A streamed run without creatures (a save drops them), standing on the
    /// floor of `band`'s gallery.
    private func galleryRun(band: Int, camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: StreamedRunTests.seed, start: .gallery(band: band), workers: 1) {
            camera.residency(focus: $0)
        }
        run.testDisableCreatures()
        try settle(&run, camera: &camera)
        return run
    }

    /// Advances without input until the character stands with no buffered jump
    /// press and no liquid carry (a save keeps neither). Throws
    /// `GalleryBandTestSupport.Unwalkable` when it has not after 120 ticks.
    private func settle(_ run: inout StreamedRun, camera: inout StreamedRunCamera) throws {
        func isSettled() -> Bool {
            run.character.grounded && run.character.jumpBuffer.isEmpty
                && run.character.liquidRemainderXQ8 == 0 && run.character.liquidRemainderYQ8 == 0
        }
        for _ in 0..<120 where !isSettled() {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        guard isSettled() else {
            throw GalleryBandTestSupport.Unwalkable(
                reason: "the character has not settled at \(run.character.position) after 120 ticks", in: run)
        }
    }

    /// The simulated enclosed rock cell over the character's head that is
    /// nearest to its centre column, the lowest one of that column.
    private func enclosedRock(above run: StreamedRun) throws -> CellPosition? {
        let region = try XCTUnwrap(run.world.simulatedRegion)
        let start = lid(over: run.character)
        for distance in 0...200 {
            for x in Set([start.x - distance, start.x + distance]).sorted() {
                for y in start.y..<(start.y + 200) {
                    let cell = CellPosition(x: x, y: y)
                    if region.contains(ChunkPosition(cell: cell)), try isEnclosedRock(cell, in: run.snapshot) {
                        return cell
                    }
                }
            }
        }
        return nil
    }

    /// `run` with other debris, by way of its save.
    private func injecting(_ debris: DebrisState, into run: StreamedRun) throws -> StreamedRun {
        let encoded = try streamedCodec.encodeWithSectionOffsets(run, wands: .streamedRunStart(seed: run.seed))
        let start = try XCTUnwrap(encoded.offsets[.debris])
        let end = try XCTUnwrap(encoded.offsets[.gold])
        var injected = try streamedCodec.decode(encoded.bytes[..<start] + block(debris) + encoded.bytes[end...]).run
        injected.testDisableCreatures()
        XCTAssertEqual(injected.world.simulation.debrisState, debris)
        return injected
    }
}
