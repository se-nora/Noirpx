import WorldTestSupport
import XCTest
@testable import SimulationCore

/// Hardened save decoding tests: each case constructs a valid save, mutates one field
/// in the raw bytes to an invalid value, and verifies the specific `SaveError` is thrown.
final class SaveDecodeHardeningTests: XCTestCase {
    private let codec = SaveCodec()

    // MARK: - Helpers

    /// Creates a valid RunSaveState by running a minimal CaveRun.
    private func makeValidRunSaveState() throws -> RunSaveState {
        var run = try CaveRun(seed: DailyWorld.seed, width: 256, height: 128)
        for _ in 0..<10 {
            try run.advance(horizontal: 0, jump: false)
        }
        // Create proper empty wand runtimes matching the number of wands
        let emptyWandRuntimes = run.wands.map { wand in
            WandController.WandRuntimeState(
                manaCurrent: 0,
                cooldowns: Array(repeating: 0, count: Int(wand.capacity)),
                castState: .idle,
                nextSlotIndex: 0,
                rngState: 0,
                modifierQueue: [],
                pendingAimOffsets: []
            )
        }
        return try XCTUnwrap(run.makeSaveState(wandRuntime: emptyWandRuntimes))
    }

    /// Encodes a RunSaveState to bytes.
    private func encodeState(_ state: RunSaveState) throws -> [UInt8] {
        return try codec.encodeRun(state)
    }

    /// Sets the first byte of the one saved string equal to `needle` to 0xFF,
    /// reseals, and asserts the decode error names `field`.
    private func assertNonUTF8Rejected(_ needle: String, in state: RunSaveState, _ field: SaveField,
                                       file: StaticString = #filePath, line: UInt = #line) throws {
        let original = try encodeState(state)
        XCTAssertNoThrow(try codec.decodeRun(original), "unpatched save", file: file, line: line)
        let utf8 = Array(needle.utf8)
        let saved = [UInt8(truncatingIfNeeded: utf8.count), UInt8(truncatingIfNeeded: utf8.count >> 8)] + utf8
        let content = runContent(original)
        let matches = (SaveCodec.headerByteCount...(content.count - saved.count))
            .filter { content[$0..<($0 + saved.count)].elementsEqual(saved) }
        guard matches.count == 1 else {
            XCTFail("\(matches.count) saved strings equal \(needle), expected 1", file: file, line: line)
            return
        }
        let bytes = editingRunContent(original) { $0[matches[0] + 2] = 0xFF }
        XCTAssertThrowsError(try codec.decodeRun(bytes), file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(field), file: file, line: line)
        }
    }

    /// The first saved creature alone, without the relations and boss that name others.
    private func makeOneCreatureState() throws -> (state: RunSaveState, creature: CreatureSaveState) {
        let state = try makeValidRunSaveState()
        var creature = try XCTUnwrap(state.creatures.first)
        creature.packId = nil
        creature.lockedTargetId = nil
        return (withModifiedState(state, creatures: [creature], clearBoss: true), creature)
    }

    // MARK: - Byte reading helpers

    private func readU8(_ bytes: [UInt8], _ offset: inout Int) -> UInt8 {
        guard offset < bytes.count else { fatalError("readU8: offset \(offset) >= count \(bytes.count)") }
        defer { offset += 1 }
        return bytes[offset]
    }

    private func readU16(_ bytes: [UInt8], _ offset: inout Int) -> UInt16 {
        guard offset + 1 < bytes.count else { fatalError("readU16: offset \(offset) >= count \(bytes.count)") }
        defer { offset += 2 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private func readU32(_ bytes: [UInt8], _ offset: inout Int) -> UInt32 {
        guard offset + 3 < bytes.count else { fatalError("readU32: offset \(offset) >= count \(bytes.count)") }
        defer { offset += 4 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    private func readU64(_ bytes: [UInt8], _ offset: inout Int) -> UInt64 {
        guard offset + 7 < bytes.count else { fatalError("readU64: offset \(offset) >= count \(bytes.count)") }
        defer { offset += 8 }
        return UInt64(bytes[offset])
            | (UInt64(bytes[offset + 1]) << 8)
            | (UInt64(bytes[offset + 2]) << 16)
            | (UInt64(bytes[offset + 3]) << 24)
            | (UInt64(bytes[offset + 4]) << 32)
            | (UInt64(bytes[offset + 5]) << 40)
            | (UInt64(bytes[offset + 6]) << 48)
            | (UInt64(bytes[offset + 7]) << 56)
    }

    private func readI32(_ bytes: [UInt8], _ offset: inout Int) -> Int32 {
        Int32(bitPattern: readU32(bytes, &offset))
    }

    private func readString(_ bytes: [UInt8], _ offset: inout Int) -> String {
        let len = Int(readU16(bytes, &offset))
        guard offset + len <= bytes.count else { fatalError("readString: offset \(offset) + len \(len) > count \(bytes.count)") }
        let data = bytes[offset..<offset + len]
        offset += len
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Case 1: Wand count = 0

    func testWandCountZeroThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, wands: [], wandRuntimes: [])
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.wandCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected wandCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(count, 0)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minWandCount)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxWandCount)
        }
    }

    // MARK: - Case 2: Level < 0

    func testLevelNegativeThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, level: -1)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.levelOutOfRange(let level, let min) = error else {
                XCTFail("Expected levelOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(level, -1)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minLevel)
        }
    }

    // MARK: - Player health ceiling (base pool + max-health perk)

    func testHealthAtMaxPerkCeilingRoundTrips() throws {
        let state = try makeValidRunSaveState()
        XCTAssertEqual(state.healthThousandths, UInt32(CaveRun.baseMaxHealth * 1000))
        let modifiedState = withModifiedState(state, healthThousandths: UInt32(CaveRun.maxHealthCeiling * 1000))
        let decoded = try codec.decodeRun(try encodeState(modifiedState))
        XCTAssertEqual(decoded.healthThousandths, 130_000)
        XCTAssertEqual(try CaveRun.restore(from: decoded).health, 130)
    }

    func testFractionalHealthRoundTrips() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, healthThousandths: 57_321)
        let decoded = try codec.decodeRun(try encodeState(modifiedState))
        XCTAssertEqual(decoded.healthThousandths, 57_321)
        let restored = try CaveRun.restore(from: decoded)
        XCTAssertEqual(restored.healthThousandths, 57_321)
        XCTAssertEqual(restored.health, 58)
    }

    func testHealthAboveMaxPerkCeilingThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, healthThousandths: UInt32(CaveRun.maxHealthCeiling * 1000 + 1))
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.invalidGameplayField(.health) = error else {
                XCTFail("Expected invalidGameplayField(.health), got \(error)")
                return
            }
        }
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.invalidGameplayField(.health) = error else {
                XCTFail("Expected invalidGameplayField(.health), got \(error)")
                return
            }
        }
    }

    func testSaveWithPreviousRulesVersionIsRejected() throws {
        // Rules 21 stored health as one byte of whole hit points; such saves must not be misread.
        var bytes = try encodeState(try makeValidRunSaveState())
        bytes[8] = 21
        bytes[9] = 0
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case SaveError.unsupportedRulesVersion(21) = error else {
                XCTFail("Expected unsupportedRulesVersion(21), got \(error)")
                return
            }
        }
    }

    func testSaveWithPreviousFormatVersionIsRejected() throws {
        var bytes = try encodeState(try makeValidRunSaveState())
        bytes[4] = 10
        bytes[5] = 0
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case SaveError.unknownFormatVersion(10) = error else {
                XCTFail("Expected unknownFormatVersion(10), got \(error)")
                return
            }
        }
    }

    // MARK: - Case 3: World height ≤ 0

    func testWorldHeightZeroThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, worldHeight: 0)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.worldHeightOutOfRange(let height, let min, let max) = error else {
                XCTFail("Expected worldHeightOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(height, 0)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minWorldHeight)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxWorldHeight)
        }
    }

    func testWorldHeightNegativeThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, worldHeight: -5)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.worldHeightOutOfRange(let height, let min, _) = error else {
                XCTFail("Expected worldHeightOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(height, -5)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minWorldHeight)
        }
    }

    func testWorldHeightExcessiveThrows() throws {
        let state = try makeValidRunSaveState()
        let excessive = RunSaveState.ValidationBounds.maxWorldHeight + 1000
        let modifiedState = withModifiedState(state, worldHeight: excessive)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.worldHeightOutOfRange(let height, _, let max) = error else {
                XCTFail("Expected worldHeightOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(height, excessive)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxWorldHeight)
        }
    }

    // MARK: - Case 4: Duplicate creature IDs in worm excavations

    func testDuplicateCreatureIdsThrows() throws {
        let state = try makeValidRunSaveState()
        let existing = state.wormExcavations
        let duplicate = existing + [
            WormExcavationEntry(creatureId: 42, count: 5),
            WormExcavationEntry(creatureId: 42, count: 3)
        ]
        let modifiedState = withModifiedState(state, wormExcavations: duplicate)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.duplicateCreatureIds(let ids) = error else {
                XCTFail("Expected duplicateCreatureIds, got \(error)")
                return
            }
            XCTAssertTrue(ids.contains(42))
        }
    }

    // MARK: - Case 5: Flask count excessive / entry count out of range / total count out of range

    func testFlaskCountExcessiveThrows() throws {
        let state = try makeValidRunSaveState()
        // Create a state with entry count exceeding the bound (maxEntries = maxFlaskCount * 4 = 64)
        let excessiveFlasks = Array(repeating: FlaskContentEntry(material: .water, count: 1), count: 100)
        let modifiedState = withModifiedState(state, flaskContents: excessiveFlasks)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.flaskEntryCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected flaskEntryCountOutOfRange, got \(error)")
                return
            }
            XCTAssertGreaterThan(count, RunSaveState.ValidationBounds.maxFlaskCount * 4)
            XCTAssertEqual(min, 0)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxFlaskCount * 4)
        }
    }

    func testFlaskTotalCountExceedsCapacityThrows() throws {
        let state = try makeValidRunSaveState()
        // Create entries with valid individual counts but cumulative sum exceeding capacity
        let excessiveFlasks = Array(repeating: FlaskContentEntry(material: .water, count: 1), count: 20)
        let modifiedState = withModifiedState(state, flaskContents: excessiveFlasks)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.flaskTotalCountOutOfRange(let total, let capacity) = error else {
                XCTFail("Expected flaskTotalCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(total, 20)
            XCTAssertEqual(capacity, Flask.defaultCapacity)
        }
    }

    func testFlaskEntryCountOutOfRangeThrows() throws {
        let state = try makeValidRunSaveState()
        var modifiedContents = state.flaskContents
        if !modifiedContents.isEmpty {
            let first = modifiedContents[0]
            modifiedContents[0] = FlaskContentEntry(material: first.material, count: Flask.defaultCapacity + 100)
        } else {
            modifiedContents = [FlaskContentEntry(material: .water, count: Flask.defaultCapacity + 100)]
        }
        let modifiedState = withModifiedState(state, flaskContents: modifiedContents)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.flaskEntryCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected flaskEntryCountOutOfRange, got \(error)")
                return
            }
            XCTAssertGreaterThan(count, Flask.defaultCapacity)
            XCTAssertEqual(min, 0)
            XCTAssertEqual(max, Flask.defaultCapacity)
        }
    }

    // MARK: - Case 6: Wand nextSlotIndex out of range

    func testWandNextSlotIndexNegativeThrows() throws {
        // Use Int(UInt32.max) = 4294967295 which encodes as 0xFFFFFFFF without trapping.
        // The decoder reads it as UInt32 -> Int = 4294967295, which exceeds capacity.
        let state = try makeValidRunSaveState()
        guard !state.wands.isEmpty else {
            throw XCTSkip("No wands in test save")
        }
        let capacity = Int(state.wands[0].capacity)
        var modifiedRuntimes = state.wandRuntimes
        if !modifiedRuntimes.isEmpty {
            modifiedRuntimes[0] = WandController.WandRuntimeState(
                manaCurrent: modifiedRuntimes[0].manaCurrent,
                cooldowns: modifiedRuntimes[0].cooldowns,
                castState: modifiedRuntimes[0].castState,
                nextSlotIndex: Int(UInt32.max),  // Encodes as 0xFFFFFFFF
                rngState: modifiedRuntimes[0].rngState,
                modifierQueue: modifiedRuntimes[0].modifierQueue,
                pendingAimOffsets: modifiedRuntimes[0].pendingAimOffsets
            )
        }
        let modifiedState = withModifiedState(state, wandRuntimes: modifiedRuntimes)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.wandNextSlotIndexOutOfRange(let index, let cap) = error else {
                XCTFail("Expected wandNextSlotIndexOutOfRange, got \(error)")
                return
            }
            // The encoder writes UInt32(Int(UInt32.max)) = 0xFFFFFFFF, decoder reads as UInt32 -> Int = 4294967295
            XCTAssertEqual(index, Int(UInt32.max))
            XCTAssertEqual(cap, capacity)
        }
    }

    func testWandNextSlotIndexExceedsCapacityThrows() throws {
        let state = try makeValidRunSaveState()
        guard !state.wands.isEmpty else {
            throw XCTSkip("No wands in test save")
        }
        let capacity = Int(state.wands[0].capacity)
        var modifiedRuntimes = state.wandRuntimes
        if !modifiedRuntimes.isEmpty {
            modifiedRuntimes[0] = WandController.WandRuntimeState(
                manaCurrent: modifiedRuntimes[0].manaCurrent,
                cooldowns: modifiedRuntimes[0].cooldowns,
                castState: modifiedRuntimes[0].castState,
                nextSlotIndex: capacity + 5,
                rngState: modifiedRuntimes[0].rngState,
                modifierQueue: modifiedRuntimes[0].modifierQueue,
                pendingAimOffsets: modifiedRuntimes[0].pendingAimOffsets
            )
        }
        let modifiedState = withModifiedState(state, wandRuntimes: modifiedRuntimes)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.wandNextSlotIndexOutOfRange(let index, let cap) = error else {
                XCTFail("Expected wandNextSlotIndexOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(index, capacity + 5)
            XCTAssertEqual(cap, Int(state.wands[0].capacity))
        }
    }

    /// `state` with its first wand in `castState` at `nextSlotIndex`.
    private func withFirstWand(_ state: RunSaveState, castState: WandController.CastState,
                               nextSlotIndex: Int) throws -> RunSaveState {
        var runtimes = state.wandRuntimes
        let runtime = try XCTUnwrap(runtimes.first)
        runtimes[0] = WandController.WandRuntimeState(
            manaCurrent: runtime.manaCurrent,
            cooldowns: runtime.cooldowns,
            castState: castState,
            nextSlotIndex: nextSlotIndex,
            rngState: runtime.rngState,
            modifierQueue: runtime.modifierQueue,
            pendingAimOffsets: runtime.pendingAimOffsets
        )
        return withModifiedState(state, wandRuntimes: runtimes)
    }

    /// While the last slot casts and through the recharge after it, the live
    /// controller's next slot is the capacity.
    func testWandNextSlotIndexAtCapacityLoadsWhileCastingAndRecharging() throws {
        let state = try makeValidRunSaveState()
        let capacity = Int(try XCTUnwrap(state.wands.first).capacity)
        let castStates: [WandController.CastState] = [
            .casting(spellIndex: capacity - 1, delayRemaining: 3), .recharging(remaining: 7),
        ]
        for castState in castStates {
            let modified = try withFirstWand(state, castState: castState, nextSlotIndex: capacity)
            let decoded = try codec.decodeRun(try encodeState(modified))
            XCTAssertEqual(decoded.wandRuntimes.first?.castState, castState)
            XCTAssertEqual(decoded.wandRuntimes.first?.nextSlotIndex, capacity, "\(castState)")
            XCTAssertNoThrow(try CaveRun.restore(from: modified), "\(castState)")
        }
    }

    /// An idle wand casts from its next slot, so there the capacity is out of
    /// range; above the capacity every cast state is.
    func testWandNextSlotIndexBeyondItsCastStateIsRefused() throws {
        let state = try makeValidRunSaveState()
        let capacity = Int(try XCTUnwrap(state.wands.first).capacity)
        let refused: [(WandController.CastState, Int)] = [
            (.idle, capacity), (.idle, capacity + 1),
            (.casting(spellIndex: capacity - 1, delayRemaining: 3), capacity + 1),
            (.recharging(remaining: 7), capacity + 1),
        ]
        for (castState, index) in refused {
            let modified = try withFirstWand(state, castState: castState, nextSlotIndex: index)
            let bytes = try encodeState(modified)
            let expected = SaveError.wandNextSlotIndexOutOfRange(index: index, capacity: capacity)
            XCTAssertThrowsError(try codec.decodeRun(bytes), "\(castState) \(index)") { error in
                XCTAssertEqual(error as? SaveError, expected)
            }
            XCTAssertThrowsError(try CaveRun.restore(from: modified), "\(castState) \(index)") { error in
                XCTAssertEqual(error as? SaveError, expected)
            }
        }
    }

    // MARK: - Case 7: Biome hazard size invalid

    func testBiomeHazardSizeZeroThrows() throws {
        let state = try makeValidRunSaveState()
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: 0, y: 0),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: 0, y: 0),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(size, 0)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }

    func testBiomeHazardSizeExcessiveThrows() throws {
        let state = try makeValidRunSaveState()
        let excessive = SimulationGrid.coordinateLimit + 1000
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: excessive, y: excessive),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: excessive, y: excessive),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(size, excessive)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }
    
    func testBiomeHazardSizeNegativeXThrows() throws {
        let state = try makeValidRunSaveState()
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: -1, y: 4),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: -1, y: 4),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            // Reports max of the two dimensions
            XCTAssertEqual(size, -1)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }
    
    func testBiomeHazardSizeNegativeYThrows() throws {
        let state = try makeValidRunSaveState()
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: 4, y: -1),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: 4, y: -1),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            // Reports max of the two dimensions
            XCTAssertEqual(size, -1)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }
    
    // MARK: - World dimension product bound tests
    
    func testWorldDimensionProductExceedsMaxThrows() throws {
        let state = try makeValidRunSaveState()
        // 65536 x 65536 = 4,294,967,296 cells > maxCells (4,194,304)
        let modifiedState = withModifiedState(state, worldHeight: 65536, worldWidth: 65536)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.worldDimensionProductOutOfRange(let product, let max) = error else {
                XCTFail("Expected worldDimensionProductOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(product, 65536 * 65536)
            XCTAssertEqual(max, SaveCodec.maximumChunkCount * SimulationGrid.cellCount)
        }
    }
    
    func testWorldDimensionProductAtMaxSucceeds() throws {
        let state = try makeValidRunSaveState()
        // 1024 chunks * 4096 cells/chunk = 4,194,304 max cells
        // 2048 x 2048 = 4,194,304 (exactly at limit)
        let maxDimension = Int(sqrt(Double(SaveCodec.maximumChunkCount * SimulationGrid.cellCount)))
        let modifiedState = withModifiedState(state, worldHeight: maxDimension, worldWidth: maxDimension)
        let mutatedBytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(mutatedBytes)
        XCTAssertEqual(decoded.worldWidth, maxDimension)
        XCTAssertEqual(decoded.worldHeight, maxDimension)
    }
    
    // MARK: - Wand activeSlotIndex out of range tests
    
    func testWandActiveSlotIndexOutOfRangeThrows() throws {
        let state = try makeValidRunSaveState()
        guard !state.wands.isEmpty else {
            throw XCTSkip("No wands in test save")
        }
        let capacity = Int(state.wands[0].capacity)
        var modifiedWands = state.wands
        modifiedWands[0] = WandSaveState(
            capacity: UInt8(capacity),
            activeSlotIndex: UInt8(capacity + 5), // exceeds capacity
            castDelayTicks: modifiedWands[0].castDelayTicks,
            rechargeTimeTicks: modifiedWands[0].rechargeTimeTicks,
            manaMax: modifiedWands[0].manaMax,
            manaRegenPerTick: modifiedWands[0].manaRegenPerTick,
            spreadDegrees: modifiedWands[0].spreadDegrees,
            slots: modifiedWands[0].slots
        )
        let modifiedState = withModifiedState(state, wands: modifiedWands)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.wandActiveSlotIndexOutOfRange(let index, let cap) = error else {
                XCTFail("Expected wandActiveSlotIndexOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(index, capacity + 5)
            XCTAssertEqual(cap, capacity)
        }
    }
    
    // MARK: - Saved strings that are not UTF-8

    func testBiomeNameThatIsNotUTF8Throws() throws {
        let state = withModifiedState(try makeValidRunSaveState(), biomeName: "utf8-probe-biome")
        try assertNonUTF8Rejected("utf8-probe-biome", in: state, .biomeName)
    }

    func testWandSlotBlueprintIdThatIsNotUTF8Throws() throws {
        let state = try makeValidRunSaveState()
        var wands = state.wands
        let wand = try XCTUnwrap(wands.first)
        var slots = wand.slots
        slots[0] = SpellSaveState(blueprintId: "utf8-probe-spell", cooldownRemaining: 0, modifierApplied: false)
        wands[0] = WandSaveState(
            capacity: wand.capacity,
            activeSlotIndex: wand.activeSlotIndex,
            castDelayTicks: wand.castDelayTicks,
            rechargeTimeTicks: wand.rechargeTimeTicks,
            manaMax: wand.manaMax,
            manaRegenPerTick: wand.manaRegenPerTick,
            spreadDegrees: wand.spreadDegrees,
            slots: slots
        )
        try assertNonUTF8Rejected("utf8-probe-spell", in: withModifiedState(state, wands: wands),
                                  .wandSlotBlueprintId)
    }

    func testWandModifierQueueThatIsNotUTF8Throws() throws {
        let state = try makeValidRunSaveState()
        var runtimes = state.wandRuntimes
        let runtime = try XCTUnwrap(runtimes.first)
        runtimes[0] = WandController.WandRuntimeState(
            manaCurrent: runtime.manaCurrent,
            cooldowns: runtime.cooldowns,
            castState: runtime.castState,
            nextSlotIndex: runtime.nextSlotIndex,
            rngState: runtime.rngState,
            modifierQueue: ["utf8-probe-modifier"],
            pendingAimOffsets: runtime.pendingAimOffsets
        )
        try assertNonUTF8Rejected("utf8-probe-modifier", in: withModifiedState(state, wandRuntimes: runtimes),
                                  .wandModifierQueue)
    }

    func testCreatureKindThatIsNotUTF8Throws() throws {
        let (state, creature) = try makeOneCreatureState()
        try assertNonUTF8Rejected(creature.kind.rawValue, in: state, .creatureKind)
    }

    func testCreatureStateThatIsNotUTF8Throws() throws {
        let (state, creature) = try makeOneCreatureState()
        try assertNonUTF8Rejected(creature.state.rawValue, in: state, .creatureStatus)
    }

    func testBiomeHazardKindThatIsNotUTF8Throws() throws {
        let hazard = BiomeHazardSaveState(
            id: 1,
            kind: .fallingIce,
            position: CellPosition(x: 0, y: 0),
            size: CellPosition(x: 1, y: 1),
            fallSpeed: 1,
            landed: false,
            stepAccumulator: 0,
            damage: 10
        )
        let state = withModifiedState(try makeValidRunSaveState(), biomeHazards: [hazard])
        try assertNonUTF8Rejected("fallingIce", in: state, .biomeHazardKind)
    }

    // MARK: - Case 8: Empty chunk allocation (chunkCount > remainingPayloadBytes / 8)

    func testChunkCountExceedsPayloadThrows() throws {
        let codec = SaveCodec()
        let encoder = SaveCodec.Encoder()

        // Magic "NRSV" = 0x4E, 0x52, 0x53, 0x56 (little-endian UInt32 = 0x5653524E)
        encoder.writeU32(0x5653524E)
        encoder.writeU16(SaveCodec.runFormatVersion)
        encoder.writeU16(0) // flags
        encoder.writeU16(SaveCodec.rulesVersion)
        encoder.writeU16(SaveCodec.digestVersion)
        encoder.writeU32(0) // payload size (placeholder)
        encoder.writeU64(0) // digest

        encoder.writeU64(0xDEADBEEF) // seed
        encoder.writeU64(100) // tick
        encoder.writeU64(0xCAFEBABE) // randomState

        // Character data (required by decodeRun)
        encoder.writeI32(0) // charX
        encoder.writeI32(0) // charY
        encoder.writeU8(1) // grounded = true
        encoder.writeI32(0) // verticalVelocity
        encoder.writeI32(0) // verticalRemainder
        encoder.writeI32(0) // lastLandingImpactVelocity
        encoder.writeU8(0) // fallStartY absent (grounded)
        encoder.writeI32(0) // fallStartY value

        let hugeChunkCount: UInt32 = 100
        encoder.writeU32(hugeChunkCount)

        // Write only 10 chunks worth of data (12 bytes each = 120 bytes)
        // Then write 0 commands (4 bytes)
        // Total remaining payload after chunkCount = 124 bytes
        // But we declared 100 chunks, needing at least 100 * 8 = 800 bytes
        // This should trigger excessiveEmptyChunks
        for i in 0..<10 {
            encoder.writeI32(Int32(i))
            encoder.writeI32(0)
            encoder.writeU32(0)
        }

        encoder.writeU32(0) // Commands (groupCount = 0)

        // Stop here - don't write gameplay section
        // This makes remaining payload bytes = 10*12 + 4 = 124 < 800

        var bytes = encoder.bytes + [UInt8](repeating: 0, count: SaveChecksum.byteCount)
        let payloadSize = UInt32(bytes.count - SaveCodec.headerByteCount)
        let payloadSizeData = withUnsafeBytes(of: payloadSize.littleEndian) { Array($0) }
        bytes.replaceSubrange(12..<16, with: payloadSizeData)

        let payload = bytes[SaveCodec.headerByteCount..<(bytes.count - SaveChecksum.byteCount)]
        let digest = payload.reduce(UInt64(0xcbf29ce484222325)) { hash, byte in
            (hash ^ UInt64(byte)) &* 0x100000001b3
        }
        let digestData = withUnsafeBytes(of: digest.littleEndian) { Array($0) }
        bytes.replaceSubrange(16..<24, with: digestData)
        SaveChecksum.seal(&bytes)

        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case SaveError.excessiveEmptyChunks(let declared, let payloadBytes) = error else {
                XCTFail("Expected excessiveEmptyChunks, got \(error)")
                return
            }
            XCTAssertEqual(declared, Int(hugeChunkCount))
            XCTAssertLessThan(payloadBytes, Int(hugeChunkCount) * 8)
        }
    }

    // MARK: - Legitimate saves still load

    func testValidSaveLoads() throws {
        let state = try makeValidRunSaveState()
        let bytes = try encodeState(state)

        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.seed, state.seed)
        XCTAssertEqual(decoded.tick, state.tick)
        XCTAssertEqual(decoded.level, state.level)
        XCTAssertEqual(decoded.worldHeight, state.worldHeight)
        XCTAssertEqual(decoded.wands.count, state.wands.count)
    }

    func testValidSaveAtLimitValues() throws {
        let state = try makeValidRunSaveState()

        // Test max world height with compatible world width (1 chunk = 64 cells)
        // to stay within the chunk budget (maxWorldHeight * maxWorldWidth <= 4.2M cells)
        let maxWorldHeight = RunSaveState.ValidationBounds.maxWorldHeight
        let compatibleWorldWidth = SimulationGrid.chunkSize // 64 = 1 chunk
        let modifiedState = withModifiedState(state, worldHeight: maxWorldHeight, worldWidth: compatibleWorldWidth)
        let bytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.worldHeight, maxWorldHeight)
        XCTAssertEqual(decoded.worldWidth, compatibleWorldWidth)
    }

    // MARK: - Round-trip: decode→re-encode gives identical bytes

    func testRoundTripProducesIdenticalBytes() throws {
        let state = try makeValidRunSaveState()
        let bytes1 = try encodeState(state)
        let decoded = try codec.decodeRun(bytes1)
        let bytes2 = try encodeState(decoded)
        XCTAssertEqual(bytes1, bytes2, "Decode→re-encode must produce identical bytes")
    }

    // MARK: - Seeded mutation sweep (500+ corruptions, no traps)

    func testMutationSweepNeverTraps() throws {
        let state = try makeValidRunSaveState()
        let validBytes = try encodeState(state)
        let sweepSeed: UInt64 = 0xC0FFEE_C0FFEE
        var rng = SplitMix64(seed: sweepSeed)

        for i in 0..<600 {
            var mutated = validBytes
            let byteIndex = SaveCodec.headerByteCount + Int(rng.next() % UInt64(max(1, mutated.count - SaveCodec.headerByteCount)))
            let newValue = UInt8(rng.next() % 256)
            mutated[byteIndex] = newValue
            SaveChecksum.seal(&mutated)

            do {
                _ = try codec.decodeRun(mutated)
            } catch let error as SaveError {
                // Expected - valid SaveError thrown (catches all cases including
                // worldWidthOutOfRange, flaskTotalCountOutOfRange, wandActiveSlotIndexOutOfRange,
                // worldDimensionProductOutOfRange)
                _ = error
            } catch {
                XCTFail("Iteration \(i): Unexpected error type: \(error)")
            }
        }
    }
}

// MARK: - Additional tests for PO rejection fixes

extension SaveDecodeHardeningTests {
    
    // MARK: - CaveRun.restore validation tests for all 8 cases
    
    func testCaveRunRestoreRejectsWandCountZero() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, wands: [], wandRuntimes: [])
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.wandCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected wandCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(count, 0)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minWandCount)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxWandCount)
        }
    }
    
    func testCaveRunRestoreRejectsLevelNegative() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, level: -1)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.levelOutOfRange(let level, let min) = error else {
                XCTFail("Expected levelOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(level, -1)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minLevel)
        }
    }
    
    func testCaveRunRestoreRejectsWorldHeightZero() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, worldHeight: 0)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.worldHeightOutOfRange(let height, let min, let max) = error else {
                XCTFail("Expected worldHeightOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(height, 0)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minWorldHeight)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxWorldHeight)
        }
    }
    
    func testCaveRunRestoreRejectsDuplicateCreatureIds() throws {
        let state = try makeValidRunSaveState()
        let existing = state.wormExcavations
        let duplicate = existing + [
            WormExcavationEntry(creatureId: 42, count: 5),
            WormExcavationEntry(creatureId: 42, count: 3)
        ]
        let modifiedState = withModifiedState(state, wormExcavations: duplicate)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.duplicateCreatureIds(let ids) = error else {
                XCTFail("Expected duplicateCreatureIds, got \(error)")
                return
            }
            XCTAssertTrue(ids.contains(42))
        }
    }

    /// Two creatures with one id would crash the chase path search, so decode
    /// and restore both refuse them.
    func testRepeatedCreatureIdIsRejected() throws {
        let state = try makeValidRunSaveState()
        let first = try XCTUnwrap(state.creatures.first, "the generated run has creatures")
        let repeated = withModifiedState(state, creatures: state.creatures + [first])
        let loads: [(String, () throws -> Void)] = [
            ("decode", { _ = try self.codec.decodeRun(try self.encodeState(repeated)) }),
            ("restore", { _ = try CaveRun.restore(from: repeated) }),
        ]
        for (path, load) in loads {
            XCTAssertThrowsError(try load(), path) { error in
                XCTAssertEqual(error as? SaveError, .duplicateCreatureIds(ids: [first.id]), path)
            }
        }
    }

    /// An id the allocator has yet to hand out would come back on a later
    /// spawn or split.
    func testCreatureIdNotBelowNextCreatureIdIsRejected() throws {
        let state = try makeValidRunSaveState()
        let highest = try XCTUnwrap(state.creatures.map(\.id).max(), "the generated run has creatures")
        XCTAssertGreaterThan(state.nextCreatureId, highest, "a live run's allocator is past every id")
        let reused = withModifiedState(state, nextCreatureId: highest)
        let loads: [(String, () throws -> Void)] = [
            ("decode", { _ = try self.codec.decodeRun(try self.encodeState(reused)) }),
            ("restore", { _ = try CaveRun.restore(from: reused) }),
        ]
        for (path, load) in loads {
            XCTAssertThrowsError(try load(), path) { error in
                XCTAssertEqual(error as? SaveError, .invalidGameplayField(.nextCreatureId), path)
            }
        }
        XCTAssertNoThrow(try CaveRun.restore(from: withModifiedState(state, nextCreatureId: highest + 1)))
    }

    /// Decode and restore paths for one state, as named closures.
    private func creatureIdLoads(_ state: RunSaveState) -> [(String, () throws -> Void)] {
        return [
            ("decode", { _ = try self.codec.decodeRun(try self.encodeState(state)) }),
            ("restore", { _ = try CaveRun.restore(from: state) }),
        ]
    }

    /// A saved `nextCreatureId` within `creatureIdHeadroom` of `UInt64.max`
    /// could wrap the allocator on a later spawn or split into ids already in
    /// use, so decode and restore both refuse it (encode does not validate ids,
    /// so the bytes exist and decode throws).
    func testNextCreatureIdThatCouldWrapIsRejected() throws {
        let state = try makeValidRunSaveState()
        let limit = UInt64.max - RunSaveState.creatureIdHeadroom
        for value in [UInt64.max, UInt64.max - 1, limit + 1] {
            let wrapping = withModifiedState(state, nextCreatureId: value)
            for (path, load) in creatureIdLoads(wrapping) {
                XCTAssertThrowsError(try load(), "nextCreatureId \(value) via \(path)") { error in
                    XCTAssertEqual(
                        error as? SaveError,
                        .invalidGameplayField(.nextCreatureId),
                        "nextCreatureId \(value) via \(path)"
                    )
                }
            }
        }
    }

    /// The largest `nextCreatureId` the validator accepts still loads and
    /// round-trips, and an ordinary save is untouched by the headroom check.
    func testNextCreatureIdAtWrapHeadroomLimitLoads() throws {
        let state = try makeValidRunSaveState()
        let limit = UInt64.max - RunSaveState.creatureIdHeadroom
        let atLimit = withModifiedState(state, nextCreatureId: limit)
        let decoded = try codec.decodeRun(try encodeState(atLimit))
        XCTAssertEqual(decoded.nextCreatureId, limit)
        XCTAssertNoThrow(try CaveRun.restore(from: atLimit))
        XCTAssertNoThrow(try codec.decodeRun(try encodeState(state)))
        XCTAssertNoThrow(try CaveRun.restore(from: state))
    }

    /// The headroom check is the last one: a duplicate id still reports
    /// `duplicateCreatureIds` first, and it applies with no creatures at all.
    func testCreatureIdWrapCheckOrderAndEmptyList() throws {
        let limit = UInt64.max - RunSaveState.creatureIdHeadroom
        XCTAssertThrowsError(try RunSaveState.validateCreatureIds([], nextCreatureId: .max)) { error in
            XCTAssertEqual(error as? SaveError, .invalidGameplayField(.nextCreatureId))
        }
        XCTAssertThrowsError(try RunSaveState.validateCreatureIds([7, 7], nextCreatureId: .max)) { error in
            XCTAssertEqual(error as? SaveError, .duplicateCreatureIds(ids: [7]))
        }
        XCTAssertNoThrow(try RunSaveState.validateCreatureIds([], nextCreatureId: limit))
    }

    func testCaveRunRestoreRejectsFlaskTotalCountExceedsCapacity() throws {
        let state = try makeValidRunSaveState()
        let excessiveFlasks = Array(repeating: FlaskContentEntry(material: .water, count: 1), count: 20)
        let modifiedState = withModifiedState(state, flaskContents: excessiveFlasks)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.flaskTotalCountOutOfRange(let total, let capacity) = error else {
                XCTFail("Expected flaskTotalCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(total, 20)
            XCTAssertEqual(capacity, Flask.defaultCapacity)
        }
    }
    
    func testCaveRunRestoreRejectsFlaskEntryCountOutOfRange() throws {
        let state = try makeValidRunSaveState()
        var modifiedContents = state.flaskContents
        if !modifiedContents.isEmpty {
            let first = modifiedContents[0]
            modifiedContents[0] = FlaskContentEntry(material: first.material, count: Flask.defaultCapacity + 100)
        } else {
            modifiedContents = [FlaskContentEntry(material: .water, count: Flask.defaultCapacity + 100)]
        }
        let modifiedState = withModifiedState(state, flaskContents: modifiedContents)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.flaskEntryCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected flaskEntryCountOutOfRange, got \(error)")
                return
            }
            XCTAssertGreaterThan(count, Flask.defaultCapacity)
            XCTAssertEqual(min, 0)
            XCTAssertEqual(max, Flask.defaultCapacity)
        }
    }
    
    func testCaveRunRestoreRejectsWandNextSlotIndexOutOfRange() throws {
        let state = try makeValidRunSaveState()
        guard !state.wands.isEmpty else {
            throw XCTSkip("No wands in test save")
        }
        let capacity = Int(state.wands[0].capacity)
        var modifiedRuntimes = state.wandRuntimes
        if !modifiedRuntimes.isEmpty {
            modifiedRuntimes[0] = WandController.WandRuntimeState(
                manaCurrent: modifiedRuntimes[0].manaCurrent,
                cooldowns: modifiedRuntimes[0].cooldowns,
                castState: modifiedRuntimes[0].castState,
                nextSlotIndex: capacity + 5,
                rngState: modifiedRuntimes[0].rngState,
                modifierQueue: modifiedRuntimes[0].modifierQueue,
                pendingAimOffsets: modifiedRuntimes[0].pendingAimOffsets
            )
        }
        let modifiedState = withModifiedState(state, wandRuntimes: modifiedRuntimes)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.wandNextSlotIndexOutOfRange(let index, let cap) = error else {
                XCTFail("Expected wandNextSlotIndexOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(index, capacity + 5)
            XCTAssertEqual(cap, capacity)
        }
    }
    
    func testCaveRunRestoreRejectsBiomeHazardSizeOutOfRange() throws {
        let state = try makeValidRunSaveState()
        let excessive = SimulationGrid.coordinateLimit + 1000
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: excessive, y: excessive),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: excessive, y: excessive),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(size, excessive)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }
    
    func testCaveRunRestoreRejectsBiomeHazardSizeNegativeX() throws {
        let state = try makeValidRunSaveState()
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: -1, y: 4),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: -1, y: 4),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            // Reports max of the two dimensions
            XCTAssertEqual(size, 4)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }
    
    func testCaveRunRestoreRejectsBiomeHazardSizeNegativeY() throws {
        let state = try makeValidRunSaveState()
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 0, y: 0),
                size: CellPosition(x: 4, y: -1),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: 4, y: -1),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.biomeHazardSizeOutOfRange(let size, let min, let max) = error else {
                XCTFail("Expected biomeHazardSizeOutOfRange, got \(error)")
                return
            }
            // Reports max of the two dimensions
            XCTAssertEqual(size, 4)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minHazardSize)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxHazardSize)
        }
    }
    
    func testCaveRunRestoreRejectsWorldDimensionProductExceedsMax() throws {
        let state = try makeValidRunSaveState()
        // 65536 x 65536 = 4,294,967,296 cells > maxCells (4,194,304)
        let modifiedState = withModifiedState(state, worldHeight: 65536, worldWidth: 65536)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.worldDimensionProductOutOfRange(let product, let max) = error else {
                XCTFail("Expected worldDimensionProductOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(product, 65536 * 65536)
            XCTAssertEqual(max, SaveCodec.maximumChunkCount * SimulationGrid.cellCount)
        }
    }
    
    func testCaveRunRestoreRejectsWandActiveSlotIndexOutOfRange() throws {
        let state = try makeValidRunSaveState()
        guard !state.wands.isEmpty else {
            throw XCTSkip("No wands in test save")
        }
        let capacity = Int(state.wands[0].capacity)
        var modifiedWands = state.wands
        modifiedWands[0] = WandSaveState(
            capacity: UInt8(capacity),
            activeSlotIndex: UInt8(capacity + 5), // exceeds capacity
            castDelayTicks: modifiedWands[0].castDelayTicks,
            rechargeTimeTicks: modifiedWands[0].rechargeTimeTicks,
            manaMax: modifiedWands[0].manaMax,
            manaRegenPerTick: modifiedWands[0].manaRegenPerTick,
            spreadDegrees: modifiedWands[0].spreadDegrees,
            slots: modifiedWands[0].slots
        )
        let modifiedState = withModifiedState(state, wands: modifiedWands)
        XCTAssertThrowsError(try CaveRun.restore(from: modifiedState)) { error in
            guard case SaveError.wandActiveSlotIndexOutOfRange(let index, let cap) = error else {
                XCTFail("Expected wandActiveSlotIndexOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(index, capacity + 5)
            XCTAssertEqual(cap, capacity)
        }
    }
    
    // MARK: - Flask capacity out-of-bounds tests
    
    func testFlaskCapacityNegativeThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, flaskCapacity: -1)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.flaskCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected flaskCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(count, -1)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minFlaskCount)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxFlaskCount)
        }
    }
    
    func testFlaskCapacityExceedsMaxThrows() throws {
        let state = try makeValidRunSaveState()
        let modifiedState = withModifiedState(state, flaskCapacity: RunSaveState.ValidationBounds.maxFlaskCount + 10)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.flaskCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected flaskCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(count, RunSaveState.ValidationBounds.maxFlaskCount + 10)
            XCTAssertEqual(min, RunSaveState.ValidationBounds.minFlaskCount)
            XCTAssertEqual(max, RunSaveState.ValidationBounds.maxFlaskCount)
        }
    }
    
    // MARK: - Per-entry flask count = Int32.max test
    
    func testFlaskEntryCountInt32MaxThrows() throws {
        let state = try makeValidRunSaveState()
        var modifiedContents = state.flaskContents
        if !modifiedContents.isEmpty {
            let first = modifiedContents[0]
            modifiedContents[0] = FlaskContentEntry(material: first.material, count: Int(Int32.max))
        } else {
            modifiedContents = [FlaskContentEntry(material: .water, count: Int(Int32.max))]
        }
        let modifiedState = withModifiedState(state, flaskContents: modifiedContents)
        let mutatedBytes = try encodeState(modifiedState)
        XCTAssertThrowsError(try codec.decodeRun(mutatedBytes)) { error in
            guard case SaveError.flaskEntryCountOutOfRange(let count, let min, let max) = error else {
                XCTFail("Expected flaskEntryCountOutOfRange, got \(error)")
                return
            }
            XCTAssertEqual(count, Int(Int32.max))
            XCTAssertEqual(min, 0)
            XCTAssertEqual(max, Flask.defaultCapacity)
        }
    }
    
    // MARK: - Biome hazard size = maxHazardSize (64) one-tick advance test
    
    func testBiomeHazardSizeMaxAdvancesOneTick() throws {
        let state = try makeValidRunSaveState()
        let maxHazardSize = RunSaveState.ValidationBounds.maxHazardSize
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 100, y: 100),
                size: CellPosition(x: maxHazardSize, y: maxHazardSize),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: CellPosition(x: 100, y: 100),
                size: CellPosition(x: maxHazardSize, y: maxHazardSize),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        let bytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(bytes)
        var run = try CaveRun.restore(from: decoded)
        // Advance one tick with no input
        try run.advance(horizontal: 0, jump: false)
        // If we reach here without hanging, the hazard size is acceptable
        XCTAssertEqual(run.currentTick, state.tick + 1)
    }
    
    // MARK: - World height sweep test: levels 1…8 × heights 0…3
    
    func testWorldHeightSweepLevels1To8Heights0To3() throws {
        let bounds = RunSaveState.ValidationBounds.self
        for level in 1...8 {
            for height in 0...3 {
                let state = try makeValidRunSaveState()
                let modifiedState = withModifiedState(state, level: level, worldHeight: height)
                let bytes = try encodeState(modifiedState)
                do {
                    let _ = try codec.decodeRun(bytes)
                    // If decode succeeds, the height must be >= minWorldHeight
                    XCTAssertGreaterThanOrEqual(height, bounds.minWorldHeight,
                        "Level \(level) height \(height) should have been rejected")
                } catch SaveError.worldHeightOutOfRange(let h, let min, _) {
                    // Expected for heights < minWorldHeight
                    XCTAssertEqual(h, height)
                    XCTAssertEqual(min, bounds.minWorldHeight)
                }
            }
        }
    }
    
    // MARK: - Limit-value tests (max level, max wand count, max flask, max hazard size)
    
    func testValidSaveAtMaxLevel() throws {
        let state = try makeValidRunSaveState()
        // Level is not bounded by a max in ValidationBounds, but should load if biome config supports it
        // Test with a reasonable max level that the game can generate
        let maxTestLevel = 8 // CaveBiomeRoster has 8 specs
        let modifiedState = withModifiedState(state, level: maxTestLevel)
        let bytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.level, maxTestLevel)
    }
    
    func testValidSaveAtMaxWandCount() throws {
        let state = try makeValidRunSaveState()
        let maxWands = RunSaveState.ValidationBounds.maxWandCount
        guard state.wands.count >= 1 else { throw XCTSkip("Need at least 1 wand") }
        let templateWand = state.wands[0]
        let templateRuntime = state.wandRuntimes.first ?? WandController.WandRuntimeState(
            manaCurrent: 0,
            cooldowns: Array(repeating: 0, count: Int(templateWand.capacity)),
            castState: .idle,
            nextSlotIndex: 0,
            rngState: 0,
            modifierQueue: [],
            pendingAimOffsets: []
        )
        let manyWands = Array(repeating: templateWand, count: maxWands)
        let manyRuntimes = Array(repeating: templateRuntime, count: maxWands)
        let modifiedState = withModifiedState(state, wands: manyWands, wandRuntimes: manyRuntimes)
        let bytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.wands.count, maxWands)
    }
    
    func testValidSaveAtMaxFlaskCapacity() throws {
        let state = try makeValidRunSaveState()
        let maxFlask = RunSaveState.ValidationBounds.maxFlaskCount
        let modifiedState = withModifiedState(state, flaskCapacity: maxFlask)
        let bytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.flaskCapacity, maxFlask)
    }
    
    func testValidSaveAtMaxHazardSize() throws {
        let state = try makeValidRunSaveState()
        let maxHazardSize = RunSaveState.ValidationBounds.maxHazardSize
        var modifiedHazards = state.biomeHazards
        if modifiedHazards.isEmpty {
            modifiedHazards = [BiomeHazardSaveState(
                id: 1,
                kind: .fallingIce,
                position: CellPosition(x: 100, y: 100),
                size: CellPosition(x: maxHazardSize, y: maxHazardSize),
                fallSpeed: 1,
                landed: false,
                stepAccumulator: 0,
                damage: 10
            )]
        } else {
            let first = modifiedHazards[0]
            modifiedHazards[0] = BiomeHazardSaveState(
                id: first.id,
                kind: first.kind,
                position: first.position,
                size: CellPosition(x: maxHazardSize, y: maxHazardSize),
                fallSpeed: first.fallSpeed,
                landed: first.landed,
                stepAccumulator: first.stepAccumulator,
                damage: first.damage
            )
        }
        let modifiedState = withModifiedState(state, biomeHazards: modifiedHazards)
        let bytes = try encodeState(modifiedState)
        let decoded = try codec.decodeRun(bytes)
        let hazardSize = max(decoded.biomeHazards[0].size.x, decoded.biomeHazards[0].size.y)
        XCTAssertEqual(hazardSize, maxHazardSize)
    }
    
    // MARK: - Current format round-trip test (distinct from identical-bytes test)
    
    func testCurrentFormatRoundTrip() throws {
        // Verify that a valid save can be decoded and re-encoded without data loss.
        // This is distinct from testRoundTripProducesIdenticalBytes which checks
        // exact byte-for-byte identity; this test checks semantic equivalence.
        let state = try makeValidRunSaveState()
        let bytes = try codec.encodeRun(state)
        
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.seed, state.seed)
        XCTAssertEqual(decoded.tick, state.tick)
        XCTAssertEqual(decoded.level, state.level)
        XCTAssertEqual(decoded.worldWidth, state.worldWidth)
        XCTAssertEqual(decoded.worldHeight, state.worldHeight)
    }
    
    // MARK: - Extended mutation sweep with truncations and restore + 10 ticks
    
    func testExtendedMutationSweepWithTruncationsAndRestore() throws {
        let state = try makeValidRunSaveState()
        let validBytes = try encodeState(state)
        let sweepSeed: UInt64 = 0xC0FFEE_C0FFEE
        var rng = SplitMix64(seed: sweepSeed)
        
        // Cap iterations to fit 2-minute budget: 200 byte flips + 100 truncations + 50 restore+10-tick tests
        let totalIterations = 350
        
        for i in 0..<totalIterations {
            var mutated = validBytes
            
            if i < 200 {
                // Byte flip mutations
                let byteIndex = SaveCodec.headerByteCount + Int(rng.next() % UInt64(max(1, mutated.count - SaveCodec.headerByteCount)))
                let newValue = UInt8(rng.next() % 256)
                mutated[byteIndex] = newValue
                SaveChecksum.seal(&mutated)
            } else if i < 300 {
                // Truncation mutations: remove random suffix
                let keepCount = SaveCodec.headerByteCount + Int(rng.next() % UInt64(max(1, mutated.count - SaveCodec.headerByteCount)))
                if keepCount < mutated.count {
                    mutated = Array(mutated[0..<keepCount])
                }
            } else {
                // Digest-valid corruptions: flip bytes in run-data section only
                // (This is harder to target precisely; use byte flip in payload area)
                let byteIndex = SaveCodec.headerByteCount + Int(rng.next() % UInt64(max(1, mutated.count - SaveCodec.headerByteCount)))
                let newValue = UInt8(rng.next() % 256)
                mutated[byteIndex] = newValue
                SaveChecksum.seal(&mutated)
            }
            
            do {
                let decoded = try codec.decodeRun(mutated)
                
                // For the last 50 iterations (digest-valid corruptions), also test restore + 10 ticks
                if i >= 300 {
                    var run = try CaveRun.restore(from: decoded)
                    
                    // Build WandController instances as the worker's load path does
                    // Use decoded.wandRuntimes (not state.wandRuntimes which is the original)
                    var wandControllers: [WandController] = []
                    for (wandIndex, wand) in run.wands.enumerated() {
                        let runtimeState = wandIndex < decoded.wandRuntimes.count ? decoded.wandRuntimes[wandIndex] : WandController.WandRuntimeState(
                            manaCurrent: 0,
                            cooldowns: Array(repeating: 0, count: Int(wand.capacity)),
                            castState: .idle,
                            nextSlotIndex: 0,
                            rngState: 0,
                            modifierQueue: [],
                            pendingAimOffsets: []
                        )
                        var controller = WandController(wand: wand, manaPool: ManaPool(), seed: decoded.seed, wandIndex: wandIndex)
                        controller.restoreRuntimeState(runtimeState)
                        wandControllers.append(controller)
                    }
                    
                    // Advance 10 ticks with casting using WandController
                    for _ in 0..<10 {
                        // Try casting with first wand if it has mana
                        if var firstController = wandControllers.first {
                            _ = firstController.tryStartCast()
                        }
                        try run.advance(horizontal: 0, jump: false)
                    }
                }
            } catch let error as SaveError {
                // Expected - valid SaveError thrown (catches all cases including
                // worldWidthOutOfRange, wandActiveSlotIndexOutOfRange, worldDimensionProductOutOfRange)
                _ = error
            } catch {
                XCTFail("Iteration \(i): Unexpected error type: \(error)")
            }
        }
    }
}

/// Creates a modified state by copying all fields from the original and changing some.
func withModifiedState(
    _ state: RunSaveState,
    wands: [WandSaveState]? = nil,
    wandRuntimes: [WandController.WandRuntimeState]? = nil,
    level: Int? = nil,
    worldHeight: Int? = nil,
    worldWidth: Int? = nil,
    wormExcavations: [WormExcavationEntry]? = nil,
    flaskContents: [FlaskContentEntry]? = nil,
    biomeHazards: [BiomeHazardSaveState]? = nil,
    flaskCapacity: Int? = nil,
    healthThousandths: UInt32? = nil,
    pickups: [PickupEntity]? = nil,
    nextPickupId: UInt64? = nil,
    creatures: [CreatureSaveState]? = nil,
    nextCreatureId: UInt64? = nil,
    modifiers: RunModifiers? = nil,
    biomeName: String? = nil,
    fallLimit: Int? = nil,
    sanctuary: SanctuarySaveState? = nil,
    clearSanctuary: Bool = false,
    activePerks: [PerkType]? = nil,
    boss: BossSaveState? = nil,
    clearBoss: Bool = false,
    carriedParts: [WandPart.SaveState]? = nil
) -> RunSaveState {
    return RunSaveState(
        seed: state.seed,
        tick: state.tick,
        randomState: state.randomState,
        storedDigest: state.storedDigest,
        chunks: state.chunks,
        commands: state.commands,
        chunkFlows: state.chunkFlows,
        characterPosition: state.characterPosition,
        characterGrounded: state.characterGrounded,
        characterVerticalVelocity: state.characterVerticalVelocity,
        characterVerticalRemainder: state.characterVerticalRemainder,
        characterLastLandingImpactVelocity: state.characterLastLandingImpactVelocity,
        characterFallStartY: state.characterFallStartY,
        healthThousandths: healthThousandths ?? state.healthThousandths,
        runGold: state.runGold,
        runKills: state.runKills,
        level: level ?? state.level,
        biomeName: biomeName ?? state.biomeName,
        outcome: state.outcome,
        causeOfDeath: state.causeOfDeath,
        lastDamageCause: state.lastDamageCause,
        playerStatuses: state.playerStatuses,
        runStartTick: state.runStartTick,
        fallLimit: fallLimit ?? state.fallLimit,
        nextCreatureId: nextCreatureId ?? state.nextCreatureId,
        maxGlobalExcavations: state.maxGlobalExcavations,
        globalExcavatedCells: state.globalExcavatedCells,
        wormExcavations: wormExcavations ?? state.wormExcavations,
        activePerks: activePerks ?? state.activePerks,
        flaskCapacity: flaskCapacity ?? state.flaskCapacity,
        flaskContents: flaskContents ?? state.flaskContents,
        wands: wands ?? state.wands,
        wandRuntimes: wandRuntimes ?? state.wandRuntimes,
        worldWidth: worldWidth ?? state.worldWidth,
        worldHeight: worldHeight ?? state.worldHeight,
        worldSpawn: state.worldSpawn,
        worldExtentsMinX: state.worldExtentsMinX,
        worldExtentsMinY: state.worldExtentsMinY,
        worldExtentsMaxX: state.worldExtentsMaxX,
        worldExtentsMaxY: state.worldExtentsMaxY,
        creatures: creatures ?? state.creatures,
        biomeHazards: biomeHazards ?? state.biomeHazards,
        nextHazardId: state.nextHazardId,
        modifiers: modifiers ?? state.modifiers,
        pickups: pickups ?? state.pickups,
        nextPickupId: nextPickupId ?? state.nextPickupId,
        sanctuary: clearSanctuary ? nil : sanctuary ?? state.sanctuary,
        debris: state.debris,
        boss: clearBoss ? nil : boss ?? state.boss,
        carriedParts: carriedParts ?? state.carriedParts
    )
}
