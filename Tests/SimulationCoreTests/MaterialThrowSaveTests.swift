import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Thrown debris and queued material throws in both save formats: they round
/// trip, a run saved between queuing and throwing resumes as if never saved,
/// and nothing a simulation cannot have queued is saved or loaded.
final class MaterialThrowSaveTests: DebrisSaveTestCase {
    private static let materialThrow = MaterialThrow(
        cells: CellRect(minX: 1_000, minY: -1_000, maxX: 1_005, maxY: -996),
        impulse: FixedPoint(x: 64, y: 512), cellLimit: 6, matter: .liquid)

    // MARK: - Round trip and resume

    func testBothOriginsAtLimitRoundTripInBothCodecs() throws {
        let explosion = (1...UInt64(maxLiveDebris)).map { particle($0, .solid, at: Self.sharedCell, lifetime: 0) }
        let thrown = (0..<maxLiveThrownDebris).map {
            particle(UInt64(maxLiveDebris + 1 + $0), [.water, .oil, .sand][$0 % 3], at: Self.sharedCell,
                     velocityX: Int32($0) * 15 - 479, velocityY: 1_024, origin: .thrown)
        }
        let bounds = Simulation.coordinateBounds
        let throwsAtLimit = [
            MaterialThrow(cells: CellRect(minX: bounds.lowerBound, minY: bounds.lowerBound,
                                          maxX: bounds.lowerBound + 63, maxY: bounds.lowerBound + 63),
                          impulse: FixedPoint(x: -maxThrowImpulseX, y: maxThrowImpulseY),
                          cellLimit: maxLiveThrownDebris, matter: .sand),
            MaterialThrow(cells: CellRect(minX: bounds.upperBound, minY: bounds.upperBound,
                                          maxX: bounds.upperBound, maxY: bounds.upperBound),
                          impulse: FixedPoint(x: maxThrowImpulseX, y: 0), cellLimit: 1, matter: .liquid),
            Self.materialThrow,
            Self.materialThrow,
        ]
        let state = DebrisState(particles: explosion + thrown, nextId: 600, queuedThrows: throwsAtLimit)
        XCTAssertEqual(state.particles.count, maxLiveDebrisOfAllOrigins)
        XCTAssertEqual(block(state).count, SaveCodec.maximumDebrisBlockByteCount)

        var cave = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        cave.mutateSimulation { $0.restoreDebris(state) }
        let caveBytes = try caveCodec.encodeRun(saveState(of: cave))
        XCTAssertEqual(caveBytes, replacing(try caveEncoding(), with: state))
        let decoded = try caveCodec.decodeRun(caveBytes)
        XCTAssertEqual(decoded.debris, state)
        XCTAssertEqual(try CaveRun.restore(from: decoded).simulation.debrisState, state)

        let streamedBytes = try streamedCodec.encode(try streamedRun(debris: state), wands: Self.wand)
        XCTAssertEqual(streamedBytes, replacing(try streamedEncoding(), with: state))
        XCTAssertEqual(try streamedCodec.decode(streamedBytes).run.world.simulation.debrisState, state)
    }

    func testCaveRunSavedBetweenQueueAndThrowResumes() throws {
        var run = try settledCaveRun()
        let feet = run.character.position
        // A closed room around the player, so every world drops the same sand.
        run.mutateSimulation { simulation in
            for x in feet.x - 13...feet.x + 17 {
                for y in feet.y - 2...feet.y + 24 {
                    let wall = x == feet.x - 13 || x == feet.x + 17 || y < feet.y || y == feet.y + 24
                    let material: Material = wall ? .solid : (y == feet.y + 12 ? .sand : .empty)
                    simulation.set(material, at: CellPosition(x: x, y: y))
                }
            }
        }
        for _ in 0..<30 { try run.advance(horizontal: 0, jump: false) }
        run.mutateSimulation {
            $0.queueMaterialThrow(MaterialThrow(
                cells: CellRect(minX: feet.x - 12, minY: feet.y - 15, maxX: feet.x + 16, maxY: feet.y + 15),
                impulse: FixedPoint(x: -64, y: 600), cellLimit: 12, matter: .sand))
        }
        let saved = run.simulation.debrisState
        XCTAssertEqual(saved.queuedThrows.count, 1)

        let decoded = try caveCodec.decodeRun(try caveCodec.encodeRun(saveState(of: run)))
        XCTAssertEqual(decoded.debris, saved)
        var restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(restored.sessionDigest, run.sessionDigest)
        for tick in 1...100 {
            try run.advance(horizontal: 0, jump: false)
            try restored.advance(horizontal: 0, jump: false)
            XCTAssertEqual(restored.sessionDigest, run.sessionDigest, "tick \(tick)")
            XCTAssertEqual(restored.simulation.debrisState, run.simulation.debrisState, "tick \(tick)")
        }
        XCTAssertEqual(restored.simulation.debrisState, DebrisState(nextId: saved.nextId + 12),
                       "twelve cells were thrown and have landed")
    }

    /// A pool at the open left border of the world, thrown by a rectangle that
    /// starts three cells outside.
    func testStreamedThrowCrossingWorldBorderRoundTrips() throws {
        let floorY = -1_024
        let surfaceY = floorY + 5
        let contents = (0...1).map { chunkX in
            let cells: [Material] = (0..<SimulationGrid.cellCount).map { index in
                let (x, y) = (chunkX * 64 + index % 64, floorY + index / 64)
                if y == floorY || (x == 63 && y <= surfaceY + 3) { return .sanctuaryWall }
                return x < 63 && y <= surfaceY ? .water : .empty
            }
            return ChunkSnapshot(position: ChunkPosition(x: chunkX, y: floorY / 64), cells: cells,
                                 thermalStates: cells.map { MaterialBehavior.forMaterial($0).initialThermalState(ambient: 0) })
        }
        let materialThrow = MaterialThrow(
            cells: CellRect(minX: -3, minY: surfaceY - 2, maxX: 6, maxY: surfaceY + 2),
            impulse: FixedPoint(x: 64, y: 512), cellLimit: 16, matter: .liquid)
        var run = try streamedRun(character: FixtureCharacter(position: CellPosition(x: 100, y: floorY + 1)),
                                  contents: contents) { $0.queueMaterialThrow(materialThrow) }
        run.testDisableCreatures()
        XCTAssertEqual(run.world.simulation.debrisState, DebrisState(queuedThrows: [materialThrow]))

        let bytes = try streamedCodec.encode(run, wands: Self.wand)
        var restored = try streamedCodec.decode(bytes, workers: 4).run
        restored.testDisableCreatures()
        XCTAssertEqual(restored.world.simulation.debrisState, run.world.simulation.debrisState)
        XCTAssertEqual(restored.stateDigest, run.stateDigest)

        var camera = StreamedRunCamera()
        var restoredCamera = StreamedRunCamera()
        for tick in 1...100 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
            try restored.advance(horizontal: 0, jump: false) { restoredCamera.residency(focus: $0) }
            XCTAssertEqual(restored.stateDigest, run.stateDigest, "tick \(tick)")
            XCTAssertEqual(restored.world.simulation.debrisState, run.world.simulation.debrisState, "tick \(tick)")
            if tick == 1 {
                let startColumns = run.world.simulation.debrisState.particles.map {
                    FixedPoint(x: $0.position.x - $0.velocity.x, y: $0.position.y).cell().x
                }
                XCTAssertEqual(startColumns, Array(0...6), "only the cells inside the world are thrown")
            }
        }
        XCTAssertEqual(run.world.simulation.debrisState, DebrisState(nextId: 8), "all of it has landed")
    }

    // MARK: - Rejected states

    func testStatesBeyondThrowLimitsAreRejectedByBothCodecs() throws {
        func queued(_ change: (inout MaterialThrow) -> Void) -> DebrisState {
            var materialThrow = Self.materialThrow
            change(&materialThrow)
            return DebrisState(nextId: 9, queuedThrows: [Self.materialThrow, materialThrow])
        }
        func queued(_ minX: Int, _ minY: Int, _ maxX: Int, _ maxY: Int) -> DebrisState {
            queued { $0.cells = CellRect(minX: minX, minY: minY, maxX: maxX, maxY: maxY) }
        }
        func waiting(_ count: Int, _ origin: DebrisOrigin, firstId: Int = 1) -> [DebrisParticle] {
            (0..<count).map {
                particle(UInt64(firstId + $0), .sand, at: Self.sharedCell, lifetime: 0, origin: origin)
            }
        }
        func thrown(_ material: Material) -> DebrisState {
            DebrisState(particles: [particle(3, material, at: Self.sharedCell, origin: .thrown)], nextId: 9)
        }
        let limit = Simulation.coordinateBounds.upperBound
        let states: [(label: String, state: DebrisState, id: UInt64)] = [
            ("513 explosion particles",
             DebrisState(particles: waiting(maxLiveDebris + 1, .explosion), nextId: 600), 0),
            ("65 thrown particles",
             DebrisState(particles: waiting(maxLiveThrownDebris + 1, .thrown), nextId: 600), 0),
            ("577 particles",
             DebrisState(particles: waiting(maxLiveDebris, .explosion)
                 + waiting(maxLiveThrownDebris + 1, .thrown, firstId: maxLiveDebris + 1), nextId: 600), 0),
            ("thrown rock", thrown(.solid), 3),
            ("thrown lava", thrown(.lava), 3),
            ("five throws",
             DebrisState(nextId: 9, queuedThrows: Array(repeating: Self.materialThrow,
                                                       count: maxQueuedMaterialThrows + 1)), 0),
            ("columns out of order", queued(1_000, -1_000, 999, -996), 0),
            ("rows out of order", queued(1_000, -1_000, 1_005, -1_001), 0),
            ("65 columns", queued(1_000, -1_000, 1_000 + maxThrowRectSide, -996), 0),
            ("65 rows", queued(1_000, -1_000, 1_005, -1_000 + maxThrowRectSide), 0),
            ("left of the coordinate bounds", queued(-limit - 1, -1_000, -limit, -996), 0),
            ("right of the coordinate bounds", queued(limit, -1_000, limit + 1, -996), 0),
            ("below the coordinate bounds", queued(1_000, -limit - 1, 1_005, -limit), 0),
            ("above the coordinate bounds", queued(1_000, limit, 1_005, limit + 1), 0),
            ("impulse x", queued { $0.impulse.x = maxThrowImpulseX + 1 }, 0),
            ("impulse -x", queued { $0.impulse.x = -maxThrowImpulseX - 1 }, 0),
            ("impulse y", queued { $0.impulse.y = maxThrowImpulseY + 1 }, 0),
            ("impulse -y", queued { $0.impulse.y = -1 }, 0),
            ("cell limit 0", queued { $0.cellLimit = 0 }, 0),
            ("cell limit 65", queued { $0.cellLimit = maxLiveThrownDebris + 1 }, 0),
        ]
        let cave = try caveEncoding()
        let streamed = try streamedEncoding()
        let valid = queued { _ in }
        XCTAssertEqual(try caveCodec.decodeRun(replacing(cave, with: valid)).debris, valid)
        XCTAssertEqual(try streamedCodec.decode(replacing(streamed, with: valid)).run.world.simulation.debrisState,
                       valid)
        for (label, state, id) in states {
            try assertRejectedByCaveRun(state, id: id, cave, label)
            try assertRejectedByStreamedRun(state, id: id, streamed, label)
        }
    }

    func testUnknownOriginAndMatterBytesAreRejected() throws {
        let cave = try caveEncoding()
        let streamed = try streamedEncoding()
        let valid = block(DebrisState(particles: [particle(3, .water, at: Self.sharedCell, origin: .thrown)],
                                      nextId: 9, queuedThrows: [Self.materialThrow]))
        let headerByteCount = 12
        let originOffset = headerByteCount + SaveCodec.debrisEntryByteCount - 1
        XCTAssertEqual(valid[originOffset], DebrisOrigin.thrown.rawValue)
        for (label, offset, id) in [("origin", originOffset, UInt64(3)), ("matter", valid.count - 1, 0)] {
            var malformed = valid
            malformed[offset] = 2
            assertCaveDecodeThrows(replacing(cave, with: malformed), .invalidDebris(id: id), label)
            assertStreamedDecodeThrows(replacing(streamed, with: malformed), .invalidDebris(id: id), label)
        }
    }

    /// A queued rectangle may reach past the streamed world; a particle may not.
    func testThrownParticleOutsideStreamedWorldIsRejected() throws {
        let streamed = try streamedEncoding()
        let outside = particle(7, .water, at: CellPosition(x: -1, y: -1_000), lifetime: 0, origin: .thrown)
        try assertRejectedByStreamedRun(DebrisState(particles: [outside], nextId: 9), id: 7, streamed,
                                        "left of the world")
    }

    func testDeadStreamedRunWithQueuedThrowIsRejected() throws {
        let queued = DebrisState(queuedThrows: [Self.materialThrow])
        let encoded = try streamedCodec.encodeWithSectionOffsets(try streamedRun(debris: DebrisState()),
                                                                 wands: Self.wand)
        let vitals = try XCTUnwrap(encoded.offsets[.vitals])
        // Health 0, outcome died, fall damage as last and fatal cause.
        let dead = littleEndian(UInt32(0)) + [1, 4, 4]
        var save = try streamedEncoding()
        XCTAssertEqual(save.bytes, encoded.bytes)
        XCTAssertNoThrow(try streamedCodec.decode(replacing(save, with: queued)), "a living run may throw")

        save.bytes.replaceSubrange(vitals..<vitals + dead.count, with: dead)
        let deadRun = try streamedCodec.decode(save.bytes).run
        XCTAssertEqual(deadRun.vitals.outcome, .died)
        assertStreamedDecodeThrows(replacing(save, with: queued), .invalidVitals(.queuedWrites), "decode")
        let throwing = try streamedRun(debris: queued, character: deadRun.character, vitals: deadRun.vitals)
        XCTAssertThrowsError(try streamedCodec.encode(throwing, wands: Self.wand)) {
            XCTAssertEqual($0 as? StreamedRunSaveError, .invalidVitals(.queuedWrites), "encode")
        }
    }
}
