import XCTest
@testable import SimulationCore

/// Corrupts single fields of a valid run save and confirms every documented
/// rejection. Edits behind the header are sealed again (`editingRunContent`), so
/// decoding reaches the check the edit targets.
final class SaveFormatValidationTests: XCTestCase {
    private let codec = SaveCodec()
    private let limit = Simulation.coordinateBounds.upperBound
    private let headerByteCount = SaveCodec.headerByteCount

    // MARK: Header

    func testHeaderChecks() throws {
        let bytes = try encode()
        assertThrows([UInt8]("NRST".utf8) + bytes.dropFirst(4), .badMagic)
        for version: UInt16 in [0, 2, .max] {
            assertThrows(replaced16(version, at: 4, in: bytes), .unknownFormatVersion(version))
        }
        for version: UInt16 in [8, 9] {
            assertThrows(replaced16(version, at: 8, in: bytes), .unsupportedRulesVersion(version))
        }
        for version: UInt16 in [10, 12, 20, 21, 22, 23] {
            assertThrows(replaced16(version, at: 10, in: bytes), .unsupportedDigestVersion(version))
        }
        // 0x80 is the lowest bit no flag uses.
        for flags: UInt16 in [0x80, .max] {
            assertThrows(replaced16(flags, at: 6, in: bytes), .unsupportedFlags(flags))
        }
    }

    func testHeaderTruncatedAtEveryLengthBelowTwentyFour() throws {
        let full = try encode()
        XCTAssertEqual(headerByteCount, 24)
        for length in 0..<headerByteCount {
            assertThrows(Array(full.prefix(length)),
                         .truncatedInput(neededBytes: headerByteCount, availableBytes: length))
        }
    }

    func testPayloadSizeChecks() throws {
        let bytes = try encode()
        let payloadCount = bytes.count - headerByteCount
        for declared in [payloadCount - 1, payloadCount + 1, SaveCodec.maximumPayloadBytes + 1] {
            assertThrows(replaced32(declared, at: 12, in: bytes),
                         .payloadSizeMismatch(declaredBytes: declared, actualBytes: payloadCount))
        }
        assertThrows(bytes + [0],
                     .payloadSizeMismatch(declaredBytes: payloadCount, actualBytes: payloadCount + 1))

        // Over the maximum with a matching declared size.
        let oversized = SaveCodec.maximumPayloadBytes + 1
        let padding = [UInt8](repeating: 0, count: oversized - payloadCount)
        assertThrows(replaced32(oversized, at: 12, in: bytes) + padding,
                     .oversizedPayload(declaredBytes: oversized, limitBytes: SaveCodec.maximumPayloadBytes))
    }

    // MARK: World and chunks

    func testWorldHeaderTruncationAndChunkCountMismatch() throws {
        let bytes = try encode()
        let payloadCount = bytes.count - headerByteCount

        // A plain cut contradicts the declared payload size.
        for cut in headerByteCount..<bytes.count {
            assertThrows(Array(bytes.prefix(cut)),
                         .payloadSizeMismatch(declaredBytes: payloadCount, actualBytes: cut - headerByteCount))
        }

        // A sealed payload that ends inside the world header or the character.
        for cut in [headerByteCount, Layout.characterX, Layout.chunkCount] {
            assertTruncated(editingRunContent(bytes) { $0.removeSubrange(cut...) }, contentEnd: cut)
        }

        // A sealed payload that ends inside the chunk table: in the first chunk's
        // cells, and between the two declared chunks.
        for cut in [Layout.secondCell, Layout.secondChunk, Layout.secondChunk + 4] {
            assertTruncated(editingRunContent(bytes) { $0.removeSubrange(cut...) }, contentEnd: cut)
        }

        // More chunks declared than the payload could hold even if all were empty.
        let declared = SaveCodec.maximumChunkCount
        let remaining = runContent(bytes).count - Layout.firstChunk
        XCTAssertLessThan(remaining, declared * RunSaveState.ValidationBounds.minChunkEncodingBytes)
        assertThrows(editing(bytes) { $0.write32(declared, at: Layout.chunkCount) },
                     .excessiveEmptyChunks(declared: declared, payloadBytes: remaining))
    }

    func testChunkTableValidation() throws {
        let bytes = try encode()

        assertThrows(editing(bytes) { $0.write32(SaveCodec.maximumChunkCount + 1, at: Layout.chunkCount) },
                     .oversizedCount(field: .chunks, declared: SaveCodec.maximumChunkCount + 1,
                                     limit: SaveCodec.maximumChunkCount))

        // A duplicate breaks the canonical order, which is checked first.
        assertThrows(editing(bytes) { $0.writePosition(firstChunk.x, firstChunk.y, at: Layout.secondChunk) },
                     .nonCanonicalChunkOrder(firstChunk))

        // The two chunks swapped.
        assertThrows(editing(bytes) {
            $0.writePosition(secondChunk.x, secondChunk.y, at: Layout.firstChunk)
            $0.writePosition(firstChunk.x, firstChunk.y, at: Layout.secondChunk)
        }, .nonCanonicalChunkOrder(firstChunk))

        for position in [ChunkPosition(x: 20000, y: 0), ChunkPosition(x: 0, y: -20000)] {
            assertThrows(editing(bytes) { $0.writePosition(position.x, position.y, at: Layout.firstChunk) },
                         .outOfRangeChunk(position))
        }
    }

    func testChunkWithoutCellEntriesDecodes() throws {
        let emptied = ChunkPosition(x: 2, y: 2)
        let bytes = try encode(emptiedChunks: [emptied])

        // Its position and a zero cell count, and nothing else.
        XCTAssertEqual(bytes.count, try encode().count + 12)
        let chunks = try codec.decodeRun(bytes).chunks
        XCTAssertEqual(chunks.map(\.position), [firstChunk, secondChunk, emptied])
        XCTAssertEqual(chunks.last?.cells.allSatisfy { $0 == .empty }, true)
    }

    func testCellEntryValidation() throws {
        let bytes = try encode()

        assertThrows(editing(bytes) { $0.write32(SimulationGrid.cellCount + 1, at: Layout.firstChunkCellCount) },
                     .invalidCellEntry(chunk: firstChunk, localIndex: 0))

        // Material ids are contiguous from 0, so allCases.count is the first unknown id.
        let unknownMaterial = UInt8(Material.allCases.count)
        assertThrows(editing(bytes) { $0[Layout.firstCell + 4] = unknownMaterial },
                     .unknownMaterial(unknownMaterial))
        assertThrows(editing(bytes) { $0[Layout.firstCell + 4] = Material.empty.rawValue },
                     .invalidCellEntry(chunk: firstChunk, localIndex: 100))

        // The burning byte is 0 or 1.
        assertThrows(editing(bytes) { $0[Layout.firstCell + 5] = 2 },
                     .invalidCellEntry(chunk: firstChunk, localIndex: 100))

        // Out of range, equal to the first cell's index, and below it.
        for index in [SimulationGrid.cellCount, 100, 50] {
            assertThrows(editing(bytes) { $0.write32(index, at: Layout.secondCell) },
                         .invalidCellEntry(chunk: firstChunk, localIndex: UInt32(index)))
        }
    }

    // MARK: Commands

    func testCommandValidation() throws {
        let bytes = try encode()
        let oversized = SaveCodec.maximumCommandCount + 1
        XCTAssertEqual(oversized, 65_537)

        // Too many groups, and too many commands over all groups: the first group
        // holds one command and the second declares the full limit.
        assertThrows(editing(bytes) { $0.write32(oversized, at: Layout.commandGroupCount) },
                     .oversizedCount(field: .commands, declared: 65_537, limit: 65_536))
        assertThrows(editing(bytes) { $0.write32(65_536, at: Layout.secondGroup + 8) },
                     .oversizedCount(field: .commands, declared: 65_537, limit: 65_536))

        assertThrows(editing(bytes) { $0.write64(completedTick, at: Layout.firstGroup) },
                     .commandTickNotInFuture(tick: completedTick, completedTick: completedTick))
        assertThrows(editing(bytes) {
            $0.write64(5, at: Layout.firstGroup)
            $0.write64(4, at: Layout.secondGroup)
        }, .nonCanonicalCommandOrder(previousTick: 5, nextTick: 4))

        let unknownMaterial = UInt8(Material.allCases.count)
        assertThrows(editing(bytes) { $0[Layout.firstCommand + 8] = unknownMaterial },
                     .unknownMaterial(unknownMaterial))
        assertThrows(editing(bytes) { $0.write32(limit + 1, at: Layout.firstCommand) },
                     .outOfRangeCell(CellPosition(x: limit + 1, y: 8)))

        // `.empty` is a valid command: it erases the cell.
        let erase = try codec.decodeRun(editing(bytes) { $0[Layout.firstCommand + 8] = Material.empty.rawValue })
        XCTAssertEqual(erase.commands[4]?.map(\.material), [.empty])
    }

    // MARK: Character and run state

    func testGameplayValidation() throws {
        let bytes = try encode()

        for offset in [Layout.characterX, Layout.characterY] {
            for value in [limit + 1, -limit - 1] {
                assertThrows(editing(bytes) { $0.write32(value, at: offset) },
                             .invalidGameplayField(.characterPosition))
            }
        }

        let motionRanges = [(Layout.verticalVelocity, -12...12), (Layout.verticalRemainder, -3...3),
                            (Layout.lastLandingImpactVelocity, 0...12)]
        for (offset, range) in motionRanges {
            for value in [range.lowerBound - 1, range.upperBound + 1] {
                assertThrows(editing(bytes) { $0.write32(value, at: offset) },
                             .invalidGameplayField(.characterMotion))
            }
        }
        for bound in [\ClosedRange<Int>.lowerBound, \ClosedRange<Int>.upperBound] {
            let decoded = try codec.decodeRun(editing(bytes) { content in
                for (offset, range) in motionRanges { content.write32(range[keyPath: bound], at: offset) }
            })
            XCTAssertEqual(decoded.characterVerticalVelocity, (-12...12)[keyPath: bound])
            XCTAssertEqual(decoded.characterVerticalRemainder, (-3...3)[keyPath: bound])
            XCTAssertEqual(decoded.characterLastLandingImpactVelocity, (0...12)[keyPath: bound])
        }

        let maximumHealth = CaveRun.maxHealthCeiling * 1000
        assertThrows(editing(bytes) { $0.write32(maximumHealth + 1, at: Layout.health) },
                     .invalidGameplayField(.health))
        XCTAssertEqual(
            try codec.decodeRun(editing(bytes) { $0.write32(maximumHealth, at: Layout.health) }).healthThousandths,
            UInt32(maximumHealth))

        // Damage cause codes are contiguous from 0 (none).
        let unknownCause = UInt8(CaveRun.DamageCause.allCases.count + 1)
        for offset in [Layout.causeOfDeath, Layout.lastDamageCause] {
            assertThrows(editing(bytes) { $0[offset] = unknownCause }, .invalidGameplayField(.damageSource))
        }
    }

    func testDigestMismatch() throws {
        let bytes = editing(try encode()) { $0[Layout.firstCell + 4] = Material.water.rawValue }
        XCTAssertThrowsError(try codec.decodeRun(bytes)) { error in
            guard case SaveError.digestMismatch = error else {
                XCTFail("expected digestMismatch, got \(error)")
                return
            }
        }
    }

    // MARK: Base save

    private let completedTick: UInt64 = 3
    private let firstChunk = ChunkPosition(x: 0, y: 0)
    private let secondChunk = ChunkPosition(x: 1, y: 1)

    /// Offsets into `encode()`: two cells in the first chunk, one in the second,
    /// and one command in each of two groups.
    private enum Layout {
        static let characterX = 48
        static let characterY = 52
        static let verticalVelocity = 57
        static let verticalRemainder = 61
        static let lastLandingImpactVelocity = 65
        static let chunkCount = 74
        static let firstChunk = 78
        static let firstChunkCellCount = firstChunk + 8
        static let firstCell = firstChunk + 12
        static let cellByteCount = 25
        static let secondCell = firstCell + cellByteCount
        static let secondChunk = secondCell + cellByteCount
        static let commandGroupCount = secondChunk + 12 + cellByteCount
        static let firstGroup = commandGroupCount + 4
        static let firstCommand = firstGroup + 12
        static let secondGroup = firstCommand + 10
        /// Behind the second group, the flow, debris and throw counts and the digest.
        static let health = secondGroup + 22 + 4 + 12 + 1 + 8
        /// Behind health, gold, kills, level, the name "test" and the outcome.
        static let causeOfDeath = health + 16 + 6 + 1
        static let lastDamageCause = causeOfDeath + 1
    }

    /// A valid run save whose fields sit at the `Layout` offsets, as long as
    /// `emptiedChunks` is empty.
    private func encode(emptiedChunks: [ChunkPosition] = []) throws -> [UInt8] {
        func chunk(_ position: ChunkPosition, _ entries: [Int: Material]) -> ChunkSnapshot {
            var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
            for (index, material) in entries { cells[index] = material }
            return ChunkSnapshot(position: position, cells: cells)
        }
        let wand = WandSaveState(
            capacity: 3, activeSlotIndex: 0, castDelayTicks: 10, rechargeTimeTicks: 20,
            manaMax: 100, manaRegenPerTick: 1, spreadDegrees: 5, slots: [nil, nil, nil])
        let wandRuntime = WandController.WandRuntimeState(
            manaCurrent: 0, cooldowns: [0, 0, 0], castState: .idle, nextSlotIndex: 0, rngState: 0,
            modifierQueue: [], pendingAimOffsets: [])
        let state = RunSaveState(
            seed: 1, tick: completedTick, randomState: 42, storedDigest: 0,
            chunks: [chunk(firstChunk, [100: .sand, 200: .water]), chunk(secondChunk, [0: .sand])]
                + emptiedChunks.map { chunk($0, [:]) },
            commands: [
                4: [SimulationCommand(tick: 4, position: CellPosition(x: 80, y: 8), material: .sand)],
                5: [SimulationCommand(tick: 5, position: CellPosition(x: 81, y: 8), material: .water)],
            ],
            chunkFlows: [],
            characterPosition: CellPosition(x: 0, y: 0), characterGrounded: true,
            characterVerticalVelocity: 0, characterVerticalRemainder: 0, characterLastLandingImpactVelocity: 0,
            healthThousandths: 3000, runGold: 0, runKills: 0, level: 1, biomeName: "test", outcome: .playing,
            causeOfDeath: nil, lastDamageCause: nil, runStartTick: 0, fallLimit: 100, nextCreatureId: 1,
            maxGlobalExcavations: 0, globalExcavatedCells: 0, wormExcavations: [], activePerks: [],
            flaskCapacity: 10, flaskContents: [], wands: [wand], wandRuntimes: [wandRuntime],
            worldWidth: 100, worldHeight: 100, worldSpawn: CellPosition(x: 50, y: 50),
            worldExtentsMinX: 0, worldExtentsMinY: 0, worldExtentsMaxX: 99, worldExtentsMaxY: 99,
            creatures: [], biomeHazards: [], nextHazardId: 1)
        let bytes = try codec.encodeRun(state)

        // The unedited save decodes, so a rejection comes from the edit.
        let decoded = try codec.decodeRun(bytes)
        XCTAssertEqual(decoded.chunks, state.chunks)
        XCTAssertEqual(decoded.commands, state.commands)
        XCTAssertEqual(decoded.healthThousandths, state.healthThousandths)
        return bytes
    }

    // MARK: Assertions and edits

    private func assertThrows(
        _ bytes: [UInt8], _ expected: SaveError, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try codec.decodeRun(bytes), file: file, line: line) { error in
            XCTAssertEqual(error as? SaveError, expected, file: file, line: line)
        }
    }

    /// Asserts that the decoder ran out of content at `contentEnd`.
    private func assertTruncated(
        _ bytes: [UInt8], contentEnd: Int, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try codec.decodeRun(bytes), file: file, line: line) { error in
            guard case SaveError.truncatedInput(let needed, contentEnd) = error else {
                XCTFail("expected truncatedInput at \(contentEnd), got \(error)", file: file, line: line)
                return
            }
            XCTAssertGreaterThan(needed, contentEnd, file: file, line: line)
        }
    }

    private func editing(_ bytes: [UInt8], _ edit: (inout [UInt8]) -> Void) -> [UInt8] {
        editingRunContent(bytes, edit)
    }

    /// Header edits stay unsealed: the header is checked before the checksum.
    private func replaced16(_ value: UInt16, at offset: Int, in bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        result.writeLittleEndian(UInt64(value), byteCount: 2, at: offset)
        return result
    }

    private func replaced32(_ value: Int, at offset: Int, in bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        result.write32(value, at: offset)
        return result
    }
}

private extension [UInt8] {
    mutating func writeLittleEndian(_ value: UInt64, byteCount: Int, at offset: Int) {
        for index in 0..<byteCount {
            self[offset + index] = UInt8(truncatingIfNeeded: value >> (8 * index))
        }
    }

    mutating func write32(_ value: Int, at offset: Int) {
        writeLittleEndian(UInt64(bitPattern: Int64(value)), byteCount: 4, at: offset)
    }

    mutating func write64(_ value: UInt64, at offset: Int) {
        writeLittleEndian(value, byteCount: 8, at: offset)
    }

    mutating func writePosition(_ x: Int, _ y: Int, at offset: Int) {
        write32(x, at: offset)
        write32(y, at: offset + 4)
    }
}
