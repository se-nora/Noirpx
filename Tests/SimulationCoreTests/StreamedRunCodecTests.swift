import WorldTestSupport
import XCTest
import GamePresentation
@testable import SimulationCore

/// Streamed run saves ("NRSW"): byte-identical round trips and one distinct
/// error for every malformed input, built by patching a valid encoding at the
/// section offsets the encoder reports.
final class StreamedRunCodecTests: XCTestCase {
    private static let seed: UInt64 = DailyWorld.seed
    private static let start = StreamedRun.Start.corridor(depth: 2_000)
    private static let sections: [StreamedRunSaveSection] = [.header, .run, .character, .vitals, .wand, .commands,
                                                             .brush, .resident, .store, .flows, .debris,
                                                             .gold, .killed]
    private typealias Encoded = (bytes: [UInt8], offsets: [StreamedRunSaveSection: Int])
    private typealias ResidentEntry = (position: ChunkPosition, externallyModified: Bool, content: ChunkSnapshot?)

    private let codec = StreamedRunCodec()

    // MARK: Round trip and size

    func testEncodeDecodeEncodeIsByteIdentical() throws {
        var camera = StreamedRunCamera()
        var played = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        let painted = CellPosition(x: played.character.position.x + 2, y: played.character.position.y + 20)
        XCTAssertTrue(try played.paint(.sand, at: painted))
        for _ in 0..<20 {
            try played.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertTrue(try played.paint(.water, at: painted))
        let far = ChunkPosition(x: 200, y: -400)
        var farCells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        farCells[0] = .sand
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound,
                                       ordered: [ChunkSnapshot(position: far, cells: farCells)], revertedCount: 7)
        let run = try restoredCopy(of: played, store: store)

        let bytes = try encode(run)
        let decoded = try decodeRun(bytes)
        XCTAssertEqual(try encode(decoded), bytes)
        XCTAssertEqual(decoded.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(decoded.character, run.character)
        XCTAssertEqual(decoded.focus, run.focus)
        XCTAssertEqual(decoded.start, run.start)
        XCTAssertEqual(decoded.currentTick, run.currentTick)
        XCTAssertEqual(decoded.residentChunks, run.residentChunks)
        XCTAssertEqual(decoded.world.store, store)
        XCTAssertEqual(decoded.world.store.revertedCount, 7)
        XCTAssertEqual(decoded.world.simulation.pendingCommands.count, 1)
        XCTAssertEqual(decoded.world.simulation.pendingCommands, run.world.simulation.pendingCommands)
        XCTAssertTrue(decoded.world.isExternallyModified(ChunkPosition(cell: painted)))
        XCTAssertEqual(decoded.world.simulation.currentRandomState, run.world.simulation.currentRandomState)

        var lowered = StreamedWorld.Ceilings.shipped
        lowered.storedChunks = 4
        var world = try StreamedWorld(seed: Self.seed, installBudgetPerTick: StreamedWorld.maxInstallsPerTick,
                                      ceilings: lowered, workers: 1)
        let character = FixtureCharacter(position: try StreamedRun.startPosition(Self.start, generator: world.generator))
        _ = try world.recenter(on: StreamedRun.focus(forCameraCenter: character.cameraCenter))
        let loweredRun = try StreamedRun(restoring: Self.start, world: world, character: character,
                                         vitals: PlayerVitals(), usedSanctuaries: 0, gold: StreamedGold(), killed: [])
        assertEncodeThrows(loweredRun, .storeBoundMismatch(4))
    }

    func testFreshRunWritesEveryResidentAsGenerated() throws {
        let encoded = try baseEncoding()
        let residentCount = try freshRun().residentChunks.count
        XCTAssertEqual(encoded.offsets[.resident]! - encoded.offsets[.brush]!, 5, "no stroke, no blast")
        XCTAssertEqual(encoded.offsets[.store]! - encoded.offsets[.resident]!, 4 + residentCount * 10)
        XCTAssertEqual(encoded.offsets[.flows]! - encoded.offsets[.store]!, 16)
        XCTAssertEqual(encoded.offsets[.debris]! - encoded.offsets[.flows]!, 4, "no tick, no flow")
        XCTAssertEqual(encoded.offsets[.gold]! - encoded.offsets[.debris]!, 13,
                       "the next id, no particle and no throw")
        XCTAssertEqual(encoded.offsets[.killed]! - encoded.offsets[.gold]!, 20, "the total, the next id and no drop")
        XCTAssertEqual(encoded.bytes.count - encoded.offsets[.killed]!, 4, "no kill")
    }

    func testMaximumEncodedByteCountValue() {
        XCTAssertEqual(StreamedRunCodec.maximumChunkContentBytes, 102_404)
        XCTAssertEqual(StreamedRunCodec.maximumEncodedByteCount, 316_483_041)
        let goldBound = 20 + CaveRun.maxLivePickups * 22
        XCTAssertEqual(goldBound, 548)
        let killedBound = 4 + StreamedCreatures.maxKilledSpawns * 9
        XCTAssertEqual(killedBound, 4_612)
        let debrisVersionBound = StreamedRunCodec.maximumEncodedByteCount - killedBound - goldBound
        let debrisBound = 12 + (maxLiveDebris + maxLiveThrownDebris) * 32 + 1 + maxQueuedMaterialThrows * 26
        XCTAssertEqual(debrisBound, 18_549)
        XCTAssertEqual(debrisVersionBound - 316_459_332, debrisBound,
                       "the debris section adds its largest size to the bound without it")
        let flowBound = 4 + StreamedWorld.maxResidentSimulationChunks * StreamedRunCodec.flowEntryByteCount
        XCTAssertEqual(flowBound, 12_292)
        XCTAssertEqual(debrisVersionBound - debrisBound
                       - StreamedRunCodec.maximumWandSectionByteCount - 316_446_846, flowBound,
                       "the flows section adds one entry per resident chunk to the bound without it")
        XCTAssertEqual(debrisVersionBound - debrisBound - 316_459_138,
                       StreamedRunCodec.maximumWandSectionByteCount,
                       "the wand section adds its largest size to the bound without it")
    }

    /// A run saved on a tick with liquid moves keeps its flow field and its
    /// digest, which hashes the field.
    func testFlowFieldRoundTrips() throws {
        let run = try flowingRun()
        let flows = run.world.simulation.chunkFlows
        XCTAssertFalse(flows.isEmpty, "the saved tick moved liquid")

        let encoded = try encodeWithSectionOffsets(run)
        XCTAssertEqual(encoded.offsets[.debris]! - encoded.offsets[.flows]!, 4 + flows.count * 12)
        let decoded = try decodeRun(encoded.bytes)
        XCTAssertEqual(decoded.world.simulation.chunkFlows, flows)
        XCTAssertEqual(decoded.snapshot.chunkFlows, run.snapshot.chunkFlows)
        XCTAssertEqual(decoded.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(try encode(decoded), encoded.bytes)
    }

    func testRejectsMalformedFlows() throws {
        let encoded = try baseEncoding()
        let residents = try baseResidents()
        let (first, second) = (residents[0], residents[1])
        let far = ChunkPosition(x: 200, y: -400)
        XCTAssertFalse(residents.contains(far))

        let valid = try decodeRun(replacing(encoded, .flows, with: flowSection([(first, 2_048, -2_048),
                                                                                   (second, -256, 1)])))
        XCTAssertEqual(valid.world.simulation.chunkFlows, [first: FlowVelocity(dx: 2_048, dy: -2_048),
                                                           second: FlowVelocity(dx: -256, dy: 1)])

        assertDecodeThrows(replacing(encoded, .flows, with: flowSection([(first, 0, 1), (first, 0, 1)])),
                           .invalidChunkFlow(first), "duplicate")
        assertDecodeThrows(replacing(encoded, .flows, with: flowSection([(second, 0, 1), (first, 0, 1)])),
                           .invalidChunkFlow(first), "unsorted")
        assertDecodeThrows(replacing(encoded, .flows, with: flowSection([(far, 0, 1)])),
                           .invalidChunkFlow(far), "not resident")
        for (dx, dy) in [(0, 2_049), (0, -2_049), (2_049, 0), (-2_049, 0)] {
            assertDecodeThrows(replacing(encoded, .flows, with: flowSection([(first, dx, dy)])),
                               .invalidChunkFlow(first), "component (\(dx), \(dy))")
        }

        let oneEntry = flowSection([(first, 0, 1)])
        for cut in 0..<oneEntry.count {
            assertDecodeThrows(replacing(encoded, [.flows: Array(oneEntry[..<cut]), .debris: [], .gold: [],
                                                   .killed: []]), .truncated(.flows), "cut at flow byte \(cut)")
        }
        assertDecodeThrows(encoded.bytes + [0], .trailingBytes(1))
        // A count the remaining bytes cannot hold is refused before reading entries.
        let overcounted = u32(residents.count + 1) + Array(oneEntry.dropFirst(4))
        assertDecodeThrows(replacing(encoded, [.flows: overcounted, .debris: [], .gold: [], .killed: []]),
                           .truncated(.flows))
        assertDecodeThrows(patched(encoded, .flows, at: 0, u32(UInt32.max)), .truncated(.flows))
    }

    /// The encoder applies the decoder's flow checks to the live field.
    func testEncodeRefusesInvalidFlows() throws {
        let base = try freshRun()
        let resident = try baseResidents()
        let far = ChunkPosition(x: 200, y: -400)
        let cases: [(flows: [ChunkPosition: FlowVelocity], rejected: ChunkPosition)] = [
            ([far: FlowVelocity(dx: 0, dy: 256)], far),
            ([resident[0]: FlowVelocity(dx: 0, dy: 2_049)], resident[0]),
        ]
        for (flows, rejected) in cases {
            let entries: [ResidentEntry] = resident.map { ($0, false, nil) }
            let world = try StreamedWorld(restoringSeed: Self.seed, workers: 1, tick: 0, randomState: Self.seed,
                                          resident: entries, commands: [], store: ModifiedChunkStore(),
                                          focus: base.focus, chunkFlows: flows)
            let run = try StreamedRun(restoring: Self.start, world: world, character: base.character,
                                      vitals: PlayerVitals(), usedSanctuaries: 0, gold: StreamedGold(), killed: [])
            assertEncodeThrows(run, .invalidChunkFlow(rejected))
        }
    }

    func testDecodeValidatesWorkerCountFirst() throws {
        let bytes = try baseEncoding().bytes
        for workers in [0, SimulationSchedule.maximumWorkerCount + 1] {
            for input in [bytes, []] {
                XCTAssertThrowsError(try decodeRun(input, workers: workers)) { error in
                    XCTAssertEqual(error as? SimulationError, .invalidWorkerCount(workers))
                }
            }
        }
        let decoded = try decodeRun(bytes, workers: SimulationSchedule.maximumWorkerCount)
        XCTAssertEqual(decoded.workerCount, SimulationSchedule.maximumWorkerCount)
        XCTAssertEqual(try encode(decoded), bytes)
    }

    // MARK: Header and envelope

    /// Version 1 saves (no vitals section), version 2 saves (no used
    /// sanctuary byte) and version 3 saves (no flows section), none of them
    /// with a wand section, version 5 saves (no debris section, like all
    /// before them), version 6 saves (no gold section), version 7 saves (no
    /// material throws), version 8 saves (residency of a wider view),
    /// version 9 saves (shorter thermal entries), version 10 saves (a 5 × 9
    /// character) and version 11 saves (no killed record) are rejected, not
    /// migrated.
    func testRejectsUnknownFormatVersion() throws {
        let encoded = try baseEncoding()
        XCTAssertEqual(Array(encoded.bytes[4..<6]), u16(12))
        assertDecodeThrows(patched(encoded, .header, at: 4, u16(1)), .unknownFormatVersion(1))
        var versionOne = replacing(encoded, [.vitals: [], .wand: [], .debris: [], .gold: [], .killed: []])
        versionOne.replaceSubrange(4..<6, with: u16(1))
        assertDecodeThrows(versionOne, .unknownFormatVersion(1), "a version 1 layout")
        let vitals = Array(encoded.bytes[sectionRange(.vitals, in: encoded)])
        var versionTwo = replacing(encoded, [.vitals: Array(vitals.dropLast()), .wand: [],
                                               .debris: [], .gold: [], .killed: []])
        versionTwo.replaceSubrange(4..<6, with: u16(2))
        assertDecodeThrows(versionTwo, .unknownFormatVersion(2), "a version 2 layout")
        var versionThree = replacing(encoded, [.wand: [], .flows: [], .debris: [], .gold: [], .killed: []])
        versionThree.replaceSubrange(4..<6, with: u16(3))
        assertDecodeThrows(versionThree, .unknownFormatVersion(3), "a version 3 layout")
        var versionFive = replacing(encoded, [.debris: [], .gold: [], .killed: []])
        versionFive.replaceSubrange(4..<6, with: u16(5))
        assertDecodeThrows(versionFive, .unknownFormatVersion(5), "a version 5 layout")
        var versionSix = replacing(encoded, [.gold: [], .killed: []])
        versionSix.replaceSubrange(4..<6, with: u16(6))
        assertDecodeThrows(versionSix, .unknownFormatVersion(6), "a version 6 layout")
        var versionEleven = replacing(encoded, .killed, with: [])
        versionEleven.replaceSubrange(4..<6, with: u16(11))
        assertDecodeThrows(versionEleven, .unknownFormatVersion(11), "a version 11 layout")
        for version: UInt16 in [7, 8, 9, 10, 11, 13] {
            assertDecodeThrows(patched(encoded, .header, at: 4, u16(version)), .unknownFormatVersion(version))
        }
    }

    func testRejectsOtherTerrainVersion() throws {
        let encoded = try baseEncoding()
        let other = StreamedWorldGenerator.terrainVersion &+ 1
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(other)), .terrainVersionMismatch(other))
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(2)), .terrainVersionMismatch(2),
                           "a terrain version 2 save, from before the band blend zones")
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(3)), .terrainVersionMismatch(3),
                           "a terrain version 3 save, with other pocket thresholds")
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(4)), .terrainVersionMismatch(4),
                           "a terrain version 4 save, with a lower undercroft")
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(5)), .terrainVersionMismatch(5),
                           "a terrain version 5 save, whose generated cells had no temperature")
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(6)), .terrainVersionMismatch(6),
                           "a terrain version 6 save, from before the spawn pad")
        assertDecodeThrows(patched(encoded, .header, at: 6, u16(7)), .terrainVersionMismatch(7),
                           "a terrain version 7 save, with a spawn pad for the 5 × 9 character")
    }

    func testRejectsCaveRunBytes() throws {
        let caveBytes = try SaveCodec().encodeCaveRun(
            seed: Self.seed, tick: 0, randomState: 1, digest: 0, chunks: [], commands: [], chunkFlows: [],
            characterPosition: CellPosition(x: 0, y: 0), characterGrounded: true,
            characterVerticalVelocity: 0, characterVerticalRemainder: 0)
        assertDecodeThrows(caveBytes, .badMagic)
    }

    func testCaveCodecRejectsStreamedBytes() throws {
        let bytes = try baseEncoding().bytes
        XCTAssertThrowsError(try SaveCodec().decodeCaveRun(bytes)) { error in
            XCTAssertEqual(error as? SaveError, .badMagic)
        }
        XCTAssertThrowsError(try SaveCodec().decodeRun(bytes)) { error in
            XCTAssertEqual(error as? SaveError, .badMagic)
        }
    }

    func testTruncationAtEverySectionBoundary() throws {
        let encoded = try richEncoding()
        let bytes = encoded.bytes
        for section in Self.sections {
            let offset = encoded.offsets[section]!
            assertDecodeThrows(Array(bytes[..<offset]), .truncated(section), "cut at the start of \(section)")
            assertDecodeThrows(Array(bytes[..<(offset + 1)]), .truncated(section), "cut inside \(section)")
        }
        assertDecodeThrows(Array(bytes.dropLast()), .truncated(.killed))

        let residentContent = try XCTUnwrap(firstResidentContentOffset(encoded))
        assertDecodeThrows(Array(bytes[..<(residentContent + 2_048)]), .truncated(.resident), "mid resident chunk")
        let storedContent = encoded.offsets[.store]! + 16 + 8
        assertDecodeThrows(Array(bytes[..<(storedContent + 2_048)]), .truncated(.store), "mid stored chunk")

        // A count whose entries cannot fit is refused before allocating them.
        let base = try baseEncoding()
        assertDecodeThrows(patched(base, .commands, at: 0, u32(65_536)), .truncated(.commands))
        assertDecodeThrows(patched(base, .brush, at: 0, u32(65_536)), .truncated(.brush))
        assertDecodeThrows(patched(base, .resident, at: 0, u32(1_024)), .truncated(.resident))
        assertDecodeThrows(patched(base, .store, at: 12, u32(2_048)), .truncated(.store))
    }

    func testTruncationAtEveryBrushByte() throws {
        var camera = StreamedRunCamera()
        let encoded = try encodeWithSectionOffsets(brushRun(camera: &camera))
        let brush = encoded.offsets[.brush]!..<encoded.offsets[.resident]!
        XCTAssertEqual(brush.count, 4 + 3 * 18 + 1 + 9)
        for cut in brush {
            assertDecodeThrows(Array(encoded.bytes[..<cut]), .truncated(.brush), "cut at brush byte \(cut - brush.lowerBound)")
        }
    }

    func testRejectsOversizedInput() throws {
        let bytes = try baseEncoding().bytes
        XCTAssertThrowsError(try codec.decode(bytes, maximumByteCount: bytes.count - 1, workers: 1)) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, .oversizedInput(bytes.count))
        }
        XCTAssertNoThrow(try codec.decode(bytes, maximumByteCount: bytes.count, workers: 1))
    }

    func testRejectsTrailingBytes() throws {
        let bytes = try baseEncoding().bytes
        assertDecodeThrows(bytes + [0], .trailingBytes(1))
        assertDecodeThrows(bytes + [0, 0, 0], .trailingBytes(3))
    }

    func testRejectsInvalidStart() throws {
        let encoded = try baseEncoding()
        assertDecodeThrows(patched(encoded, .run, at: 24, [3]), .invalidStart)
        assertDecodeThrows(patched(encoded, .run, at: 24, [0] + i32(1)), .invalidStart)
        assertDecodeThrows(patched(encoded, .run, at: 25, i32(-5)), .invalidStart)
        assertDecodeThrows(patched(encoded, .run, at: 24, [2] + i32(StreamedWorldGenerator.bandCount)), .invalidStart)
    }

    // MARK: Chunk lists

    func testRejectsChunkOutsideWorld() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let left = ChunkPosition(x: -1, y: window[0].y)
        assertDecodeThrows(replacing(encoded, .resident, with: residentSection(canonical(window + [left]))),
                           .chunkOutsideWorld(left))
        let above = ChunkPosition(x: 0, y: 0)
        assertDecodeThrows(replacing(encoded, .resident, with: residentSection(canonical(window + [above]))),
                           .chunkOutsideWorld(above))
        let beyond = ChunkPosition(x: 256, y: -1)
        assertDecodeThrows(replacing(encoded, .store, with: storeSection([(beyond, contentBytes())])),
                           .chunkOutsideWorld(beyond))
        let below = ChunkPosition(x: 0, y: -513)
        assertDecodeThrows(replacing(encoded, .store, with: storeSection([(below, contentBytes())])),
                           .chunkOutsideWorld(below))
    }

    func testRejectsDuplicateResidentChunk() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        assertDecodeThrows(replacing(encoded, .resident, with: residentSection([window[0]] + window)),
                           .duplicateChunk(window[0]))
        var swapped = window
        swapped.swapAt(0, 1)
        assertDecodeThrows(replacing(encoded, .resident, with: residentSection(swapped)),
                           .nonCanonicalChunkOrder(window[0]))
    }

    func testRejectsDuplicateStoredChunk() throws {
        let encoded = try baseEncoding()
        let far = ChunkPosition(x: 10, y: -400)
        let other = ChunkPosition(x: 11, y: -400)
        assertDecodeThrows(replacing(encoded, .store, with: storeSection([(far, contentBytes()),
                                                                          (other, contentBytes()),
                                                                          (far, contentBytes())])),
                           .duplicateChunk(far))
    }

    func testRejectsChunkBothResidentAndStored() throws {
        let encoded = try baseEncoding()
        let resident = try baseResidents()[5]
        assertDecodeThrows(replacing(encoded, .store, with: storeSection([(resident, contentBytes())])),
                           .duplicateChunk(resident))
    }

    func testRejectsStoredCountAboveBound() throws {
        let encoded = try baseEncoding()
        assertDecodeThrows(patched(encoded, .store, at: 12, u32(2_049)), .storedCountAboveBound(2_049))
        assertDecodeThrows(patched(encoded, .store, at: 0, u32(4)), .storeBoundMismatch(4))
        assertDecodeThrows(patched(encoded, .store, at: 4, u64(UInt64(Int64.max) + 1)), .invalidRevertedCount)
        XCTAssertNoThrow(try decodeRun(patched(encoded, .store, at: 4, u64(UInt64(Int64.max)))))
    }

    func testRejectsMalformedResidentEntry() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let first = window[0]
        let entryStart = 4
        assertDecodeThrows(patched(encoded, .resident, at: entryStart + 8, [2]), .malformedChunk(first))
        assertDecodeThrows(patched(encoded, .resident, at: entryStart + 9, [2]), .malformedChunk(first))
        assertDecodeThrows(patched(encoded, .resident, at: entryStart + 8, [1]), .malformedChunk(first),
                           "a flagged chunk always carries its content")
    }

    // MARK: Chunk content

    func testRejectsUnknownMaterial() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        var cells = [UInt8](repeating: 0, count: SimulationGrid.cellCount)
        cells[100] = 0xFF
        assertDecodeThrows(replacing(encoded, .resident,
                                     with: residentSection(window, content: [window[3]: contentBytes(cells: cells)])),
                           .unknownMaterial(0xFF))
        assertDecodeThrows(replacing(encoded, .store,
                                     with: storeSection([(ChunkPosition(x: 10, y: -400), contentBytes(cells: cells))])),
                           .unknownMaterial(0xFF))
        let command = commandBytes(try baseCameraCenter(), material: 0xFE)
        assertDecodeThrows(replacing(encoded, .commands, with: u32(1) + command), .unknownMaterial(0xFE))
    }

    func testRejectsInvalidThermalState() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let chunk = window[3]
        var cells = [UInt8](repeating: 0, count: SimulationGrid.cellCount)
        cells[10] = Material.sand.rawValue
        func decodeWith(_ thermal: [[UInt8]]) -> [UInt8] {
            replacing(encoded, .resident,
                      with: residentSection(window, content: [chunk: contentBytes(cells: cells, thermal: thermal)]))
        }
        XCTAssertNoThrow(try decodeRun(decodeWith([thermalEntry(10, temperature: 40)])))
        assertDecodeThrows(decodeWith([thermalEntry(11, temperature: 40)]), .invalidThermalState(chunk), "on an empty cell")
        assertDecodeThrows(decodeWith([thermalEntry(10, temperature: 0)]), .invalidThermalState(chunk), "an all-zero entry")
        assertDecodeThrows(decodeWith([thermalEntry(10, temperature: 40, burning: 2)]), .invalidThermalState(chunk))
        assertDecodeThrows(decodeWith([thermalEntry(10, temperature: 40), thermalEntry(10, temperature: 41)]),
                           .malformedChunk(chunk), "indices strictly increase")
        assertDecodeThrows(decodeWith([thermalEntry(SimulationGrid.cellCount, temperature: 1)]), .malformedChunk(chunk))
        assertDecodeThrows(decodeWith([thermalEntry(10, temperature: 40, turnCount: 1)]), .invalidThermalState(chunk),
                           "sand counts no turns")
        XCTAssertNoThrow(try decodeRun(decodeWith([thermalEntry(10, temperature: 40, latentHeat: 1)])))
        assertDecodeThrows(decodeWith([thermalEntry(10, temperature: 40, latentHeat: 2)]), .invalidThermalState(chunk),
                           "two energy units are one more temperature step of sand")
        cells[10] = Material.slime.rawValue
        XCTAssertNoThrow(try decodeRun(decodeWith([thermalEntry(10, temperature: 0, turnCount: 2)])))
        assertDecodeThrows(decodeWith([thermalEntry(10, temperature: 0, turnCount: 3)]), .invalidThermalState(chunk),
                           "slime starts over at its viscosity")
    }

    /// A cell in its start state in its tile is left out whatever the material,
    /// and an entry that says so is not canonical. In the Frozen Vault that is
    /// -5 °C for rock and ice, so there a cell at 20 °C is written.
    func testACellInItsStartStateHasNoThermalEntry() throws {
        let position = ChunkPosition(x: 200, y: -288)
        let cold = ThermalCellState.temperature(celsius: -5)
        XCTAssertEqual(StreamedWorldGenerator(seed: Self.seed).tileAmbients(of: position), TileAmbients(uniform: cold))
        var cells = [UInt8](repeating: 0, count: SimulationGrid.cellCount)
        for (index, material) in [Material.sand, .ice, .lava, .sand].enumerated() {
            cells[index] = material.rawValue
        }
        let lava = MaterialBehavior.forMaterial(.lava).initialThermalState(ambient: cold)
        let stored = content(at: position, cells: [
            0: (.sand, ThermalCellState(temperature: cold), 0, 0), 1: (.ice, ThermalCellState(temperature: cold), 0, 0),
            2: (.lava, lava, 0, 0), 3: (.sand, .zero, 0, 0),
        ])
        let encoded = try encodeWithSectionOffsets(restoredRun(overriding: [:], stored: [stored]))
        let canonicalContent = contentBytes(cells: cells, thermal: [thermalEntry(3, temperature: 0)])
        XCTAssertEqual(Array(encoded.bytes[sectionRange(.store, in: encoded)]), storeSection([(position, canonicalContent)]))
        XCTAssertEqual(try decodeRun(encoded.bytes).world.store.chunk(at: position)?.thermalStates, stored.thermalStates)

        for (index, temperature) in [(0, cold), (1, cold), (2, lava.temperature)] {
            let entry = thermalEntry(index, temperature: UInt16(bitPattern: temperature))
            assertDecodeThrows(replacing(encoded, .store,
                                         with: storeSection([(position, contentBytes(cells: cells, thermal: [entry]))])),
                               .invalidThermalState(position), "cell \(index) in its start state")
        }
    }

    func testRejectsInvalidMotionState() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let chunk = window[3]
        var cells = [UInt8](repeating: 0, count: SimulationGrid.cellCount)
        cells[10] = Material.sand.rawValue
        cells[20] = Material.solid.rawValue
        func decodeWith(_ motion: [[UInt8]]) -> [UInt8] {
            replacing(encoded, .resident,
                      with: residentSection(window, content: [chunk: contentBytes(cells: cells, motion: motion)]))
        }
        XCTAssertNoThrow(try decodeRun(decodeWith([motionEntry(10, velocity: -256, remainder: 12)])))
        assertDecodeThrows(decodeWith([motionEntry(10, velocity: 1, remainder: 0)]), .invalidMotionState(chunk),
                           "sand never rises")
        assertDecodeThrows(decodeWith([motionEntry(10, velocity: 0, remainder: 256)]), .invalidMotionState(chunk))
        assertDecodeThrows(decodeWith([motionEntry(20, velocity: -1, remainder: 0)]), .invalidMotionState(chunk),
                           "solid does not move")
        assertDecodeThrows(decodeWith([motionEntry(11, velocity: -1, remainder: 0)]), .invalidMotionState(chunk),
                           "on an empty cell")
        assertDecodeThrows(decodeWith([motionEntry(10, velocity: 0, remainder: 0)]), .invalidMotionState(chunk),
                           "an all-zero entry")
        assertDecodeThrows(decodeWith([motionEntry(20, velocity: 0, remainder: 1), motionEntry(10, velocity: -1,
                                                                                               remainder: 0)]),
                           .malformedChunk(chunk), "indices strictly increase")
    }

    // MARK: Residency

    func testRejectsResidentAboveCeilings() throws {
        let encoded = try baseEncoding()
        assertDecodeThrows(patched(encoded, .resident, at: 0, u32(1_025)), .residentAboveCeiling)

        let window = try baseResidents()
        let generationChunks = Set(window.map { ChunkPosition(x: $0.x >> 3, y: $0.y >> 3) }).count
        func farChunks(_ count: Int) -> [ChunkPosition] {
            (0..<count).map { ChunkPosition(x: 8 * $0, y: -500) }
        }
        let atCeiling = canonical(window + farChunks(StreamedWorld.maxResidentGenerationChunks - generationChunks))
        XCTAssertNoThrow(try decodeRun(replacing(encoded, .resident, with: residentSection(atCeiling))))
        let aboveCeiling = canonical(window + farChunks(StreamedWorld.maxResidentGenerationChunks + 1
                                                         - generationChunks))
        assertDecodeThrows(replacing(encoded, .resident, with: residentSection(aboveCeiling)), .residentAboveCeiling)
    }

    func testRejectsResidentSetMissingSimulatedRegion() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let focus = try freshRun().focus
        let focusChunk = ChunkPosition(cell: focus)
        assertDecodeThrows(replacing(encoded, .resident, with: residentSection(window.filter { $0 != focusChunk })),
                           .simulatedRegionNotResident(focusChunk))
        let simulated = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.simulatedRadius)
        XCTAssertNoThrow(try decodeRun(replacing(encoded, .resident, with: residentSection(simulated.positions))),
                         "outside the simulated window any resident set is legal")

        // A focus at the world's top-left corner clips the simulated window.
        let cornerRun = try restoredRun(character: FixtureCharacter(position: CellPosition(x: 2, y: -20)))
        let cornerEncoded = try encodeWithSectionOffsets(cornerRun)
        let clipped = StreamedWorld.chunkWindow(around: cornerRun.focus, radius: StreamedWorld.simulatedRadius)
        XCTAssertEqual(clipped.x.lowerBound, 0)
        XCTAssertEqual(clipped.y.upperBound, -1)
        let cornerWindow = canonical(Array(cornerRun.residentChunks))
        for corner in [ChunkPosition(x: clipped.x.lowerBound, y: clipped.y.upperBound),
                       ChunkPosition(x: clipped.x.upperBound, y: clipped.y.lowerBound)] {
            assertDecodeThrows(replacing(cornerEncoded, .resident,
                                         with: residentSection(cornerWindow.filter { $0 != corner })),
                               .simulatedRegionNotResident(corner))
        }
    }

    // MARK: Focus and character

    func testRejectsFocusOutsideWorld() throws {
        let encoded = try baseEncoding()
        assertDecodeThrows(patched(encoded, .run, at: 29, i32(-1)), .focusOutsideWorld)
        assertDecodeThrows(patched(encoded, .run, at: 33, i32(0)), .focusOutsideWorld)
        assertDecodeThrows(patched(encoded, .run, at: 33, i32(StreamedWorld.worldCells.minY - 1)), .focusOutsideWorld)
    }

    func testRejectsFocusMismatch() throws {
        let encoded = try baseEncoding()
        let focus = try freshRun().focus
        assertDecodeThrows(patched(encoded, .run, at: 29, i32(focus.x - 1)), .focusMismatch)
        assertDecodeThrows(patched(encoded, .run, at: 33, i32(focus.y + 1)), .focusMismatch)
    }

    func testRejectsCharacterBeyondCoordinateBounds() throws {
        let encoded = try baseEncoding()
        let limit = SimulationGrid.coordinateLimit
        let width = FixtureCharacter.width
        let height = FixtureCharacter.height
        assertDecodeThrows(patched(encoded, .character, at: 0, i32(limit - width + 2)), .characterOutOfBounds, "right")
        assertDecodeThrows(patched(encoded, .character, at: 0, i32(-limit - 1)), .characterOutOfBounds, "left")
        assertDecodeThrows(patched(encoded, .character, at: 4, i32(limit - height + 2)), .characterOutOfBounds, "top")
        assertDecodeThrows(patched(encoded, .character, at: 4, i32(-limit - 1)), .characterOutOfBounds, "bottom")
        // The body touching the bounds passes the character check and fails only the focus.
        assertDecodeThrows(patched(encoded, .character, at: 0, i32(limit - width + 1)), .focusMismatch)
        assertDecodeThrows(patched(encoded, .character, at: 4, i32(-limit)), .focusMismatch)
    }

    func testRoundTripCharacterOutsideWorldCells() throws {
        for position in [CellPosition(x: -20, y: -3_000), CellPosition(x: 5_000, y: 10)] {
            let character = FixtureCharacter(position: position, grounded: false, verticalVelocity: 0,
                                             verticalRemainder: 0)
            let run = try restoredRun(character: character)
            let bytes = try encode(run)
            var decoded = try decodeRun(bytes)
            XCTAssertEqual(try encode(decoded), bytes)
            XCTAssertEqual(decoded.character, character)
            var camera = StreamedRunCamera()
            for _ in 0..<5 {
                XCTAssertNoThrow(try decoded.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) },
                                 "at \(position)")
            }
        }
    }

    func testRejectsInvalidCharacterFields() throws {
        let encoded = try baseEncoding()
        let limit = SimulationGrid.coordinateLimit
        let cases: [(offset: Int, bytes: [UInt8], field: StreamedRunCharacterField)] = [
            (8, [2], .grounded),
            (9, i32(13), .verticalVelocity),
            (9, i32(-13), .verticalVelocity),
            (13, i32(4), .verticalRemainder),
            (13, i32(-4), .verticalRemainder),
            (17, i32(-1), .landingImpactVelocity),
            (17, i32(13), .landingImpactVelocity),
            (21, [2], .fallStart),
            (22, i32(5), .fallStart),
            (21, [1] + i32(limit + 1), .fallStart),
            (26, [2], .landedThisTick),
            (27, i32(-1), .landingFallDistance),
            (27, i32(2 * limit + 1), .landingFallDistance),
            (31, i32(-1), .levitationEnergy),
            (31, i32(FixtureCharacter.maxLevitationEnergy + 1), .levitationEnergy),
        ]
        for entry in cases {
            assertDecodeThrows(patched(encoded, .character, at: entry.offset, entry.bytes),
                               .invalidCharacterField(entry.field), "offset \(entry.offset)")
        }
        let groundedWithFallStart = patched(encoded, .character, at: 8, [1])
        assertDecodeThrows(patch(groundedWithFallStart, at: encoded.offsets[.character]! + 21, [1] + i32(-1_990)),
                           .invalidCharacterField(.fallStart), "a fall start only while airborne")
    }

    /// The character's id and perks are not saved, so the encoder refuses
    /// any value a restore would not give back.
    func testEncodeRefusesUnsavedCharacterState() throws {
        let base = try freshRun().character
        let perks: [(name: String, apply: (inout FixtureCharacter) -> Void)] = [
            ("fire immunity", { $0.perkFireImmunity = true }),
            ("explosion immunity", { $0.perkExplosionImmunity = true }),
            ("extra levitation", { $0.perkExtraLevitationMultiplier = 1.5 }),
            ("levitation master", { $0.perkLevitationMaster = true }),
            ("gold magnet", { $0.perkGoldMagnetMultiplier = 2 }),
        ]
        for perk in perks {
            var character = base
            perk.apply(&character)
            assertEncodeThrows(try restoredRun(character: character), .invalidCharacterField(.perks), perk.name)
        }
        var renumbered = base
        renumbered.id = 2
        assertEncodeThrows(try restoredRun(character: renumbered), .invalidCharacterField(.id))
        XCTAssertNoThrow(try encode(restoredRun(character: base)))
    }

    // MARK: Vitals

    func testVitalsSectionLayout() throws {
        let encoded = try baseEncoding()
        XCTAssertEqual(encoded.offsets[.wand]! - encoded.offsets[.vitals]!, StreamedRunCodec.vitalsByteCount)
        XCTAssertEqual(Array(encoded.bytes[sectionRange(.vitals, in: encoded)]), u32(100_000) + [0, 0, 0, 0])
    }

    /// Bits 0...6 mark rooms 0...6; bit 7 names no room.
    func testUsedSanctuariesRoundTripAndBitSeven() throws {
        let encoded = try baseEncoding()
        let allRooms = patched(encoded, .vitals, at: 7, [0x7F])
        let decoded = try decodeRun(allRooms)
        XCTAssertEqual(decoded.usedSanctuaries, 0x7F)
        XCTAssertEqual(try encode(decoded), allRooms)
        assertDecodeThrows(patched(encoded, .vitals, at: 7, [0x80]), .invalidVitals(.usedSanctuaries))
        assertDecodeThrows(patched(encoded, .vitals, at: 7, [0xFF]), .invalidVitals(.usedSanctuaries))
    }

    func testRejectsInvalidVitals() throws {
        let encoded = try baseEncoding()
        let cases: [(offset: Int, bytes: [UInt8], field: StreamedRunVitalsField, message: String)] = [
            (0, u32(100_001), .health, "health above the maximum"),
            (4, [2], .outcome, "outcome code 2"),
            (4, [1], .outcome, "died with health left"),
            (0, u32(0), .outcome, "playing at zero health"),
            (5, [PlayerVitals.DamageCause.lava.saveCode], .causeOfDeath, "playing with a cause of death"),
            (0, u32(0) + [1, 4, 5], .causeOfDeath, "died of lava, last hurt by acid"),
            (0, u32(0) + [1, 0, 4], .causeOfDeath, "died without a cause"),
            (5, [PlayerVitals.DamageCause.poison.saveCode], .causeOfDeath, "poison, not a streamed run cause"),
            (6, [PlayerVitals.DamageCause.poison.saveCode], .lastDamageCause, "poison, not a streamed run cause"),
            (5, [11], .causeOfDeath, "unknown cause code 11"),
            (6, [11], .lastDamageCause, "unknown cause code 11"),
            (6, [PlayerVitals.DamageCause.lava.saveCode], .lastDamageCause, "full health with a damage cause"),
            (0, u32(98_000), .lastDamageCause, "below full health without a damage cause"),
        ]
        for entry in cases {
            assertDecodeThrows(patched(encoded, .vitals, at: entry.offset, entry.bytes),
                               .invalidVitals(entry.field), entry.message)
        }
    }

    /// A dead run's writers refuse every write, so a save of one holds no
    /// queued command, stroke or blast.
    func testRejectsDeadRunWithQueuedWrites() throws {
        let encoded = try baseEncoding()
        let center = try baseCameraCenter()
        let dead = u32(0) + [1, 4, 4]
        let vitals = encoded.offsets[.vitals]!
        let deadRun = patch(encoded.bytes, at: vitals, dead)
        XCTAssertEqual(try decodeRun(deadRun).vitals.outcome, .died)

        let queued: [(bytes: [UInt8], message: String)] = [
            (replacing(encoded, .commands, with: u32(1) + commandBytes(center)), "a queued command"),
            (replacing(encoded, .brush, with: u32(1) + strokeBytes(center, center, radius: 1) + [0]),
             "a queued stroke"),
            (replacing(encoded, .brush, with: u32(0) + blastBytes(center, radius: 1)), "a queued blast"),
        ]
        for entry in queued {
            XCTAssertNoThrow(try decodeRun(entry.bytes), "\(entry.message) in a living run")
            assertDecodeThrows(patch(entry.bytes, at: vitals, dead), .invalidVitals(.queuedWrites), entry.message)
        }
    }

    func testEncodeRefusesUnreachableVitals() throws {
        var overfull = try freshRun()
        overfull.testSetHealth(100_000)
        assertEncodeThrows(overfull, .invalidVitals(.health))
        var unexplained = try freshRun()
        unexplained.testSetHealth(50)
        assertEncodeThrows(unexplained, .invalidVitals(.lastDamageCause), "hurt without a damage cause")
    }

    // MARK: Commands

    func testRejectsCommandOutsideResidency() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let edge = CellPosition(x: window[0].x * SimulationGrid.chunkSize, y: window[0].y * SimulationGrid.chunkSize)
        XCTAssertNoThrow(try decodeRun(replacing(encoded, .commands, with: u32(1) + commandBytes(edge))),
                         "a command at a resident chunk's corner cell")
        let outside = CellPosition(x: edge.x - 1, y: edge.y)
        assertDecodeThrows(replacing(encoded, .commands, with: u32(1) + commandBytes(outside)),
                           .commandNotResident(outside))
        let spellByte = Array(commandBytes(edge).dropLast()) + [2]
        assertDecodeThrows(replacing(encoded, .commands, with: u32(1) + spellByte), .invalidCommand)
        assertDecodeThrows(patched(encoded, .commands, at: 0, u32(65_537)), .commandCountAboveLimit(65_537))
    }

    func testRejectsCommandAtMaximumTick() throws {
        let encoded = try baseEncoding()
        let withCommand = replacing(encoded, .commands, with: u32(1) + commandBytes(try baseCameraCenter()))
        XCTAssertNoThrow(try decodeRun(withCommand))
        assertDecodeThrows(patch(withCommand, at: encoded.offsets[.run]! + 8, u64(.max)), .invalidCommand)
    }

    func testEncodeAppliesDecodeLimits() throws {
        var run = try freshRun()
        let target = CellPosition(x: run.character.cameraCenter.x, y: run.character.position.y + 30)
        for _ in 0..<StreamedRunCodec.maximumCommandCount {
            XCTAssertTrue(try run.paint(.water, at: target))
        }
        let decoded = try decodeRun(try encode(run))
        XCTAssertEqual(decoded.world.simulation.pendingCommands.count, StreamedRunCodec.maximumCommandCount)
        XCTAssertTrue(try run.paint(.water, at: target))
        assertEncodeThrows(run, .commandCountAboveLimit(StreamedRunCodec.maximumCommandCount + 1))
    }

    // MARK: Brush work

    /// Queued strokes and a painted blast come back through the run's brush
    /// API with the same clip, body and power, and the next tick applies them
    /// as the uninterrupted run does, whatever the worker count.
    func testBrushWorkRoundTripsAndAppliesAsUninterrupted() throws {
        var camera = StreamedRunCamera()
        var run = try brushRun(camera: &camera)
        let bytes = try encode(run)
        var decoded = try decodeRun(bytes, workers: 4)
        XCTAssertEqual(try encode(decoded), bytes)
        XCTAssertEqual(decoded.world.simulation.paintStrokes, run.world.simulation.paintStrokes)
        XCTAssertEqual(decoded.world.simulation.paintedBlasts, run.world.simulation.paintedBlasts)
        XCTAssertEqual(decoded.world.simulation.paintStrokes.values.first?.count, 3)

        var decodedCamera = StreamedRunCamera()
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) }
        XCTAssertFalse(run.world.simulation.hasPendingBrushWork)
        XCTAssertFalse(decoded.world.simulation.hasPendingBrushWork)
        XCTAssertEqual(decoded.snapshot.digest, run.snapshot.digest)
        XCTAssertEqual(decoded.character, run.character)
        XCTAssertEqual(try encode(decoded), try encode(run))
    }

    func testRejectsMalformedBrush() throws {
        let encoded = try baseEncoding()
        let window = try baseResidents()
        let center = try baseCameraCenter()
        let limit = SimulationGrid.coordinateLimit
        let near = CellPosition(x: center.x + 5, y: center.y)
        func brush(_ strokes: [[UInt8]], blast: [UInt8] = [0]) -> [UInt8] {
            replacing(encoded, .brush, with: u32(strokes.count) + strokes.flatMap { $0 } + blast)
        }
        func shifted(_ dx: Int, _ dy: Int) -> CellPosition { CellPosition(x: near.x + dx, y: near.y + dy) }

        let valid = brush([strokeBytes(near, shifted(4_096, 0), radius: 1),
                           strokeBytes(near, shifted(0, -4_096), radius: BrushShape.maxRadius)],
                          blast: blastBytes(center, radius: BrushShape.maxRadius))
        XCTAssertNoThrow(try decodeRun(valid), "spans of 4,096 and the largest radius")

        let invalid: [(bytes: [UInt8], message: String)] = [
            (brush([strokeBytes(near, near, radius: 0)]), "radius 0"),
            (brush([strokeBytes(near, near, radius: BrushShape.maxRadius + 1)]), "radius 129"),
            (brush([strokeBytes(near, shifted(4_097, 0), radius: 1)]), "x span 4,097"),
            (brush([strokeBytes(near, shifted(0, -4_097), radius: 1)]), "y span 4,097"),
            (brush([strokeBytes(CellPosition(x: limit + 1, y: 0), CellPosition(x: limit + 1, y: 0), radius: 1)]),
             "from beyond the coordinate bounds"),
            (brush([strokeBytes(CellPosition(x: limit, y: -limit), CellPosition(x: limit, y: -limit - 1),
                                radius: 1)]), "to beyond the coordinate bounds"),
            (brush([], blast: [2]), "blast flag 2"),
            (brush([], blast: blastBytes(center, radius: 0)), "blast radius 0"),
            (brush([], blast: blastBytes(center, radius: BrushShape.maxRadius + 1)), "blast radius 129"),
            (brush([], blast: blastBytes(CellPosition(x: center.x, y: -limit - 1), radius: 1)),
             "blast center beyond the coordinate bounds"),
            (patch(brush([strokeBytes(near, near, radius: 1)]), at: encoded.offsets[.run]! + 8, u64(.max)),
             "a stroke after the last tick"),
            (patch(brush([], blast: blastBytes(center, radius: 1)), at: encoded.offsets[.run]! + 8, u64(.max)),
             "a blast after the last tick"),
        ]
        for entry in invalid {
            assertDecodeThrows(entry.bytes, .invalidBrush, entry.message)
        }
        XCTAssertNoThrow(try decodeRun(patch(encoded.bytes, at: encoded.offsets[.run]! + 8, u64(.max))),
                         "no brush work after the last tick")

        assertDecodeThrows(brush([strokeBytes(near, near, radius: 1, material: 0xFD)]), .unknownMaterial(0xFD))
        assertDecodeThrows(patched(encoded, .brush, at: 0, u32(65_537)), .paintStrokeCountAboveLimit(65_537))
        let edge = CellPosition(x: window[0].x * SimulationGrid.chunkSize, y: window[0].y * SimulationGrid.chunkSize)
        XCTAssertNoThrow(try decodeRun(brush([], blast: blastBytes(edge, radius: 1))),
                         "a blast at a resident chunk's corner cell")
        let outside = CellPosition(x: edge.x - 1, y: edge.y)
        assertDecodeThrows(brush([], blast: blastBytes(outside, radius: 1)), .commandNotResident(outside))
    }

    func testEncodeAppliesBrushLimits() throws {
        var run = try freshRun()
        let center = run.character.cameraCenter
        try run.enqueuePaintStroke(from: center, to: CellPosition(x: center.x + 4_097, y: center.y), radius: 1,
                                   material: .sand)
        assertEncodeThrows(run, .invalidBrush)
    }

    func testEncodeRefusesQueuedExplosion() throws {
        let base = try freshRun()
        var world = base.world
        try world.queueExplosion(ExplosionInput(center: base.character.cameraCenter, radius: 4, power: 4))
        let run = try StreamedRun(restoring: Self.start, world: world, character: base.character,
                                  vitals: PlayerVitals(), usedSanctuaries: 0, gold: StreamedGold(), killed: [])
        assertEncodeThrows(run, .invalidBrush)
    }

    /// 512 radius-1 strokes of span 4,095 cost exactly the limit (512 x
    /// 4,096 cells), save, restore and apply in one tick; one more dab is
    /// refused by both sides. A span past the limit is refused before its
    /// cost could overflow.
    func testBrushCostLimit() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        let region = try XCTUnwrap(run.world.simulatedRegion)
        let centerX = run.focus.x
        let firstRow = region.y.lowerBound * SimulationGrid.chunkSize
        XCTAssertGreaterThanOrEqual(region.y.count * SimulationGrid.chunkSize, 512)
        for row in 0..<512 {
            try run.enqueuePaintStroke(from: CellPosition(x: centerX - 2_047, y: firstRow + row),
                                       to: CellPosition(x: centerX + 2_048, y: firstRow + row), radius: 1,
                                       material: .solid)
        }
        let encoded = try encodeWithSectionOffsets(run)
        var decoded = try decodeRun(encoded.bytes, workers: 4)
        XCTAssertEqual(try encode(decoded), encoded.bytes)

        var over = run
        let dab = CellPosition(x: centerX, y: firstRow)
        try over.enqueuePaintStroke(from: dab, to: dab, radius: 1, material: .solid)
        assertEncodeThrows(over, .brushCostAboveLimit(2_097_153))
        let strokes = encoded.bytes[(encoded.offsets[.brush]! + 4)..<(encoded.offsets[.resident]! - 1)]
        assertDecodeThrows(replacing(encoded, .brush,
                                     with: u32(513) + strokes + strokeBytes(dab, dab, radius: 1) + [0]),
                           .brushCostAboveLimit(2_097_153))
        let far = (0..<100).flatMap { _ in
            strokeBytes(CellPosition(x: 0, y: -1_000_000), CellPosition(x: 0, y: 1_000_000), radius: 1)
        }
        assertDecodeThrows(replacing(encoded, .brush, with: u32(100) + far + [0]), .invalidBrush)

        var decodedCamera = StreamedRunCamera()
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) }
        XCTAssertFalse(run.world.simulation.hasPendingBrushWork)
        XCTAssertFalse(decoded.world.simulation.hasPendingBrushWork)
        XCTAssertEqual(decoded.snapshot.digest, run.snapshot.digest)
    }

    // MARK: Content fidelity

    /// Every plane of a resident and a stored chunk comes back with its own
    /// value: each thermal and motion field is non-zero and distinct, at the
    /// first and last cell index.
    func testEveryContentFieldSurvivesRoundTripInResidentAndStoredChunks() throws {
        let residentPosition = try baseResidents()[3]
        let storedPosition = ChunkPosition(x: 200, y: -400)
        let last = SimulationGrid.cellCount - 1
        let residentContent = content(at: residentPosition, cells: [
            0: (.sand, ThermalCellState(temperature: 101, latentHeat: 1, isBurning: true, burnElapsed: 102,
                                        fireElapsed: 103, steamDragPhase: 104), -301, 105),
            last: (.water, ThermalCellState(temperature: 111, latentHeat: 1, isBurning: true, burnElapsed: 112,
                                            fireElapsed: 113, steamDragPhase: 114), -701, -115),
        ])
        let storedContent = content(at: storedPosition, cells: [
            0: (.steam, ThermalCellState(temperature: 1280, latentHeat: -201, isBurning: true, burnElapsed: 202,
                                         fireElapsed: 203, steamDragPhase: 204), 901, -205),
            last: (.sand, ThermalCellState(temperature: 30_001, latentHeat: 1, isBurning: true, burnElapsed: 60_002,
                                           fireElapsed: 60_003, steamDragPhase: 60_004), -512, 255),
        ])
        let run = try restoredRun(overriding: [residentPosition: (true, residentContent)], stored: [storedContent])

        let decoded = try decodeRun(try encode(run))

        let resident = try XCTUnwrap(decoded.world.simulation.residentChunkContent(at: residentPosition))
        let stored = try XCTUnwrap(decoded.world.store.chunk(at: storedPosition))
        for (actual, expected) in [(resident, residentContent), (stored, storedContent)] {
            XCTAssertEqual(actual.cells, expected.cells, "\(expected.position)")
            XCTAssertEqual(actual.thermalStates, expected.thermalStates, "\(expected.position)")
            XCTAssertEqual(actual.velocityYQ8, expected.velocityYQ8, "\(expected.position)")
            XCTAssertEqual(actual.travelRemainderQ8, expected.travelRemainderQ8, "\(expected.position)")
        }
    }

    func testThermalFieldsSurviveRoundTripAtTheirLimits() throws {
        let residentPosition = try baseResidents()[3]
        let storedPosition = ChunkPosition(x: 200, y: -400)
        let cells: [Int: Cell] = [
            0: (.sand, ThermalCellState(temperature: .min, latentHeat: .min), 0, 0),
            1: (.water, ThermalCellState(temperature: -320, latentHeat: -1279), 0, 0),
            2: (.solid, ThermalCellState(latentHeat: -1), 0, 0),
            3: (.slime, ThermalCellState(turnCount: 2), 0, 0),
            4: (.magicLiquid, ThermalCellState(turnCount: 7), 0, 0),
            5: (.lava, ThermalCellState(temperature: .max, latentHeat: .max), 0, 0),
        ]
        let resident = content(at: residentPosition, cells: cells)
        let stored = content(at: storedPosition, cells: cells)

        let decoded = try decodeRun(try encode(restoredRun(overriding: [residentPosition: (true, resident)],
                                                           stored: [stored])))

        XCTAssertEqual(decoded.world.simulation.residentChunkContent(at: residentPosition)?.thermalStates,
                       resident.thermalStates)
        XCTAssertEqual(decoded.world.store.chunk(at: storedPosition)?.thermalStates, stored.thermalStates)
    }

    func testEncodeRejectsTurnCountOutOfRange() throws {
        let position = ChunkPosition(x: 200, y: -400)
        for (material, turnCount) in [(Material.slime, 3), (.magicLiquid, 8), (.sand, 1)] as [(Material, UInt8)] {
            let invalid = content(at: position, cells: [0: (material, ThermalCellState(turnCount: turnCount), 0, 0)])
            assertEncodeThrows(try restoredRun(overriding: [:], stored: [invalid]), .invalidThermalState(position))
        }
    }

    /// The external-write flag is saved even when the cells equal generation,
    /// and emptied chunks, resident or stored, stay empty instead of
    /// regenerating.
    func testFlaggedUnchangedAndEmptiedChunksSurviveRoundTrip() throws {
        let positions = try baseResidents()
        let flagged = positions[0]
        let emptied = positions[1]
        let storedEmptied = ChunkPosition(x: 200, y: -400)
        let generator = StreamedWorldGenerator(seed: Self.seed)
        for position in [emptied, storedEmptied] {
            XCTAssertTrue(generator.simulationChunkContent(at: position).cells.contains { $0 != .empty },
                          "generation fills \(position), so an empty result is not a regeneration")
        }
        let run = try restoredRun(overriding: [flagged: (true, generator.simulationChunkContent(at: flagged)),
                                               emptied: (false, content(at: emptied, cells: [:]))],
                                  stored: [content(at: storedEmptied, cells: [:])])

        let bytes = try encode(run)
        let decoded = try decodeRun(bytes)

        XCTAssertTrue(decoded.world.isExternallyModified(flagged))
        XCTAssertFalse(decoded.world.isExternallyModified(emptied))
        XCTAssertNil(decoded.world.simulation.residentChunkContent(at: emptied))
        XCTAssertEqual(decoded.world.store.chunk(at: storedEmptied)?.cells.allSatisfy { $0 == .empty }, true)
        XCTAssertEqual(try encode(decoded), bytes)
    }

    func testEncodeRejectsInvalidMotionState() throws {
        let position = ChunkPosition(x: 200, y: -400)
        let rising = content(at: position, cells: [0: (.sand, .zero, 1, 0)])
        assertEncodeThrows(try restoredRun(overriding: [:], stored: [rising]), .invalidMotionState(position))
    }

    // MARK: Dropped state

    func testSaveWithProjectileInFlightDropsIt() throws {
        var run = try freshRun()
        let blueprint = try XCTUnwrap(RecipeRegistry.blueprintById["firebolt"])
        let origin = run.character.cameraCenter
        let id = run.castSpell(blueprint: blueprint, origin: origin, toward: CellPosition(x: origin.x + 40, y: origin.y))
        XCTAssertNotEqual(id, 0)
        XCTAssertFalse(run.world.simulation.projectiles.isEmpty)
        var decoded = try decodeRun(try encode(run))
        XCTAssertTrue(decoded.world.simulation.projectiles.isEmpty)
        var camera = StreamedRunCamera()
        for _ in 0..<10 {
            XCTAssertNoThrow(try decoded.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) })
        }
    }

    // MARK: Debris

    func testSaveWithDebrisInFlightKeepsIt() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        let start = run.character.cameraCenter
        let beside = (12...200).flatMap { distance in
            [CellPosition(x: start.x - distance, y: start.y), CellPosition(x: start.x + distance, y: start.y),
             CellPosition(x: start.x, y: start.y - distance)]
        }
        let center = try XCTUnwrap(try beside.first { try run.snapshot.material(at: $0) == .solid },
                                   "rock near the character")
        XCTAssertTrue(try run.enqueuePaintedBlast(center: center, radius: 6))
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertFalse(run.world.simulation.snapshot.debris.isEmpty, "the rock blast throws debris")
        let bytes = try encode(run)
        var decoded = try decodeRun(bytes)
        XCTAssertEqual(decoded.world.simulation.debrisState, run.world.simulation.debrisState)
        XCTAssertEqual(try encode(decoded), bytes)
        var decodedCamera = StreamedRunCamera()
        let tick = decoded.currentTick
        for _ in 0..<10 {
            XCTAssertNoThrow(try decoded.advance(horizontal: 0, jump: false) { decodedCamera.residency(focus: $0) })
        }
        XCTAssertEqual(decoded.currentTick, tick + 10)
    }

    // MARK: Helpers

    /// A fresh corridor run driven by a fresh camera: no tick, no command,
    /// every resident generated.
    private func freshRun() throws -> StreamedRun {
        var camera = StreamedRunCamera()
        return try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
    }

    private func baseEncoding() throws -> Encoded {
        try encodeWithSectionOffsets(freshRun())
    }

    private func baseResidents() throws -> [ChunkPosition] {
        canonical(Array(try freshRun().residentChunks))
    }

    private func baseCameraCenter() throws -> CellPosition {
        try freshRun().character.cameraCenter
    }

    /// A fresh corridor run with three strokes (one at the largest radius)
    /// and a painted blast queued for the next tick.
    private func brushRun(camera: inout StreamedRunCamera) throws -> StreamedRun {
        var run = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        let center = run.character.cameraCenter
        try run.enqueuePaintStroke(from: CellPosition(x: center.x - 40, y: center.y + 30),
                                   to: CellPosition(x: center.x + 40, y: center.y + 36), radius: 3, material: .sand)
        try run.enqueuePaintStroke(from: CellPosition(x: center.x + 10, y: center.y - 20),
                                   to: CellPosition(x: center.x + 10, y: center.y - 20), radius: 1, material: .water)
        try run.enqueuePaintStroke(from: CellPosition(x: center.x - 200, y: center.y - 150),
                                   to: CellPosition(x: center.x - 180, y: center.y - 150),
                                   radius: BrushShape.maxRadius, material: .empty)
        XCTAssertTrue(try run.enqueuePaintedBlast(center: CellPosition(x: center.x + 60, y: center.y - 60), radius: 5))
        return run
    }

    /// The round trip's run: a flagged, changed resident chunk, a queued
    /// command and one stored chunk.
    private func richEncoding() throws -> Encoded {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        let painted = CellPosition(x: run.character.position.x + 2, y: run.character.position.y + 20)
        XCTAssertTrue(try run.paint(.sand, at: painted))
        for _ in 0..<5 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        XCTAssertTrue(try run.paint(.water, at: painted))
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        cells[0] = .sand
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound,
                                       ordered: [ChunkSnapshot(position: ChunkPosition(x: 200, y: -400), cells: cells)],
                                       revertedCount: 0)
        return try encodeWithSectionOffsets(restoredCopy(of: run, store: store))
    }

    /// A fresh corridor run with water painted around the character, advanced
    /// until a completed tick moved liquid and published a flow field.
    private func flowingRun() throws -> StreamedRun {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: Self.start) { camera.residency(focus: $0) }
        let center = run.character.cameraCenter
        for dx in stride(from: -60, through: 60, by: 4) {
            for dy in stride(from: -40, through: 40, by: 8) {
                _ = try run.paint(.water, at: CellPosition(x: center.x + dx, y: center.y + dy))
            }
        }
        for _ in 0..<10 where run.world.simulation.chunkFlows.isEmpty {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        return run
    }

    /// `run` rebuilt through the restore hooks with `store`.
    private func restoredCopy(of run: StreamedRun, store: ModifiedChunkStore) throws -> StreamedRun {
        let simulation = run.world.simulation
        let resident: [ResidentEntry] = canonical(Array(simulation.residentChunks)).map { position in
            let content = simulation.residentChunkContent(at: position)
                ?? ChunkSnapshot(position: position,
                                 cells: [Material](repeating: .empty, count: SimulationGrid.cellCount))
            return (position, run.world.isExternallyModified(position), StreamedResidency.normalized(content))
        }
        let world = try StreamedWorld(restoringSeed: run.seed, workers: 1, tick: run.currentTick,
                                      randomState: simulation.currentRandomState, resident: resident,
                                      commands: simulation.pendingCommands, store: store, focus: run.focus,
                                      chunkFlows: simulation.chunkFlows)
        return try StreamedRun(restoring: run.start, world: world, character: run.character, vitals: run.vitals,
                               usedSanctuaries: run.usedSanctuaries, gold: run.gold,
                               killed: run.creaturePopulation.killed)
    }

    /// A run restored through the hooks with `character`, the focus its
    /// camera gives and the generated wanted window resident.
    private func restoredRun(character: FixtureCharacter) throws -> StreamedRun {
        let focus = StreamedRun.focus(forCameraCenter: character.cameraCenter)
        let resident: [ResidentEntry] = StreamedWorld.chunkWindow(around: focus, radius: StreamedWorld.wantedRadius)
            .positions.map { ($0, false, nil) }
        let world = try StreamedWorld(restoringSeed: Self.seed, workers: 1, tick: 0, randomState: Self.seed,
                                      resident: resident, commands: [], store: ModifiedChunkStore(), focus: focus)
        return try StreamedRun(restoring: Self.start, world: world, character: character, vitals: PlayerVitals(),
                               usedSanctuaries: 0, gold: StreamedGold(), killed: [])
    }

    private typealias Cell = (material: Material, thermal: ThermalCellState, velocity: Int32, remainder: Int32)

    private func content(at position: ChunkPosition, cells entries: [Int: Cell]) -> ChunkSnapshot {
        var cells = [Material](repeating: .empty, count: SimulationGrid.cellCount)
        var thermalStates = [ThermalCellState](repeating: .zero, count: SimulationGrid.cellCount)
        var velocities = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        var remainders = [Int32](repeating: 0, count: SimulationGrid.cellCount)
        for (index, cell) in entries {
            cells[index] = cell.material
            thermalStates[index] = cell.thermal
            velocities[index] = cell.velocity
            remainders[index] = cell.remainder
        }
        return ChunkSnapshot(position: position, cells: cells, thermalStates: thermalStates,
                             velocityYQ8: velocities, travelRemainderQ8: remainders)
    }

    /// The fresh corridor run restored with `overriding` replacing some
    /// resident chunks and `stored` as its store.
    private func restoredRun(overriding: [ChunkPosition: (externallyModified: Bool, content: ChunkSnapshot)],
                             stored: [ChunkSnapshot]) throws -> StreamedRun {
        let base = try freshRun()
        let resident: [ResidentEntry] = canonical(Array(base.residentChunks)).map { position in
            (position, overriding[position]?.externallyModified ?? false, overriding[position]?.content)
        }
        let store = ModifiedChunkStore(bound: ModifiedChunkStore.shippedBound, ordered: stored, revertedCount: 0)
        let world = try StreamedWorld(restoringSeed: Self.seed, workers: 1, tick: 0, randomState: Self.seed,
                                      resident: resident, commands: [], store: store, focus: base.focus)
        return try StreamedRun(restoring: Self.start, world: world, character: base.character,
                               vitals: PlayerVitals(), usedSanctuaries: 0, gold: StreamedGold(), killed: [])
    }

    private func canonical(_ positions: [ChunkPosition]) -> [ChunkPosition] {
        positions.sorted { ($0.y, $0.x) < ($1.y, $1.x) }
    }

    private func sectionRange(_ section: StreamedRunSaveSection, in encoded: Encoded) -> Range<Int> {
        let index = Self.sections.firstIndex(of: section)!
        let end = index + 1 < Self.sections.count ? encoded.offsets[Self.sections[index + 1]]! : encoded.bytes.count
        return encoded.offsets[section]!..<end
    }

    private func replacing(_ encoded: Encoded, _ section: StreamedRunSaveSection, with bytes: [UInt8]) -> [UInt8] {
        var result = encoded.bytes
        result.replaceSubrange(sectionRange(section, in: encoded), with: bytes)
        return result
    }

    /// `encoded` with every section in `replacements` replaced, the last
    /// section first so the earlier sections' offsets still hold.
    private func replacing(_ encoded: Encoded, _ replacements: [StreamedRunSaveSection: [UInt8]]) -> [UInt8] {
        var result = encoded.bytes
        for section in Self.sections.reversed() {
            if let bytes = replacements[section] {
                result.replaceSubrange(sectionRange(section, in: encoded), with: bytes)
            }
        }
        return result
    }

    private func patched(_ encoded: Encoded, _ section: StreamedRunSaveSection, at offset: Int,
                         _ bytes: [UInt8]) -> [UInt8] {
        patch(encoded.bytes, at: encoded.offsets[section]! + offset, bytes)
    }

    private func patch(_ base: [UInt8], at offset: Int, _ bytes: [UInt8]) -> [UInt8] {
        var result = base
        result.replaceSubrange(offset..<offset + bytes.count, with: bytes)
        return result
    }

    /// The offset of the first resident chunk content, scanning entries until
    /// the first one written with content.
    private func firstResidentContentOffset(_ encoded: Encoded) -> Int? {
        var offset = encoded.offsets[.resident]!
        let count = encoded.bytes[offset..<offset + 4].reversed().reduce(0) { $0 << 8 | Int($1) }
        offset += 4
        for _ in 0..<count {
            if encoded.bytes[offset + 9] == 1 {
                return offset + 10
            }
            offset += 10
        }
        return nil
    }

    private func residentSection(_ positions: [ChunkPosition], content: [ChunkPosition: [UInt8]] = [:]) -> [UInt8] {
        var bytes = u32(positions.count)
        for position in positions {
            bytes += i32(position.x) + i32(position.y) + [0]
            if let chunk = content[position] {
                bytes += [1] + chunk
            } else {
                bytes += [0]
            }
        }
        return bytes
    }

    private func storeSection(_ chunks: [(ChunkPosition, [UInt8])]) -> [UInt8] {
        var bytes = u32(ModifiedChunkStore.shippedBound) + u64(0) + u32(chunks.count)
        for (position, content) in chunks {
            bytes += i32(position.x) + i32(position.y) + content
        }
        return bytes
    }

    /// A flows section of `entries` given as (chunk, dx, dy) in written order.
    private func flowSection(_ entries: [(ChunkPosition, Int, Int)]) -> [UInt8] {
        var bytes = u32(entries.count)
        for (position, dx, dy) in entries {
            bytes += i32(position.x) + i32(position.y)
                + u16(UInt16(bitPattern: Int16(dx))) + u16(UInt16(bitPattern: Int16(dy)))
        }
        return bytes
    }

    private func contentBytes(cells: [UInt8] = [UInt8](repeating: 0, count: SimulationGrid.cellCount),
                              thermal: [[UInt8]] = [], motion: [[UInt8]] = []) -> [UInt8] {
        cells + u16(thermal.count) + thermal.flatMap { $0 } + u16(motion.count) + motion.flatMap { $0 }
    }

    private func thermalEntry(_ index: Int, temperature: UInt16, latentHeat: UInt16 = 0, burning: UInt8 = 0,
                              turnCount: UInt8 = 0) -> [UInt8] {
        u16(index) + [burning] + u16(0) + u16(0) + u16(0) + u16(temperature) + u16(latentHeat) + [turnCount]
    }

    private func motionEntry(_ index: Int, velocity: Int, remainder: Int) -> [UInt8] {
        u16(index) + i32(velocity) + i32(remainder)
    }

    private func commandBytes(_ position: CellPosition, material: UInt8 = Material.sand.rawValue) -> [UInt8] {
        i32(position.x) + i32(position.y) + [material, 0]
    }

    private func strokeBytes(_ from: CellPosition, _ to: CellPosition, radius: Int,
                             material: UInt8 = Material.sand.rawValue) -> [UInt8] {
        i32(from.x) + i32(from.y) + i32(to.x) + i32(to.y) + [UInt8(radius), material]
    }

    private func blastBytes(_ center: CellPosition, radius: Int) -> [UInt8] {
        [1] + i32(center.x) + i32(center.y) + [UInt8(radius)]
    }

    private func u16<Value: BinaryInteger>(_ value: Value) -> [UInt8] {
        withUnsafeBytes(of: UInt16(value).littleEndian) { Array($0) }
    }

    private func u32<Value: BinaryInteger>(_ value: Value) -> [UInt8] {
        withUnsafeBytes(of: UInt32(value).littleEndian) { Array($0) }
    }

    private func u64(_ value: UInt64) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }

    private func i32(_ value: Int) -> [UInt8] {
        withUnsafeBytes(of: Int32(value).littleEndian) { Array($0) }
    }

    /// `run` saved with the wand a new streamed run starts with.
    private func encode(_ run: StreamedRun) throws -> [UInt8] {
        try codec.encode(run, wands: .streamedRunStart(seed: run.seed))
    }

    private func encodeWithSectionOffsets(_ run: StreamedRun) throws -> Encoded {
        try codec.encodeWithSectionOffsets(run, wands: .streamedRunStart(seed: run.seed))
    }

    /// The run a save restores; the wand tests are `StreamedRunWandSaveTests`.
    private func decodeRun(_ bytes: [UInt8], workers: Int = 1) throws -> StreamedRun {
        try codec.decode(bytes, workers: workers).run
    }

    private func assertDecodeThrows(_ bytes: [UInt8], _ expected: StreamedRunSaveError, _ message: String = "",
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try decodeRun(bytes), message, file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, expected, message, file: file, line: line)
        }
    }

    private func assertEncodeThrows(_ run: StreamedRun, _ expected: StreamedRunSaveError, _ message: String = "",
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try encode(run), message, file: file, line: line) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, expected, message, file: file, line: line)
        }
    }
}
