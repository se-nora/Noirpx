import WorldTestSupport
import XCTest
@testable import SimulationCore

/// The liquid flow field in the persisted digests and in the Beacon v1,
/// Cave Run v3 and run save blocks: round trips, resume equivalence and
/// fail-closed decoding.
final class ChunkFlowSaveTests: XCTestCase {
    private let codec = SaveCodec()
    private let worldRect = ChunkRegion(x: -8...7, y: -8...7)

    // MARK: - Digest

    func testFlowOnlyDifferenceChangesBothDigests() throws {
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        cells[0] = .oil
        let chunks: [ChunkPosition: (cells: [Material], thermalStates: [ThermalCellState],
                                     velocityYQ8: [Int32], travelRemainderQ8: [Int32])] = [
            ChunkPosition(x: 0, y: 0): (
                cells,
                [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount),
                [Int32](repeating: 0, count: SimulationGrid.cellCount),
                [Int32](repeating: 0, count: SimulationGrid.cellCount)
            ),
        ]
        func simulation(_ flows: [ChunkPosition: FlowVelocity]) -> Simulation {
            Simulation(seed: 5, tick: 9, randomState: 77, worldRect: worldRect,
                       chunksWithMotion: chunks, commands: [:], chunkFlows: flows)
        }
        let flow = [ChunkPosition(x: 0, y: 0): FlowVelocity(dx: 128, dy: -64)]
        let still = simulation([:]).snapshot
        let flowing = simulation(flow).snapshot
        let flowingAgain = simulation(flow).snapshot
        XCTAssertEqual(still.fullChunks, flowing.fullChunks)

        func persistedDigest(_ snapshot: SimulationSnapshot) -> UInt64 {
            codec.computeV4Digest(seed: snapshot.seed, tick: snapshot.tick, randomState: snapshot.randomState,
                                  chunks: snapshot.fullChunks, chunkFlows: snapshot.chunkFlows)
        }
        XCTAssertNotEqual(still.digest, flowing.digest)
        XCTAssertNotEqual(persistedDigest(still), persistedDigest(flowing))
        XCTAssertEqual(flowing.digest, flowingAgain.digest)
        XCTAssertEqual(persistedDigest(flowing), persistedDigest(flowingAgain))
    }

    // MARK: - Beacon v1

    func testBeaconRoundTripKeepsTheFlowField() throws {
        let run = try flowingBeaconRun()
        let flows = run.simulation.snapshot.chunkFlows
        XCTAssertFalse(flows.isEmpty, "precondition: the painted oil must flow")
        let bytes = try codec.encode(run)
        let decoded = try codec.decode(bytes)
        XCTAssertEqual(decoded.simulation.snapshot.chunkFlows, flows)
        XCTAssertEqual(decoded.simulation.chunkFlows, run.simulation.chunkFlows)
        XCTAssertEqual(decoded.simulation.snapshot.digest, run.simulation.snapshot.digest)
        XCTAssertEqual(try codec.encode(decoded), bytes)
    }

    func testBeaconDecodeRejectsBadFlowBlocks() throws {
        let run = try flowingBeaconRun()
        let flows = run.simulation.snapshot.chunkFlows
        let bytes = try codec.encode(run)
        let block = try uniqueOffset(of: flowBlock(flows), in: bytes)

        assertThrows(replacingU16(2049, at: dyOffset(block, entry: 0), in: bytes),
                     .invalidChunkFlow(flows[0].position)) { _ = try self.codec.decode($0) }
        assertTruncated(replacingU32(.max, at: block, in: bytes)) { _ = try self.codec.decode($0) }
        XCTAssertThrowsError(try codec.decode(tamperedDX(bytes, block: block, flows: flows))) { error in
            guard case SaveError.digestMismatch = error else { return XCTFail("expected digestMismatch, got \(error)") }
        }
        assertThrows(replacingU16(20, at: 10, in: bytes), .unsupportedDigestVersion(20)) { _ = try self.codec.decode($0) }
    }

    // MARK: - Run format

    func testRunFormatRoundTripKeepsTheFlowField() throws {
        let run = try flowingCaveRun()
        let flows = run.simulation.snapshot.chunkFlows
        XCTAssertFalse(flows.isEmpty, "precondition: the painted oil must flow")

        let state = try saveState(of: run)
        XCTAssertEqual(state.chunkFlows, flows)
        let decoded = try codec.decodeRun(codec.encodeRun(state))
        XCTAssertEqual(decoded.chunkFlows, flows)
        XCTAssertEqual(decoded.storedDigest, state.storedDigest)

        var loaded = Simulation(seed: 0, worldRect: worldRect)
        try loaded.loadRunSaveState(decoded)
        XCTAssertEqual(loaded.snapshot.chunkFlows, flows)
        XCTAssertEqual(loaded.snapshot.digest, run.simulation.snapshot.digest)

        let restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(restored.simulation.snapshot.chunkFlows, flows)
        XCTAssertEqual(restored.simulation.snapshot, run.simulation.snapshot)
    }

    func testRunFormatDecodeRejectsBadFlowBlocks() throws {
        let run = try flowingCaveRun()
        let flows = run.simulation.snapshot.chunkFlows
        let bytes = try codec.encodeRun(saveState(of: run))
        let block = try uniqueOffset(of: flowBlock(flows), in: bytes)

        let badDY = editingRunContent(bytes) {
            $0 = replacingU16(UInt16(bitPattern: -2049), at: dyOffset(block, entry: 0), in: $0)
        }
        assertThrows(badDY, .invalidChunkFlow(flows[0].position)) { _ = try self.codec.decodeRun($0) }
        let hugeCount = editingRunContent(bytes) { $0 = replacingU32(.max, at: block, in: $0) }
        assertTruncated(hugeCount) { _ = try self.codec.decodeRun($0) }
        let movedDX = editingRunContent(bytes) { $0 = tamperedDX($0, block: block, flows: flows) }
        XCTAssertThrowsError(try codec.decodeRun(movedDX)) { error in
            guard case SaveError.digestMismatch = error else { return XCTFail("expected digestMismatch, got \(error)") }
        }
        assertThrows(replacingU16(20, at: 10, in: bytes), .unsupportedDigestVersion(20)) { _ = try self.codec.decodeRun($0) }
    }

    func testRestoreAndLoadRejectAnInvalidFlowField() throws {
        let state = try saveState(of: flowingCaveRun())
        let first = state.chunkFlows[0]
        let tooFast = RunSaveState(copying: state, chunkFlows: [
            ChunkFlowVelocity(position: first.position, velocity: FlowVelocity(dx: 2049, dy: 0)),
        ])
        let duplicated = RunSaveState(copying: state, chunkFlows: [first, first])
        for invalid in [tooFast, duplicated] {
            XCTAssertThrowsError(try CaveRun.restore(from: invalid)) { error in
                XCTAssertEqual(error as? SaveError, .invalidChunkFlow(first.position))
            }
            var simulation = Simulation(seed: 0, worldRect: worldRect)
            XCTAssertThrowsError(try simulation.loadRunSaveState(invalid)) { error in
                XCTAssertEqual(error as? SaveError, .invalidChunkFlow(first.position))
            }
        }
        XCTAssertThrowsError(try codec.encodeRun(tooFast)) { error in
            XCTAssertEqual(error as? SaveError, .invalidChunkFlow(first.position))
        }
    }

    // MARK: - Cave Run v3

    /// Oil spreading along a one-cell corridor flows while every cell's motion
    /// state stays zero, which is the state Cave Run v3 (no motion block) can
    /// carry exactly. The save must resume tick-for-tick like the unsaved run.
    func testCaveRunV3ResumeOfAFlowingOilPoolMatchesTheUnsavedRun() throws {
        var saved = try corridorSimulation()
        var saveTick: UInt64?
        for _ in 0..<60 {
            try saved.advance()
            let snapshot = saved.snapshot
            if !snapshot.chunkFlows.isEmpty && Self.hasNoMotion(snapshot) {
                saveTick = snapshot.tick
                break
            }
        }
        let tick = try XCTUnwrap(saveTick, "precondition: a tick with oil flow and no motion state")
        let atSave = saved.snapshot
        XCTAssertTrue(Self.hasNoMotion(atSave))
        XCTAssertFalse(atSave.chunkFlows.isEmpty)

        var control = try corridorSimulation()
        while control.snapshot.tick < tick { try control.advance() }
        XCTAssertEqual(control.snapshot.digest, atSave.digest)

        let bytes = try saved.encodedCaveRun(digest: atSave.digest, characterPosition: CellPosition(x: 0, y: 0),
                                             characterGrounded: true, characterVerticalVelocity: 0,
                                             characterVerticalRemainder: 0)
        XCTAssertEqual(try codec.decodeCaveRun(bytes).chunkFlows, atSave.chunkFlows)
        var loaded = Simulation(seed: 0, worldRect: worldRect)
        try loaded.loadCaveRun(from: bytes)
        XCTAssertEqual(loaded.snapshot.chunkFlows, atSave.chunkFlows)
        XCTAssertEqual(loaded.snapshot.digest, atSave.digest)

        for _ in 0..<120 {
            try control.advance()
            try loaded.advance()
            XCTAssertEqual(loaded.snapshot.digest, control.snapshot.digest, "tick \(control.snapshot.tick)")
        }
    }

    func testCaveRunV3DecodeRejectsBadFlowBlocks() throws {
        let flows = [
            ChunkFlowVelocity(position: ChunkPosition(x: 1, y: 0), velocity: FlowVelocity(dx: 300, dy: -2048)),
            ChunkFlowVelocity(position: ChunkPosition(x: 2, y: 0), velocity: FlowVelocity(dx: 2048, dy: 7)),
        ]
        let bytes = try caveRunBytes(flows: flows)
        XCTAssertEqual(try codec.decodeCaveRun(bytes).chunkFlows, flows)
        let block = bytes.count - 4 - 2 * SaveCodec.chunkFlowEntryByteCount
        XCTAssertEqual(try uniqueOffset(of: flowBlock(flows), in: bytes), block)
        let decode: ([UInt8]) throws -> Void = { _ = try self.codec.decodeCaveRun($0) }
        let secondX = block + 4 + SaveCodec.chunkFlowEntryByteCount

        assertThrows(replacingU32(1, at: secondX, in: bytes), .invalidChunkFlow(ChunkPosition(x: 1, y: 0)), decode)
        assertThrows(replacingU32(0, at: secondX, in: bytes), .invalidChunkFlow(ChunkPosition(x: 0, y: 0)), decode)
        assertThrows(replacingU16(2049, at: dyOffset(block, entry: 0), in: bytes),
                     .invalidChunkFlow(ChunkPosition(x: 1, y: 0)), decode)
        let outOfRange = SimulationGrid.coordinateLimit / SimulationGrid.chunkSize + 1
        assertThrows(replacingU32(UInt32(outOfRange), at: secondX, in: bytes),
                     .invalidChunkFlow(ChunkPosition(x: outOfRange, y: 0)), decode)

        assertTruncated(withPayloadSize(Array(bytes.dropLast())), decode)
        assertTruncated(replacingU32(.max, at: block, in: bytes), decode)
        let trailing = withPayloadSize(bytes + [0])
        assertThrows(trailing, .payloadSizeMismatch(declaredBytes: trailing.count, actualBytes: bytes.count), decode)
        assertThrows(replacingU16(20, at: 10, in: bytes), .unsupportedDigestVersion(20), decode)
    }

    func testCaveRunV3LoadRejectsATamperedFlowEntry() throws {
        var simulation = try corridorSimulation()
        var flows: [ChunkFlowVelocity] = []
        while flows.isEmpty && simulation.snapshot.tick < 60 {
            try simulation.advance()
            flows = simulation.snapshot.chunkFlows
        }
        XCTAssertFalse(flows.isEmpty, "precondition: the oil must flow")
        let bytes = try simulation.encodedCaveRun(digest: simulation.snapshot.digest,
                                                  characterPosition: CellPosition(x: 0, y: 0),
                                                  characterGrounded: true, characterVerticalVelocity: 0,
                                                  characterVerticalRemainder: 0)
        let block = try uniqueOffset(of: flowBlock(flows), in: bytes)
        var loaded = Simulation(seed: 0, worldRect: worldRect)
        XCTAssertThrowsError(try loaded.loadCaveRun(from: tamperedDX(bytes, block: block, flows: flows))) { error in
            guard case SaveError.digestMismatch = error else { return XCTFail("expected digestMismatch, got \(error)") }
        }
    }

    // MARK: - Fixtures

    /// Oil cells in a one-cell-high corridor of solid: they can only spread sideways.
    private func corridorSimulation() throws -> Simulation {
        var simulation = Simulation(seed: 61, worldRect: worldRect)
        for x in -16..<80 {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: -1), material: .solid))
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 1), material: .solid))
        }
        for x in 56..<64 {
            try simulation.enqueue(SimulationCommand(tick: 1, position: CellPosition(x: x, y: 0), material: .oil))
        }
        return simulation
    }

    private static func hasNoMotion(_ snapshot: SimulationSnapshot) -> Bool {
        snapshot.fullChunks.allSatisfy { chunk in
            chunk.velocityYQ8.allSatisfy { $0 == 0 } && chunk.travelRemainderQ8.allSatisfy { $0 == 0 }
        }
    }

    private func flowingBeaconRun() throws -> BeaconRun {
        var run = try BeaconRun(seed: DailyWorld.seed)
        for x in 200..<216 {
            for y in 150..<154 {
                try run.paint(.oil, at: CellPosition(x: x, y: y))
            }
        }
        for _ in 0..<4 { try run.advance(horizontal: 0, jump: false) }
        return run
    }

    /// A cave run with oil painted into its topmost empty cells, a few ticks on.
    private func flowingCaveRun() throws -> CaveRun {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let extents = run.world.extents
        let snapshot = run.simulation.snapshot
        var painted = 0
        rows: for y in stride(from: extents.maxY, through: extents.minY, by: -1) {
            for x in extents.minX...extents.maxX {
                guard try snapshot.material(at: CellPosition(x: x, y: y)) == .empty else { continue }
                try run.paint(.oil, at: CellPosition(x: x, y: y))
                painted += 1
                if painted == 24 { break rows }
            }
        }
        XCTAssertEqual(painted, 24)
        for _ in 0..<4 { try run.advance(horizontal: 0, jump: false) }
        return run
    }

    private func saveState(of run: CaveRun) throws -> RunSaveState {
        let wandRuntimes = run.wands.indices.map { index in
            WandController(wand: run.wands[index], manaPool: ManaPool(),
                           seed: run.seed, wandIndex: index).saveRuntimeState()
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: wandRuntimes))
    }

    private func caveRunBytes(flows: [ChunkFlowVelocity]) throws -> [UInt8] {
        try codec.encodeCaveRun(seed: 1, tick: 4, randomState: 9, digest: 0, chunks: [], commands: [],
                                chunkFlows: flows, characterPosition: CellPosition(x: 0, y: 0),
                                characterGrounded: true, characterVerticalVelocity: 0,
                                characterVerticalRemainder: 0)
    }

    // MARK: - Byte surgery

    /// The wire form of a flow block: u32 count, then i32 x, i32 y, u16 dx, u16 dy per entry.
    private func flowBlock(_ flows: [ChunkFlowVelocity]) -> [UInt8] {
        var bytes = littleEndian(UInt32(flows.count))
        for flow in flows {
            bytes += littleEndian(UInt32(bitPattern: Int32(flow.position.x)))
            bytes += littleEndian(UInt32(bitPattern: Int32(flow.position.y)))
            bytes += littleEndian(UInt16(bitPattern: flow.velocity.dx))
            bytes += littleEndian(UInt16(bitPattern: flow.velocity.dy))
        }
        return bytes
    }

    private func littleEndian<Value: FixedWidthInteger>(_ value: Value) -> [UInt8] {
        (0..<(Value.bitWidth / 8)).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
    }

    private func uniqueOffset(of needle: [UInt8], in bytes: [UInt8]) throws -> Int {
        let offsets = (0...(bytes.count - needle.count)).filter { bytes[$0..<($0 + needle.count)].elementsEqual(needle) }
        XCTAssertEqual(offsets.count, 1, "the flow block must occur exactly once")
        return try XCTUnwrap(offsets.first)
    }

    private func dyOffset(_ block: Int, entry: Int) -> Int {
        block + 4 + entry * SaveCodec.chunkFlowEntryByteCount + 10
    }

    /// The first entry's dx moved by one, still within bounds and order.
    private func tamperedDX(_ bytes: [UInt8], block: Int, flows: [ChunkFlowVelocity]) -> [UInt8] {
        let dx = flows[0].velocity.dx
        let changed = dx < FlowVelocity.maximumMagnitudeQ8 ? dx + 1 : dx - 1
        return replacingU16(UInt16(bitPattern: changed), at: block + 4 + 8, in: bytes)
    }

    private func replacingU16(_ value: UInt16, at offset: Int, in bytes: [UInt8]) -> [UInt8] {
        var copy = bytes
        copy.replaceSubrange(offset..<(offset + 2), with: littleEndian(value))
        return copy
    }

    private func replacingU32(_ value: UInt32, at offset: Int, in bytes: [UInt8]) -> [UInt8] {
        var copy = bytes
        copy.replaceSubrange(offset..<(offset + 4), with: littleEndian(value))
        return copy
    }

    /// The bytes with the header's payload size fixed to match their length.
    private func withPayloadSize(_ bytes: [UInt8]) -> [UInt8] {
        replacingU32(UInt32(bytes.count - SaveCodec.headerByteCount), at: 12, in: bytes)
    }

    private func assertThrows(_ bytes: [UInt8], _ expected: SaveError,
                              _ decode: ([UInt8]) throws -> Void,
                              file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try decode(bytes), file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, expected, file: file, line: line)
        }
    }

    private func assertTruncated(_ bytes: [UInt8], _ decode: ([UInt8]) throws -> Void,
                                 file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try decode(bytes), file: file, line: line) { error in
            guard case SaveError.truncatedInput(let needed, let available) = error else {
                return XCTFail("expected truncatedInput, got \(error)", file: file, line: line)
            }
            XCTAssertGreaterThan(needed, available, file: file, line: line)
        }
    }
}

private extension RunSaveState {
    /// `state` with its flow field replaced, every other field kept.
    init(copying state: RunSaveState, chunkFlows: [ChunkFlowVelocity]) {
        self.init(
            seed: state.seed, tick: state.tick, randomState: state.randomState, storedDigest: state.storedDigest,
            chunks: state.chunks, commands: state.commands, chunkFlows: chunkFlows,
            characterPosition: state.characterPosition, characterGrounded: state.characterGrounded,
            characterVerticalVelocity: state.characterVerticalVelocity,
            characterVerticalRemainder: state.characterVerticalRemainder,
            characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
            characterFallStartY: state.characterFallStartY,
            healthThousandths: state.healthThousandths, runGold: state.runGold, runKills: state.runKills,
            level: state.level, biomeName: state.biomeName, outcome: state.outcome,
            causeOfDeath: state.causeOfDeath, lastDamageCause: state.lastDamageCause,
            playerStatuses: state.playerStatuses, runStartTick: state.runStartTick, fallLimit: state.fallLimit,
            nextCreatureId: state.nextCreatureId, maxGlobalExcavations: state.maxGlobalExcavations,
            globalExcavatedCells: state.globalExcavatedCells, wormExcavations: state.wormExcavations,
            activePerks: state.activePerks, flaskCapacity: state.flaskCapacity, flaskContents: state.flaskContents,
            wands: state.wands, wandRuntimes: state.wandRuntimes,
            worldWidth: state.worldWidth, worldHeight: state.worldHeight, worldSpawn: state.worldSpawn,
            worldExtentsMinX: state.worldExtentsMinX, worldExtentsMinY: state.worldExtentsMinY,
            worldExtentsMaxX: state.worldExtentsMaxX, worldExtentsMaxY: state.worldExtentsMaxY,
            creatures: state.creatures, biomeHazards: state.biomeHazards, nextHazardId: state.nextHazardId,
            modifiers: state.modifiers, pickups: state.pickups, nextPickupId: state.nextPickupId,
            sanctuary: state.sanctuary, debris: state.debris, boss: state.boss, carriedParts: state.carriedParts
        )
    }
}
