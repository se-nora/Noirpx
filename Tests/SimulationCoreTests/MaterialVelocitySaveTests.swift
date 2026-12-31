import WorldTestSupport
import XCTest
@testable import SimulationCore

final class MaterialVelocitySaveTests: XCTestCase {
    private let codec = SaveCodec()

    private func readU32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | UInt32(bytes[offset + 1]) << 8
            | UInt32(bytes[offset + 2]) << 16
            | UInt32(bytes[offset + 3]) << 24
    }

    private func writeI32(_ value: Int32, into bytes: inout [UInt8], at offset: Int) {
        let bits = UInt32(bitPattern: value)
        for shift in stride(from: 0, to: 32, by: 8) {
            bytes[offset + shift / 8] = UInt8(truncatingIfNeeded: bits >> shift)
        }
    }

    private func minimalState(chunks: [ChunkSnapshot]) -> RunSaveState {
        RunSaveState(
            seed: 1, tick: 0, randomState: 1, storedDigest: 0,
            chunks: chunks, commands: [:], chunkFlows: [],
            characterPosition: .init(x: 0, y: 0), characterGrounded: true,
            characterVerticalVelocity: 0, characterVerticalRemainder: 0,
            characterLastLandingImpactVelocity: 0,
            healthThousandths: 3000, runGold: 0, runKills: 0, level: 1, biomeName: "test",
            outcome: .playing, causeOfDeath: nil, lastDamageCause: nil,
            runStartTick: 0, fallLimit: 100,
            nextCreatureId: 1, maxGlobalExcavations: 0, globalExcavatedCells: 0,
            wormExcavations: [], activePerks: [], flaskCapacity: 10, flaskContents: [],
            wands: [], wandRuntimes: [],
            worldWidth: 100, worldHeight: 100, worldSpawn: .init(x: 50, y: 50),
            worldExtentsMinX: 0, worldExtentsMinY: 0,
            worldExtentsMaxX: 99, worldExtentsMaxY: 99,
            creatures: [], biomeHazards: [], nextHazardId: 1
        )
    }

    private func targetMotionOffset(in bytes: [UInt8], position: CellPosition) throws -> Int {
        let wanted = SimulationGrid.locate(position)
        var offset = SaveCodec.headerByteCount + 24 + 26 // seed/tick/rng, character block incl. fallStartY
        let chunkCount = Int(readU32(bytes, offset))
        offset += 4
        for _ in 0..<chunkCount {
            let chunk = ChunkPosition(
                x: Int(Int32(bitPattern: readU32(bytes, offset))),
                y: Int(Int32(bitPattern: readU32(bytes, offset + 4)))
            )
            let cellCount = Int(readU32(bytes, offset + 8))
            offset += 12
            for _ in 0..<cellCount {
                let localIndex = Int(readU32(bytes, offset))
                let materialOffset = offset + 4
                let velocityOffset = materialOffset + 1 + 12
                if chunk == wanted.0 && localIndex == wanted.1 {
                    return velocityOffset
                }
                offset += 25
            }
        }
        throw NSError(domain: "MaterialVelocitySaveTests", code: 1)
    }

    /// Clears the cells around and below `position`, so that sand painted there
    /// falls in every world.
    private func openAir(around position: CellPosition, in run: inout CaveRun) {
        run.mutateSimulation { simulation in
            for x in (position.x - 2)...(position.x + 2) {
                for y in (position.y - 4)...(position.y + 2) { simulation.set(.empty, at: CellPosition(x: x, y: y)) }
            }
        }
    }

    func testRunFormatRoundTripPreservesMidFallMotionAndCanonicalBytes() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let position = CellPosition(x: 0, y: 0)
        openAir(around: position, in: &run)
        try run.paint(.sand, at: position)
        try run.advance(horizontal: 0, jump: false)

        let bytes = try codec.encodeRun(run)
        XCTAssertEqual(UInt16(bytes[4]) | UInt16(bytes[5]) << 8, SaveCodec.runFormatVersion)
        XCTAssertEqual(UInt16(bytes[8]) | UInt16(bytes[9]) << 8, SaveCodec.rulesVersion)
        let motionOffset = try targetMotionOffset(in: bytes, position: position)
        XCTAssertEqual(Array(bytes[motionOffset..<(motionOffset + 8)]),
                       [0x80, 0xff, 0xff, 0xff, 0x80, 0xff, 0xff, 0xff])

        let decoded = try codec.decodeRun(bytes)
        let chunkPosition = SimulationGrid.locate(position).0
        let index = SimulationGrid.locate(position).1
        let chunk = try XCTUnwrap(decoded.chunks.first { $0.position == chunkPosition })
        XCTAssertEqual(chunk.velocityYQ8[index], -128)
        XCTAssertEqual(chunk.travelRemainderQ8[index], -128)
        XCTAssertEqual(try codec.encodeRun(decoded), bytes)
    }

    @available(*, deprecated) // exercises the deprecated save/course API on purpose
    func testCaveRunPublicSaveAPIsRoundTripMidFallMotion() throws {
        // This format restores no creatures, which would change cells on their own.
        var control = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        control.creatures.removeAll()
        let sand = CellPosition(x: 0, y: 20)
        openAir(around: sand, in: &control)
        try control.paint(.sand, at: sand)
        try control.advance(horizontal: 0, jump: false)
        control.character = FixtureCharacter(
            position: .init(x: 3, y: 12), grounded: false,
            verticalVelocity: -4, verticalRemainder: -1
        )

        let bytes = try XCTUnwrap(control.makeSaveState())
        XCTAssertEqual(UInt16(bytes[4]) | UInt16(bytes[5]) << 8, SaveCodec.runFormatVersion)

        var restored = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        restored.creatures.removeAll()
        let restoredCharacter = try restored.loadCaveRun(from: bytes)
        XCTAssertEqual(restoredCharacter, control.character)
        XCTAssertEqual(restored.simulation.snapshot.digest, control.simulation.snapshot.digest)
        XCTAssertEqual(try restored.simulation.snapshot.motionState(at: sand),
                       try control.simulation.snapshot.motionState(at: sand))

        try control.advance(horizontal: 0, jump: false)
        try restored.advance(horizontal: 0, jump: false)
        XCTAssertEqual(restored.simulation.snapshot, control.simulation.snapshot)
    }

    func testRestoreFromRunSaveStatePreservesMotion() throws {
        var control = try CaveRun(seed: DailyWorld.seed)
        let sand = CellPosition(x: 0, y: 20)
        openAir(around: sand, in: &control)
        try control.paint(.sand, at: sand)
        try control.advance(horizontal: 0, jump: false)
        XCTAssertNotEqual(try control.simulation.snapshot.motionState(at: sand), .zero)

        let runtimes = control.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 100, cooldowns: Array(repeating: 0, count: wand.slots.count),
                castState: .idle, nextSlotIndex: 0, rngState: 42,
                modifierQueue: [], pendingAimOffsets: []
            )
        }
        let state = try XCTUnwrap(control.makeSaveState(wandRuntime: runtimes))
        let decoded = try codec.decodeRun(codec.encodeRun(state))
        let restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(try restored.simulation.snapshot.motionState(at: sand),
                       try control.simulation.snapshot.motionState(at: sand))
        XCTAssertEqual(restored.simulation.snapshot.digest, control.simulation.snapshot.digest)
    }

    func testRunFormatRejectsOlderFormatRulesAndOutOfRangeMotion() throws {
        var run = try CaveRun(seed: DailyWorld.seed, width: 128, height: 64)
        let position = CellPosition(x: 0, y: 0)
        openAir(around: position, in: &run)
        try run.paint(.sand, at: position)
        try run.advance(horizontal: 0, jump: false)
        let bytes = try codec.encodeRun(run)

        var oldFormat = bytes
        oldFormat[4] = 4
        oldFormat[5] = 0
        XCTAssertThrowsError(try codec.decodeRun(oldFormat)) {
            XCTAssertEqual($0 as? SaveError, .unknownFormatVersion(4))
        }

        var oldRules = bytes
        oldRules[8] = 13
        oldRules[9] = 0
        XCTAssertThrowsError(try codec.decodeRun(oldRules)) {
            XCTAssertEqual($0 as? SaveError, .unsupportedRulesVersion(13))
        }

        let motionOffset = try targetMotionOffset(in: bytes, position: position)
        let invalidVelocity = UInt32(bitPattern: -513)
        let invalidMotion = editingRunContent(bytes) { content in
            for shift in stride(from: 0, to: 32, by: 8) {
                content[motionOffset + shift / 8] = UInt8(truncatingIfNeeded: invalidVelocity >> shift)
            }
        }
        XCTAssertThrowsError(try codec.decodeRun(invalidMotion)) {
            guard case .invalidMotionState = $0 as? SaveError else {
                return XCTFail("Expected invalid motion rejection, got \($0)")
            }
        }

        let invalidIndex = SimulationGrid.locate(position).1
        let invalidVelocityChunk = ChunkSnapshot(
            position: .init(x: 0, y: 0),
            cells: makeCells(with: .sand, at: invalidIndex),
            velocityYQ8: makeMotionValues(-513, at: invalidIndex),
            travelRemainderQ8: [Int32](repeating: 0, count: SimulationGrid.cellCount)
        )
        XCTAssertThrowsError(try codec.encodeRun(minimalState(chunks: [invalidVelocityChunk]))) {
            guard case .invalidMotionState = $0 as? SaveError else {
                return XCTFail("Expected encoder to reject out-of-range velocity, got \($0)")
            }
        }
    }

    func testNonProfileAndOutOfRangeRemaindersAreRejectedOnEncodeAndDecode() throws {
        let cellCount = SimulationGrid.cellCount
        let index = SimulationGrid.locate(.init(x: 0, y: 0)).1

        var solidCells = [Material](repeating: .empty, count: cellCount)
        var solidRemainders = [Int32](repeating: 0, count: cellCount)
        solidCells[index] = .solid
        solidRemainders[index] = 1
        let invalidSolid = ChunkSnapshot(
            position: .init(x: 0, y: 0), cells: solidCells,
            travelRemainderQ8: solidRemainders
        )
        XCTAssertThrowsError(try codec.encodeRun(minimalState(chunks: [invalidSolid]))) {
            guard case .invalidMotionState = $0 as? SaveError else {
                return XCTFail("Expected encoder to reject non-profile remainder, got \($0)")
            }
        }

        var validSolid = solidRemainders
        validSolid[index] = 0
        let solidChunk = ChunkSnapshot(
            position: .init(x: 0, y: 0), cells: solidCells,
            travelRemainderQ8: validSolid
        )
        let solidBytes = try codec.encodeRun(minimalState(chunks: [solidChunk]))
        let solidMotionOffset = try targetMotionOffset(in: solidBytes, position: .init(x: 0, y: 0))
        let malformedSolid = editingRunContent(solidBytes) { writeI32(1, into: &$0, at: solidMotionOffset + 4) }
        XCTAssertThrowsError(try codec.decodeRun(malformedSolid)) {
            guard case .invalidMotionState = $0 as? SaveError else {
                return XCTFail("Expected decoder to reject non-profile remainder, got \($0)")
            }
        }

        var sandCells = [Material](repeating: .empty, count: cellCount)
        var sandRemainders = [Int32](repeating: 0, count: cellCount)
        sandCells[index] = .sand
        sandRemainders[index] = 256
        let invalidSand = ChunkSnapshot(
            position: .init(x: 0, y: 0), cells: sandCells,
            travelRemainderQ8: sandRemainders
        )
        XCTAssertThrowsError(try codec.encodeRun(minimalState(chunks: [invalidSand]))) {
            guard case .invalidMotionState = $0 as? SaveError else {
                return XCTFail("Expected encoder to reject out-of-range remainder, got \($0)")
            }
        }

        sandRemainders[index] = 0
        let sandChunk = ChunkSnapshot(
            position: .init(x: 0, y: 0), cells: sandCells,
            travelRemainderQ8: sandRemainders
        )
        let sandBytes = try codec.encodeRun(minimalState(chunks: [sandChunk]))
        let sandMotionOffset = try targetMotionOffset(in: sandBytes, position: .init(x: 0, y: 0))
        let malformedSand = editingRunContent(sandBytes) { writeI32(256, into: &$0, at: sandMotionOffset + 4) }
        XCTAssertThrowsError(try codec.decodeRun(malformedSand)) {
            guard case .invalidMotionState = $0 as? SaveError else {
                return XCTFail("Expected decoder to reject out-of-range remainder, got \($0)")
            }
        }
    }

    private func makeCells(with material: Material, at index: Int) -> [Material] {
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        cells[index] = material
        return cells
    }

    private func makeMotionValues(_ value: Int32, at index: Int) -> [Int32] {
        var values = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        values[index] = value
        return values
    }
}
