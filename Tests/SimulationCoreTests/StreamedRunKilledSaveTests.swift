import GamePresentation
@testable import SimulationCore
import XCTest

/// The killed section of a streamed run save: the record it restores, in kill
/// order, and one rejection for every invalid field.
final class StreamedRunKilledSaveTests: XCTestCase {
    private typealias Identity = StreamedCreatures.SpawnIdentity
    private typealias Encoded = (bytes: [UInt8], offsets: [StreamedRunSaveSection: Int])

    private let seed = StreamedRunTests.seed
    private let codec = StreamedRunCodec()

    private static let headerByteCount = 4
    private static let entryByteCount = 9

    /// Two kills in the reverse of their sorted order.
    private let twoKills = [Identity(chunk: ChunkPosition(x: 200, y: -3), index: 1),
                            Identity(chunk: ChunkPosition(x: 7, y: -400), index: 0)]

    // MARK: - Round trip

    func testKilledRecordRoundTripsInKillOrder() throws {
        let killed = twoKills + [Identity(chunk: ChunkPosition(x: 200, y: -3), index: 0),
                                 Identity(chunk: ChunkPosition(x: 0, y: -512), index: 1),
                                 Identity(chunk: ChunkPosition(x: 255, y: -1), index: 0)]
        XCTAssertNotEqual(killed, killed.sorted(), "the order of the kills is not the sorted one")
        let bytes = try encode(try makeRun(killed: killed)).bytes
        let decoded = try codec.decode(bytes).run
        XCTAssertEqual(decoded.creaturePopulation.killed, killed)
        for identity in killed {
            XCTAssertTrue(decoded.creaturePopulation.isKilled(identity), "\(identity)")
        }
        XCTAssertEqual(try encode(decoded).bytes, bytes)
    }

    /// A full record forgets its oldest kill for the next one, so a restored
    /// run must know which one that is.
    func testFullRecordForgetsTheSameEntryAfterRestore() throws {
        let rows = StreamedWorld.worldChunks.y.lowerBound...(StreamedWorld.worldChunks.y.lowerBound + 1)
        let fillers = rows.flatMap { y in
            StreamedWorld.worldChunks.x.map { Identity(chunk: ChunkPosition(x: $0, y: y), index: 0) }
        }
        XCTAssertEqual(fillers.count, StreamedCreatures.maxKilledSpawns)
        // Deep below the spawn room, in columns where some chunk plans a creature.
        for column in stride(from: 5, to: 250, by: 10) {
            let center = CellPosition(x: column * SimulationGrid.chunkSize + 32, y: -80 * SimulationGrid.chunkSize + 32)
            var uninterrupted = try makeRun(playerAt: center, killed: fillers)
            let encoded = try encode(uninterrupted)
            XCTAssertEqual(encoded.bytes.count - encoded.offsets[.killed]!, 4_612)
            var restored = try codec.decode(encoded.bytes).run
            XCTAssertEqual(restored.creaturePopulation.killed, fillers)

            try step(&uninterrupted)
            // No death yet, so the kill below is the first after the save.
            guard uninterrupted.creaturePopulation.killed == fillers,
                  let victim = uninterrupted.creatures.first(where: {
                      uninterrupted.creaturePopulation.identity(of: $0.id) != nil
                  }) else { continue }
            let identity = try XCTUnwrap(uninterrupted.creaturePopulation.identity(of: victim.id))
            try step(&restored)
            XCTAssertEqual(restored.creaturePopulation.identity(of: victim.id), identity)

            uninterrupted.testKillCreature(id: victim.id)
            restored.testKillCreature(id: victim.id)
            try step(&uninterrupted)
            try step(&restored)
            XCTAssertEqual(restored.creaturePopulation.killed, uninterrupted.creaturePopulation.killed)
            XCTAssertEqual(restored.creaturePopulation.killed.count, StreamedCreatures.maxKilledSpawns)
            XCTAssertFalse(restored.creaturePopulation.isKilled(fillers[0]))
            XCTAssertEqual(restored.creaturePopulation.killed.last, identity)
            return
        }
        XCTFail("seed \(seed) plans no creature in any of the columns")
    }

    // MARK: - Rejections

    func testRejectsEveryInvalidKilledSpawn() throws {
        let encoded = try encode(try makeRun(killed: twoKills))
        let start = encoded.offsets[.killed]!
        let chunks = StreamedWorld.worldChunks
        let first = Self.headerByteCount
        let second = first + Self.entryByteCount
        let firstEntry = Array(encoded.bytes[(start + first)..<(start + second)])
        let cases: [(offset: Int, bytes: [UInt8], field: StreamedRunKilledSpawnField, label: String)] = [
            (0, little(UInt32(StreamedCreatures.maxKilledSpawns + 1)), .count, "513 kills"),
            (first, little(Int32(chunks.x.lowerBound - 1)), .chunk, "left of the world"),
            (first, little(Int32(chunks.x.upperBound + 1)), .chunk, "right of the world"),
            (second + 4, little(Int32(chunks.y.lowerBound - 1)), .chunk, "below the world"),
            (second + 4, little(Int32(chunks.y.upperBound + 1)), .chunk, "above the world"),
            (first + 8, [2], .planIndex, "plan index 2"),
            (second, firstEntry, .duplicate, "the first spawn again"),
        ]
        for (offset, bytes, field, label) in cases {
            var patched = encoded.bytes
            patched.replaceSubrange(start + offset..<start + offset + bytes.count, with: bytes)
            assertDecodeThrows(patched, .invalidKilledSpawns(field), label)
        }
        XCTAssertEqual(Set(cases.map(\.field)), Set(StreamedRunKilledSpawnField.allCases), "every field has a rejection")
    }

    func testEncodeRefusesInvalidKilledSpawns() throws {
        let chunks = StreamedWorld.worldChunks
        let tooMany = (0...StreamedCreatures.maxKilledSpawns).map {
            Identity(chunk: ChunkPosition(x: $0 % chunks.x.count, y: chunks.y.lowerBound + $0 / chunks.x.count), index: 0)
        }
        let cases: [(killed: [Identity], field: StreamedRunKilledSpawnField)] = [
            (tooMany, .count),
            ([Identity(chunk: ChunkPosition(x: chunks.x.upperBound + 1, y: -1), index: 0)], .chunk),
            ([Identity(chunk: ChunkPosition(x: 0, y: -1), index: StreamedWorldGenerator.maxCreatureSpawnsPerChunk)],
             .planIndex),
            ([Identity(chunk: ChunkPosition(x: 0, y: -1), index: -1)], .planIndex),
            ([twoKills[0], twoKills[1], twoKills[0]], .duplicate),
        ]
        for (killed, field) in cases {
            XCTAssertThrowsError(try encode(try makeRun(killed: killed)), "\(field)") {
                XCTAssertEqual($0 as? StreamedRunSaveError, .invalidKilledSpawns(field), "\(field)")
            }
        }
        XCTAssertEqual(Set(cases.map(\.field)), Set(StreamedRunKilledSpawnField.allCases), "every field has a refusal")
    }

    func testRejectsTruncatedKilledSection() throws {
        let encoded = try encode(try makeRun(killed: twoKills))
        let start = encoded.offsets[.killed]!
        XCTAssertEqual(encoded.bytes.count - start, Self.headerByteCount + 2 * Self.entryByteCount)
        for cut in start..<encoded.bytes.count {
            assertDecodeThrows(Array(encoded.bytes[..<cut]), .truncated(.killed), "cut at killed byte \(cut - start)")
        }
        assertDecodeThrows(encoded.bytes + [0], .trailingBytes(1), "one byte after the last kill")
    }

    // MARK: - Fixtures

    /// A run restored with `killed`, before its first step, the player at
    /// `player` or on the spawn pad.
    private func makeRun(playerAt player: CellPosition? = nil, killed: [Identity]) throws -> StreamedRun {
        var world = try StreamedWorld(seed: seed)
        let spawn = try StreamedRun.startPosition(.spawnPad, generator: world.generator)
        let character = FixtureCharacter(position: player ?? spawn)
        _ = try world.recenter(on: StreamedRun.focus(forCameraCenter: character.cameraCenter))
        return try StreamedRun(restoring: .spawnPad, world: world, character: character, vitals: PlayerVitals(),
                               usedSanctuaries: 0, gold: StreamedGold(), killed: killed)
    }

    private func step(_ run: inout StreamedRun) throws {
        var camera = StreamedRunCamera()
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
    }

    private func encode(_ run: StreamedRun) throws -> Encoded {
        try codec.encodeWithSectionOffsets(run, wands: .streamedRunStart(seed: run.seed))
    }

    private func assertDecodeThrows(_ bytes: [UInt8], _ expected: StreamedRunSaveError, _ label: String,
                                    line: UInt = #line) {
        XCTAssertThrowsError(try codec.decode(bytes), label, line: line) {
            XCTAssertEqual($0 as? StreamedRunSaveError, expected, label, line: line)
        }
    }

    private func little<Value: FixedWidthInteger>(_ value: Value) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }
}
