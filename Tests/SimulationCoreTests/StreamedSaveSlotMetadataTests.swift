import WorldTestSupport
import XCTest
import GamePresentation
@testable import GamePersistence
@testable import SimulationCore

/// The save-slot sidecar of a streamed run, and the store constants that
/// GamePersistence writes as literals because it cannot import this module.
final class StreamedSaveSlotMetadataTests: XCTestCase {
    private static let seed: UInt64 = DailyWorld.seed

    func testStoreStreamedCapEqualsLargestCodecSave() {
        XCTAssertEqual(SaveStore.maximumStreamedDataFileBytes, UInt64(StreamedRunCodec.maximumEncodedByteCount))
    }

    /// The version 12 cap is the cap of the chunk store and the fixed sections
    /// plus the largest wand section
    /// (eight slots, each holding the longest shipped blueprint id), the
    /// largest debris section (512 explosion particles, 64 thrown ones and 4
    /// queued throws), the largest gold section (24 drops) and the largest
    /// killed section (512 spawns).
    func testStreamedCapIncludesWandDebrisGoldAndKilledSections() {
        XCTAssertEqual(StreamedRunCodec.maximumBlueprintIdByteCount, 15)
        XCTAssertEqual(StreamedRunCodec.maximumWandSectionByteCount, 194)
        XCTAssertEqual(SaveCodec.maximumDebrisBlockByteCount, 18_549)
        XCTAssertEqual(StreamedRunCodec.goldHeaderByteCount
                       + CaveRun.maxLivePickups * StreamedRunCodec.goldEntryByteCount, 548)
        XCTAssertEqual(StreamedRunCodec.killedHeaderByteCount
                       + StreamedCreatures.maxKilledSpawns * StreamedRunCodec.killedEntryByteCount, 4_612)
        XCTAssertEqual(StreamedRunCodec.maximumEncodedByteCount, 316_459_138 + 194 + 18_549 + 548 + 4_612)
    }

    func testStoreStreamedMagicEqualsCodecMagic() {
        XCTAssertEqual(SaveStore.streamedMagic, StreamedRunCodec.magic)
    }

    /// The app refuses a dead run before encoding although the codec holds
    /// one, so a dead run never reaches a slot; a live run saves the codec's
    /// bytes unchanged, and a live run without a wand is refused.
    func testAppSaveRefusesDeadRunButCodecEncodesIt() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        let wand = WandController.streamedRunStart(seed: run.seed)
        XCTAssertEqual(try RunSavePreparation.streamedSaveBytes(run: run, wands: wand),
                       try StreamedRunCodec().encode(run, wands: wand))
        XCTAssertThrowsError(try RunSavePreparation.streamedSaveBytes(run: run, wands: nil)) { error in
            XCTAssertEqual(error as? StreamedRunSaveError, .missingWand)
        }

        let origin = run.character.position
        for y in (origin.y - 1)...(origin.y + FixtureCharacter.height) {
            for x in (origin.x - 1)...(origin.x + FixtureCharacter.width) {
                let cell = CellPosition(x: x, y: y)
                XCTAssertTrue(try run.paint(run.character.contains(cell) ? .lava : .solid, at: cell), "\(cell)")
            }
        }
        run.testSetHealth(1)
        try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        XCTAssertEqual(run.vitals.outcome, .died)

        XCTAssertFalse(try StreamedRunCodec().encode(run, wands: wand).isEmpty)
        XCTAssertThrowsError(try RunSavePreparation.streamedSaveBytes(run: run, wands: wand)) { error in
            XCTAssertEqual(error as? RunSaveRefusal, .died)
        }
        XCTAssertThrowsError(try RunSavePreparation.streamedSaveBytes(run: run, wands: nil),
                             "death is checked before the wand") { error in
            XCTAssertEqual(error as? RunSaveRefusal, .died)
        }
    }

    func testCorridorStartMetadata() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed, start: .corridor(depth: 2_048)) { camera.residency(focus: $0) }
        let date = Date(timeIntervalSince1970: 1_765_000_000)

        let atSpawn = SaveSlotMetadataExtraction().metadata(from: run, slot: 2, date: date, fileSize: 1_234)
        XCTAssertEqual(atSpawn.depthY, 2_048)
        XCTAssertEqual(atSpawn.depthY, StreamedWorldMap.depth(forWorldY: run.character.position.y))
        XCTAssertEqual(atSpawn.slotIndex, 2)
        XCTAssertEqual(atSpawn.seed, Self.seed)
        XCTAssertEqual(atSpawn.biomeName, run.biomeName)
        XCTAssertEqual(atSpawn.playTimeTicks, 0)
        XCTAssertEqual(atSpawn.saveDate, date)
        XCTAssertEqual(atSpawn.fileSize, 1_234)
        XCTAssertEqual(atSpawn.runKind, .streamed)
        XCTAssertEqual(atSpawn.formatVersion, 12)
        XCTAssertEqual(atSpawn.formatVersion, StreamedRunCodec.formatVersion)
        XCTAssertEqual(atSpawn.level, 0)
        XCTAssertEqual(atSpawn.runGold, 0)
        XCTAssertNil(atSpawn.health)
        XCTAssertNil(atSpawn.maxHealth)
        XCTAssertNil(atSpawn.wandSummary)
        XCTAssertNil(atSpawn.sanctuaryNextLevel)

        for _ in 0..<30 {
            try run.advance(horizontal: 0, jump: false) { camera.residency(focus: $0) }
        }
        let later = SaveSlotMetadata.from(run: run, slot: 2, date: date, fileSize: 1_234)
        XCTAssertEqual(later.playTimeTicks, run.currentTick)
        XCTAssertEqual(later.playTimeTicks, 30)
        XCTAssertEqual(later.depthY, -1 - run.character.position.y)
        XCTAssertEqual(later.biomeName, run.biomeName)
    }
}
