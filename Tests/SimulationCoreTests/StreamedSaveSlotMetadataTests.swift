import XCTest
import GamePresentation
@testable import GamePersistence
@testable import SimulationCore

/// The save-slot sidecar of a streamed run, and the store constants that
/// GamePersistence writes as literals because it cannot import this module.
final class StreamedSaveSlotMetadataTests: XCTestCase {
    private static let seed: UInt64 = 0x5717_EA3D_0000_00C4

    func testStoreStreamedCapEqualsLargestCodecSave() {
        XCTAssertEqual(SaveStore.maximumStreamedDataFileBytes, UInt64(StreamedRunCodec.maximumEncodedByteCount))
    }

    func testStoreStreamedMagicEqualsCodecMagic() {
        XCTAssertEqual(SaveStore.streamedMagic, StreamedRunCodec.magic)
    }

    /// The app refuses a dead run before encoding although the codec holds
    /// one, so a dead run never reaches a slot; a live run saves the codec's
    /// bytes unchanged.
    func testAppSaveRefusesDeadRunButCodecEncodesIt() throws {
        var camera = StreamedRunCamera()
        var run = try StreamedRun(seed: Self.seed) { camera.residency(focus: $0) }
        XCTAssertEqual(try RunSavePreparation.streamedSaveBytes(run: run), try StreamedRunCodec().encode(run))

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

        XCTAssertFalse(try StreamedRunCodec().encode(run).isEmpty)
        XCTAssertThrowsError(try RunSavePreparation.streamedSaveBytes(run: run)) { error in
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
        XCTAssertEqual(atSpawn.formatVersion, 4)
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
