import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Fixtures of the tests that save debris in both formats: Cave Run saves
/// ("NRSV") and streamed run saves ("NRSW"). Holds no test itself.
class DebrisSaveTestCase: XCTestCase {
    /// Save bytes and where their debris block is.
    typealias Encoded = (bytes: [UInt8], block: Range<Int>)

    static let streamedBand = 0
    static let streamedStart = StreamedRun.Start.gallery(band: streamedBand)
    static let wand = WandController.streamedRunStart(seed: StreamedRunTests.seed)
    /// Inside the world of both formats.
    static let sharedCell = CellPosition(x: 1_000, y: -1_000)

    let caveCodec = SaveCodec()
    let streamedCodec = StreamedRunCodec()

    // MARK: - Checks

    /// Decode, encode and both restores refuse `state`.
    func assertRejectedByCaveRun(_ state: DebrisState, id: UInt64, _ encoded: Encoded, _ label: String,
                                 line: UInt = #line) throws {
        assertCaveDecodeThrows(replacing(encoded, with: state), .invalidDebris(id: id), "decode \(label)", line: line)
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        var simulation = run.simulation
        run.mutateSimulation { $0.restoreDebris(state) }
        let saveState = try saveState(of: run)
        func check(_ error: Error, _ path: String) {
            XCTAssertEqual(error as? SaveError, .invalidDebris(id: id), "\(path) \(label)", line: line)
        }
        XCTAssertThrowsError(try caveCodec.encodeRun(saveState), line: line) { check($0, "encode") }
        XCTAssertThrowsError(try CaveRun.restore(from: saveState), line: line) { check($0, "restore") }
        XCTAssertThrowsError(try simulation.loadRunSaveState(saveState), line: line) { check($0, "load") }
        XCTAssertEqual(simulation.debrisState, DebrisState(), "\(label)", line: line)
    }

    /// Decode and encode refuse `state`.
    func assertRejectedByStreamedRun(_ state: DebrisState, id: UInt64, _ encoded: Encoded, _ label: String,
                                     line: UInt = #line) throws {
        assertStreamedDecodeThrows(replacing(encoded, with: state), .invalidDebris(id: id), "decode \(label)",
                                   line: line)
        let run = try streamedRun(debris: state)
        XCTAssertThrowsError(try streamedCodec.encode(run, wands: Self.wand), line: line) {
            XCTAssertEqual($0 as? StreamedRunSaveError, .invalidDebris(id: id), "encode \(label)", line: line)
        }
    }

    func assertCaveDecodeThrows(_ bytes: [UInt8], _ expected: SaveError, _ label: String, line: UInt = #line) {
        XCTAssertThrowsError(try caveCodec.decodeRun(bytes), label, line: line) {
            XCTAssertEqual($0 as? SaveError, expected, label, line: line)
        }
    }

    func assertStreamedDecodeThrows(_ bytes: [UInt8], _ expected: StreamedRunSaveError, _ label: String,
                                    line: UInt = #line) {
        XCTAssertThrowsError(try streamedCodec.decode(bytes), label, line: line) {
            XCTAssertEqual($0 as? StreamedRunSaveError, expected, label, line: line)
        }
    }

    // MARK: - Bytes

    /// A Cave Run save without live debris.
    func caveEncoding() throws -> Encoded {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let marker = DebrisState(nextId: 0x0123_4567_89AB_CDEF)
        run.mutateSimulation { $0.restoreDebris(marker) }
        let bytes = try caveCodec.encodeRun(saveState(of: run))
        let needle = block(marker)
        let offsets = (0...(bytes.count - needle.count)).filter {
            bytes[$0] == needle[0] && bytes[$0..<($0 + needle.count)].elementsEqual(needle)
        }
        XCTAssertEqual(offsets.count, 1, "the debris block occurs exactly once")
        let start = try XCTUnwrap(offsets.first)
        return (bytes, start..<(start + needle.count))
    }

    /// A streamed run save without live debris; only the gold section follows
    /// its debris block.
    func streamedEncoding() throws -> Encoded {
        let encoded = try streamedCodec.encodeWithSectionOffsets(try streamedRun(debris: DebrisState()),
                                                                 wands: Self.wand)
        let start = try XCTUnwrap(encoded.offsets[.debris])
        let end = try XCTUnwrap(encoded.offsets[.gold])
        XCTAssertEqual(Array(encoded.bytes[start..<end]), block(DebrisState()))
        return (encoded.bytes, start..<end)
    }

    func replacing(_ encoded: Encoded, with state: DebrisState) -> [UInt8] {
        replacing(encoded, with: block(state))
    }

    /// `encoded` with another debris block; a Cave Run save also gets the
    /// matching payload size and checksum.
    func replacing(_ encoded: Encoded, with block: [UInt8]) -> [UInt8] {
        func replaceBlock(_ bytes: inout [UInt8]) { bytes.replaceSubrange(encoded.block, with: block) }
        if encoded.bytes.starts(with: Array("NRSV".utf8)) {
            return editingRunContent(encoded.bytes, replaceBlock)
        }
        var bytes = encoded.bytes
        replaceBlock(&bytes)
        return bytes
    }

    /// The documented debris block of both formats.
    func block(_ state: DebrisState) -> [UInt8] {
        var bytes = littleEndian(state.nextId) + littleEndian(UInt32(state.particles.count))
        for particle in state.particles {
            bytes += littleEndian(particle.id)
            bytes.append(particle.material.rawValue)
            for value in [particle.position.x, particle.position.y, particle.velocity.x, particle.velocity.y] {
                bytes += littleEndian(value)
            }
            bytes += littleEndian(particle.gravityFactor)
            bytes += littleEndian(particle.lifetimeTicks)
            bytes += littleEndian(particle.age)
            bytes.append(particle.origin.rawValue)
        }
        bytes.append(UInt8(state.queuedThrows.count))
        for materialThrow in state.queuedThrows {
            let cells = materialThrow.cells
            for value in [Int32(cells.minX), Int32(cells.minY), Int32(cells.maxX), Int32(cells.maxY),
                          materialThrow.impulse.x, materialThrow.impulse.y] {
                bytes += littleEndian(value)
            }
            bytes.append(UInt8(materialThrow.cellLimit))
            bytes.append(materialThrow.matter.rawValue)
        }
        return bytes
    }

    func littleEndian<Value: FixedWidthInteger>(_ value: Value) -> [UInt8] {
        (0..<(Value.bitWidth / 8)).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    // MARK: - Fixtures

    /// A particle at the lower left corner of `cell`; one with a lifetime has
    /// aged as long as it has flown unless `age` says otherwise.
    static func particle(_ id: UInt64, _ material: Material, at cell: CellPosition, velocityX: Int32 = 0,
                         velocityY: Int32 = 0, gravity: GravityFactor = debrisGravityFactor,
                         lifetime: UInt16 = debrisLifetimeTicks, age: UInt16? = nil,
                         origin: DebrisOrigin = .explosion) -> DebrisParticle {
        var particle = DebrisParticle(id: id, material: material, position: .fromCells(x: cell.x, y: cell.y),
                                      velocity: FixedPoint(x: velocityX, y: velocityY), gravityFactor: gravity,
                                      lifetimeTicks: lifetime, origin: origin)
        particle.age = age ?? (lifetime == 0 ? 0 : debrisLifetimeTicks - lifetime)
        return particle
    }

    func particle(_ id: UInt64, _ material: Material, at cell: CellPosition, velocityX: Int32 = 0,
                  velocityY: Int32 = 0, gravity: GravityFactor = debrisGravityFactor,
                  lifetime: UInt16 = debrisLifetimeTicks, age: UInt16? = nil,
                  origin: DebrisOrigin = .explosion) -> DebrisParticle {
        Self.particle(id, material, at: cell, velocityX: velocityX, velocityY: velocityY, gravity: gravity,
                      lifetime: lifetime, age: age, origin: origin)
    }

    func settledCaveRun() throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        for _ in 0..<120 where !run.character.grounded {
            try run.advance(horizontal: 0, jump: false)
        }
        XCTAssertTrue(run.character.grounded, "the cave start lands within 120 ticks")
        return run
    }

    func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    /// A streamed run at tick 0 with freshly generated chunks and any debris,
    /// valid or not.
    func streamedRun(debris: DebrisState) throws -> StreamedRun {
        let seed = StreamedRunTests.seed
        let generator = StreamedWorldGenerator(seed: seed)
        let character = FixtureCharacter(position: try StreamedRun.startPosition(Self.streamedStart,
                                                                                 generator: generator))
        return try streamedRun(debris: debris, character: character)
    }

    /// The same with `character` anywhere in the world, the chunks in
    /// `contents` replacing generated ones, and `changing` applied to the world
    /// before the run is made of it.
    func streamedRun(debris: DebrisState = DebrisState(), character: FixtureCharacter,
                     vitals: PlayerVitals = PlayerVitals(), contents: [ChunkSnapshot] = [],
                     changing change: (inout StreamedWorld) -> Void = { _ in }) throws -> StreamedRun {
        let seed = StreamedRunTests.seed
        let focus = StreamedRun.focus(forCameraCenter: character.cameraCenter)
        let resident: [(position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?)] =
            StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.wantedRadius).positions.map { position in
                let content = contents.first { $0.position == position }
                return (position, content != nil, content)
            }
        var world = try StreamedWorld(restoringSeed: seed, workers: 1, tick: 0, randomState: seed,
                                      resident: resident, commands: [], store: ModifiedChunkStore(), focus: focus,
                                      debris: debris)
        change(&world)
        return try StreamedRun(restoring: Self.streamedStart, world: world, character: character,
                               vitals: vitals, usedSanctuaries: 0, gold: StreamedGold())
    }
}
